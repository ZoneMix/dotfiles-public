# Crawling with Ardia

## The study folder

Make one private folder per study, outside any repo, notes vault or synced folder:

```sh
mkdir -p <study>/raw <study>/work/batches <study>/work/reads <study>/scripts <study>/bundles <study>/notes <study>/caps
chmod 700 <study>
```

Its layout, and what survives the cleanup:

```
<study>/
  ACCESS.md             what robots.txt and the terms say about automated access (kept)
  SUMMARIZER-BRIEF.md   the shared brief (kept)
  index.tsv             section path, title, URL, file and characters per page (kept)
  sections.md           section sizes, the bundle plan, very large pages, not captured (kept)
  raw/                  one text file per page (deleted at the end)
  work/                 manifest, batches, reads, logs and duplicates (deleted at the end)
  bundles/              bundle-NN.txt, one file list per summarizer (deleted at the end)
  notes/  caps/         summarizer output (kept)
  scripts/              crawl, split and bundle scripts, and synth/ for the synthesis helpers (kept)
  REPORTS.md            summarizer final reports (kept)
  MAP.md  map.tsv       the synthesis (kept)
```

Every script sets `umask 077`, so files land readable by the user alone. The pages in `raw/` are untrusted input, so scripts live in `scripts/`, take paths as arguments, and run Python with `-I`.

## An isolated session

Name the session after the study, such as `acme-docs`, and pass `--session <session>` on every `ardia browse` call, `scripts/crawl.sh` included, so the session stays the study's own. Then open its tab and bind to it:

```sh
TAB=$(ardia-tab <project> <docs-start-url> | awk '/^tab /{print $2; exit}')
ardia browse --session <session> tab "$TAB"
ardia browse --session <session> get url
```

`ardia-tab` adds the tab to the project profile's one window on the side monitor, away from the user's tabs. When the profile has no window there, it makes one first. It prints the tab id either way, so the session binds to a tab it owns before trusting `get url`. An empty `TAB` means no tab opened, so stop rather than bind.

If the docs need a login, ask the user to sign in inside that window, and never type credentials for them. Pass `--pin-tab` on crawl calls, so a closed tab fails with `tab_gone` rather than falling back, and never point the session at the user's tab with `tab active`. When the study is done, `ardia browse --session <session> close` closes only the session's tabs.

## Finding the page list

Most docs platforms load their sidebar as a JSON navigation tree. Look for it among the page's data calls or its embedded data:

```sh
ardia browse --session <session> network requests --reload --type xhr,fetch
ardia browse --session <session> read --data
```

Once it's found, save the tree using the page's own cookies:

```sh
ardia browse --session <session> eval "fetch('<nav-feed-path>').then(r => r.json())" --out work/nav.json
```

`eval` waits for the promise, and `--out` saves the whole value. The tree gives each page's title, section path and order, plus flags such as deprecated or preview that a sitemap doesn't carry. Without a feed, read `<origin>/sitemap.xml`, which is often an index of further sitemaps, and fall back to `ardia browse --session <session> read --links <pattern> --list` on each section's landing page.

When the navigation only appears after clicks, write the steps to a file, one command per line, and feed the file to `batch`:

```sh
ardia browse --session <session> batch --bail --out work/nav.log < work/nav.steps
```

## The manifest

Walk the tree into `work/manifest.tsv`, one row per unique URL, with the columns `area`, `section_path`, `title`, `url`, `file`, `selector` and `flags`. The `file` column is the page's path under `raw/`, built from slugs of its section path.

The `selector` column is the content element for the page's template, such as `main` or the docs' article container. Pick it by reading 1 page of each template with `ardia browse --session <session> read <url> -s <selector>`. A page listed under 2 paths keeps 1 row, and the other path goes to `work/duplicates.tsv`.

## Batches

Group the manifest by selector and cut each group into batch files of 20 to 40 URLs, with the selector on the first line and one URL per line after it, named like `work/batches/b-001.urls`. A short script writes them all. For a single file, `printf` is enough:

