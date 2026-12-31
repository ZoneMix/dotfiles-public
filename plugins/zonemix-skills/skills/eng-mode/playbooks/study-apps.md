# Study apps

Work out why a well-made application feels the way it does, and write that down as principles a new project can follow. The evidence comes from 2 places only: the app's files at rest on disk, and what its makers have published about how they built it. The output is a short, ranked set of principles, each tied to the evidence behind it.

## Hard lines

Study files at rest and published material, and leave running software alone. These lines hold for every app, every step and every tool.

- Inspect installed apps statically, from the bundle on disk. Never attach to, sample, profile, trace, debug or inject into a running process of an app under study.
- Never connect to the app's sockets, ports or local servers, and never run its bundled command-line tools, which may talk to the running app.
- Never interfere with the user's live sessions: their open windows, documents, app data, preferences, caches and logs stay untouched.
- Never copy proprietary code, shaders, fonts, images or other assets into notes or projects. Describe what they do in your own words, with names, counts and sizes as the evidence.

To profile or debug the user's own app, use [speed.md](speed.md). Security research on someone
else's app needs its own authorization. This produces principles, not clones.

## Steps

1. Frame the study. Write down the qualities to explain, the project the principles are for, and that project's house rules, which every principle must fit. Choose a handful of exemplars, each known for 1 or more of those qualities, and check which of them are installed. Done when every quality has at least 2 exemplars and the house rules sit next to them.

2. Inspect each installed app statically: the bundle layout, Info.plist and signing, the architectures and runtimes, the linked frameworks from `otool -L`, filtered families from `nm` and `strings`, and resources such as metallibs, fonts, asset catalogs and theme files. The recipes are in [static-inspection](../references/study/static-inspection.md). Done when each app's version and build are recorded and every section of its teardown note has evidence or says "not found".

3. Read the makers' public engineering write-ups: engineering blogs, conference talks, design notes, documentation and any source code they publish. Record the title, the publisher, the date and the address of each, and keep what they claim apart from what they show. Open pages with a fetch tool or in tabs your own session opened, and never list or read the user's tabs. A summary from a research agent is a lead, and the post it cites is the evidence. Done when each exemplar has at least 1 primary source, or a note that none exists.

4. Write the notes: 1 teardown note per app, then 1 note across all the exemplars that pulls out the patterns that recur. The templates are in [notes-and-principles](../references/study/notes-and-principles.md). Done when every claim in the notes ends with its evidence or is labeled as inference.

5. Distill the principles. State each one as an imperative rule, follow it with its evidence and then with what it means for the target project, and group them by topic. Rank them and pick the few that carry most of the weight. Reconcile them with the house rules, which win every conflict. Done when every principle cites at least 1 teardown note or write-up, and none rests on taste alone.

6. Check the work against the hard lines. Re-read the notes for anything copied rather than described (code, shader source, long strings or asset contents), for anything learned from a running process, and for keys, tokens or internal addresses that turned up in strings. Done when every note passes, and only generalized principles without app names are proposed for a repo.

## Gotchas

- A bundled command-line tool may connect to the running app's socket or start a server as soon as it runs, even for `--help`. Read its surface from the shell completion files, man pages or docs inside the bundle instead.
- `strings` and `nm` output runs to hundreds of thousands of lines, mostly third-party noise. Filter by a topic pattern, count the families, and record family names and counts rather than excerpts.
- Most symbols name the libraries an app links, not its own design. Attribute each piece of evidence to the right layer, the app or the framework under it.
- Swift and C++ symbols are mangled. Demangle them with `xcrun swift-demangle` or `c++filt` before filtering, or the patterns miss them.
- Apps update often. Record the version and build in each note, so the evidence can be checked again later.
- Write-ups are partly marketing. Engineering posts, talks and published source outweigh launch pages, and a claim with no artifact behind it is a lead, not evidence.
- An exemplar's flourish can break the target's house rules, such as a quiet-interface rule. Keep the mechanism, drop the flourish, and say so in the note's "what to leave behind" section.
- Notes that name specific apps and versions stay local. Only generalized principles go into a repo.
- App data under `~/Library`, such as containers, application support, preferences and caches, is the user's live state. Stay inside the bundle and any helper binaries it installs.
