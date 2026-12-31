# Synthesis and cleanup

## The synthesis agent

One agent builds the map from `caps/`, `notes/` and `REPORTS.md`, and opens `raw/` only to settle a disputed row. Give it these steps in its brief, along with the same rules the summarizers had: its own words, local files only, no here-documents and no subagents.

1. Load every table tolerantly. Map drifted column names back to the canonical ones through an alias table, for example `summary` and `own_words` to `summary_own_words`, `oss` to `building_blocks`, and a bare `track` to the track column. Keep rows with missing fields, flagged, rather than dropping them. Give each row a stable id from its bundle and line number, so the map can cite its sources.
2. Fix an area taxonomy before mapping anything: 20 to 30 areas that cover the product, each with a short key. Assign every row to one area with ordered rules over its area and capability text, where the first match wins, and send anything unmatched to a catch-all that gets reviewed by hand.
3. Dedupe within each area. The same capability shows up from several pages, such as a feature page, an API page and a tutorial. Merge those rows, keep the most specific mechanism, take the union of the inputs and outputs, and keep every source id. When merged rows disagree on verdict or priority, keep the stricter one and note the disagreement.
4. Rank for parity. P1 capabilities come first. Within a priority, put the capabilities that others depend on ahead of their dependents, then order by difficulty. List the capabilities that stay bought separately, each with its reason, since they are part of the answer rather than gaps.
5. Reconcile the counts. Every input row ends up in exactly one merged row, and the totals by area, verdict and priority add up.

## A listing helper

Small helper scripts keep the agent's context small, because it reads one area's rows at a time instead of every table at once. This one covers the first 2 steps. Write it with the file tool as `scripts/synth/listing.py`, replace the 2 sample rules with the real taxonomy, and run it with `python3 -I scripts/synth/listing.py <study>` for the counts per area, or with area keys after the folder for those areas' rows.

```python
"""Load every caps/bundle-NN.tsv, normalize its columns, and list rows by area.

Usage: python3 -I scripts/synth/listing.py <study> [area ...]
"""
import csv
import re
import sys
from pathlib import Path

COLUMNS = ["capability", "area", "summary_own_words", "mechanism", "inputs", "outputs", "track",
           "approach", "building_blocks", "difficulty", "priority", "source"]
ALIASES = {"summary": "summary_own_words", "own_words": "summary_own_words",
           "oss": "building_blocks", "verdict": "approach", "product_area": "area"}
AREAS = [  # ordered (key, pattern) rules over "area | capability"; the first match wins
    ("identity", r"identity|iam\b|role|permission"),
    ("network", r"network|exposure|reachab"),
]


def load(study):
    rows = []
    for path in sorted(Path(study, "caps").glob("bundle-*.tsv")):
        with path.open(encoding="utf-8", newline="") as fh:
            reader = csv.reader(fh, delimiter="\t", quoting=csv.QUOTE_NONE)
            header = [ALIASES.get(h.strip().lower(), h.strip().lower()) for h in next(reader, [])]
            for line, cells in enumerate(reader, start=2):
                row = dict(zip(header, cells))
                text = f"{row.get('area', '')} | {row.get('capability', '')}".lower()
                row["id"] = f"{path.stem}:{line}"
                row["missing"] = [c for c in COLUMNS if not row.get(c)]
                row["key"] = next((k for k, p in AREAS if re.search(p, text)), "other")
                rows.append(row)
    return rows


def main():
    rows, only = load(sys.argv[1]), set(sys.argv[2:])
    for key in [k for k, _ in AREAS] + ["other"]:
        if only and key not in only:
            continue
        picked = sorted((r for r in rows if r["key"] == key), key=lambda r: r.get("capability", "").lower())
        print(f"## {key} ({len(picked)} rows)")
        if only:
            for r in picked:
                flag = " MISSING " + ",".join(r["missing"]) if r["missing"] else ""
                print(r["id"], r.get("approach", "")[:4], r.get("priority", ""), r.get("capability", "")[:90] + flag)
    print("rows", len(rows))


if __name__ == "__main__":
    main()
```

The rows in the "other" area are the ones the rules missed, so read them first and add rules until that area is small. The dedupe and the ranking build on `load()` the same way, in sibling scripts that write `map.tsv`.

## The map

Write `MAP.md` for reading and `map.tsv` with the merged rows for filtering:

```
# <Product> capability map (<date>, local only)

<One paragraph: what was crawled and when, the page and row counts before and after dedupe, and what wasn't captured.>

## Parity ranking
| Rank | Capability | Area | Verdict | Difficulty | Priority | Sources |

## By area
### <Area>
<A short paragraph, in our own words, on how the product approaches this area.>
| Capability | Verdict | How we would do it | Building blocks | Difficulty | Priority |

## What stays bought, and why
## Surprises and hard-to-match capabilities
## Not captured, and how much it matters
```

The map is the deliverable. It holds only paraphrase and judgment, with no copied text, so it can outlive the corpus.

## Checks before handing it over

- Every merged row cites at least one source id.
- The counts reconcile, as in step 5.
- Long lines in the map share nothing with `raw/`, a quick test for copied text: compare `grep -hE '.{100,}' MAP.md | sort -u` with the same over `raw/` using `comm -12`.
- Each row whose verdict is "stays bought" or "differently" carries its reason.
- The "Not captured" section names each missing area and says whether its absence could change a verdict.

Then show the user the parity ranking and the counts, and ask whether the map answers their question before deleting anything.

## Cleanup

Once the user accepts the map, delete everything that holds crawled text, close the session, and confirm what remains:

```sh
ardia browse --session <session> close
rm -rf -- <study>/raw <study>/work <study>/bundles
find <study> -type f | sort
```

What stays is the user's own analysis: `ACCESS.md`, the brief, `index.tsv`, `sections.md`, `notes/`, `caps/`, `REPORTS.md`, `MAP.md`, `map.tsv` and `scripts/`. The index holds page titles and URLs rather than page text, and it lets the study be rerun when the docs change. If any step wrote crawl output outside the study folder, such as a temp file, delete that too.

Tell the user what was deleted, what remains and where it lives, and how to rerun the crawl later.

## Rerunning later

Docs change. To refresh the map, rebuild the manifest from the navigation feed, diff it against `index.tsv` to find new, removed and renamed pages, and crawl only the new and changed ones. Summarize them as a small extra bundle under the same brief, merge their rows into `map.tsv` with the same synthesis steps, and delete the fresh raw pages again afterwards.