```sh
printf '%s\n' 'main' '<docs-origin>/page-a' '<docs-origin>/page-b' > work/batches/b-001.urls
```

## The crawl loop

Write this with the file tool as `scripts/crawl.sh`, then run `ORIGIN=<docs-origin> bash scripts/crawl.sh b <session>` from the study folder. It skips finished batches, so running it again resumes the crawl.

```bash
#!/bin/bash
# Reads every pending batch for one prefix with read-urls and logs a line per batch.
set -u
umask 077
prefix=${1:?usage: crawl.sh PREFIX SESSION}
session=${2:?usage: crawl.sh PREFIX SESSION}
origin=${ORIGIN:?set ORIGIN to the docs origin}
log="work/crawl-$prefix.log"
tab=$(ardia browse --session "$session" get url 2>/dev/null | grep -m1 '^https://')
case "$tab" in
  "$origin"/*) ;;
  *) echo "abort: the session tab is on ${tab:-nothing}, not $origin" | tee -a "$log"; exit 3 ;;
esac
for batch in work/batches/"$prefix"-*.urls; do
  out="${batch%.urls}.json"
  jq -e '.success == true' "$out" >/dev/null 2>&1 && continue
  selector=$(head -n 1 "$batch")
  tail -n +2 "$batch" > "$batch.list"
  urls=()
  while IFS= read -r line; do
    [ -n "$line" ] && urls+=("$line")
  done < "$batch.list"
  ardia browse --session "$session" read-urls "${urls[@]}" -s "$selector" --full --json --pin-tab --timeout 45 > "$out" 2> "${batch%.urls}.err"
  rc=$?
  summary=$(jq -r '[.data.results[]?] | "ok=\(map(select(.ok)) | length) bad=\(map(select(.ok | not)) | length)"' "$out" 2>/dev/null)
  echo "$(date +%H:%M:%S) $(basename "$batch") rc=$rc n=${#urls[@]} $summary" >> "$log"
  if [ "$rc" -eq 2 ]; then
    echo "abort: Ardia is unreachable" >> "$log"
    exit 2
  fi
  sleep 1
done
echo "$(date +%H:%M:%S) done $prefix" >> "$log"
```

Each result in `.data.results` carries `url`, `ok`, `chars`, `truncated`, `finalUrl` and `title`. A page counts as good only when `ok` is true, `chars` is above zero, `truncated` is false and `finalUrl` is still on the docs origin, which catches pages that quietly redirected to a sign-in page. Everything else goes on the retry list. Watch the log while it runs, and stop when the bad counts climb, since that usually means the login expired.

## Retries

Write the failed and truncated URLs to a retry file per selector, one URL per line with no selector line, and read them with `read`, which renders each page in a background tab of the session and saves every page whole. It takes up to 100 URLs per call.

```sh
ardia browse --session <session> read --stdin -s main --pin-tab --out work/reads/retry-001.json --timeout 120000 < work/retry-main.urls
```

Retry once or twice. Whatever still fails goes on the not-captured list with the reason its result gives.

## Splitting and indexing

A script reads every batch and retry file, with later files winning, and writes each good page's text to its `file` path under a short header with the title, the URL, the section path and the fetch time. It writes `index.tsv` with `section_path`, `title`, `url`, `file` and `characters`, plus a results table and the final retry list, and it strips the site's suffix from page titles. Run it as `python3 -I scripts/split_pages.py <study>`.

## Bundles

Split the index into 6 to 10 bundles of roughly equal characters. Keep each bundle a contiguous run in navigation order, so a summarizer sees whole areas, and split any unit bigger than about 60 percent of a bundle's share into its subsections. List pages over about 200,000 characters separately, since one of them can dominate a bundle. Bundles of 2 to 3 million characters worked well, because the summarizers skim headings before reading.

Write each bundle's file list to `bundles/bundle-NN.txt`. Write `sections.md` with a table of top-level sections (pages and characters), the bundle plan with each bundle's pages, characters and sections, the very large pages, and the pages not captured.
