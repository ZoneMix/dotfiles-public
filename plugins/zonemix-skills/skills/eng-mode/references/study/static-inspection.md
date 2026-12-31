# Static inspection recipes

Every command here reads files at rest. Point them at the bundle on disk, never at a process. Whether the app happens to be running changes nothing, because none of these commands touch it. Set the paths once per shell:

```sh
APP="/Applications/<Name>.app"
BIN="$APP/Contents/MacOS/<executable>"
```

The executable's name is the `CFBundleExecutable` value in Info.plist. Helper binaries the app ships or installs are files at rest too, so inspect them the same way, and leave the data, databases, logs and sockets beside them alone.

## A first pass over every exemplar

Put 1 bundle path per line in `exemplars.txt` in the study's local notes folder, then run the identity commands for all of them in 1 loop fed from that file:

```sh
mkdir -p notes/inventory
while IFS= read -r app; do
  exe=$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")
  out="notes/inventory/$(basename "$app" .app).txt"
  { plutil -p "$app/Contents/Info.plist"; codesign -dv --verbose=2 "$app" 2>&1; otool -L "$app/Contents/MacOS/$exe"; } > "$out"
done < exemplars.txt
```

The inventory files are raw evidence for the teardown notes, not notes themselves, so read them and write the findings up in your own words.

## Identity, version and signing

```sh
plutil -p "$APP/Contents/Info.plist"
codesign -dv --verbose=2 "$APP" 2>&1
codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -p -
```

Info.plist gives the bundle identifier, the version and build, the minimum OS, the document types and URL schemes, whether the app runs as an agent without a Dock icon, the update framework's keys, and the privacy usage strings, which say what the app asks permission for. `codesign` gives the signing format, the architectures, the hardened-runtime flags and the signing team. The entitlements show whether the app is sandboxed, allows JIT, runs a network server or sends Apple events.

## Layout, size and runtimes

```sh
find "$APP/Contents" -maxdepth 2 | sort
du -sh "$APP/Contents"/* | sort -h
file "$BIN"
lipo -archs "$BIN"
ls "$APP/Contents/Frameworks" "$APP/Contents/Helpers" "$APP/Contents/PlugIns" 2>/dev/null
```

The Frameworks folder and the linked libraries name the stack. An embedded browser-engine framework means a web interface, links to SwiftUI or AppKit mean a native one, and cross-platform toolkits leave frameworks of their own.

A binary built with Go carries its build information, and `go version -m "$BIN"` reads it from the file without running it: the Go version, the main module and every dependency with its version. Rust binaries often carry the compiler version and crate paths in their strings.

In apps built on a web stack, the interface code usually sits in an archive under Resources, such as `app.asar`. Record that it exists and how big it is, and stop there, because unpacking it means reading the maker's code.

## Linked libraries

```sh
otool -L "$BIN"
find "$APP/Contents/Frameworks" -maxdepth 1 -name '*.framework' 2>/dev/null | while IFS= read -r f; do echo "== $f"; plutil -p "$f/Resources/Info.plist" 2>/dev/null | grep -E 'CFBundle(ShortVersionString|Identifier)'; done
```

`otool -L` lists the system frameworks the app links and the bundled ones, whose paths start with `@rpath`. The system list alone says a lot: Metal and MetalKit for GPU drawing, Core Text for custom text layout, Core Animation with SwiftUI or AppKit for the interface, WebKit for embedded web views, and Network or a bundled library for transport.

## Symbols and strings, filtered

```sh
nm -gU "$BIN" | wc -l
nm "$BIN" | xcrun swift-demangle | grep -Eio '(render|metal|shader|glyph|atlas|displaylink|vsync|layout|diff|snapshot|sqlite|crdt|sync|socket|xpc)[a-z]*' | tr 'A-Z' 'a-z' | sort | uniq -c | sort -rn | head -40
strings -a "$BIN" | grep -Ei '<topic pattern>' | sort | uniq -c | sort -rn | head -40
```

Choose the topic pattern from the study's questions: rendering and frame pacing, text and fonts, motion, storage and sync, process and IPC structure, or updates and telemetry. Record the families and their counts, such as "about 40 symbols mention a glyph atlas", never long strings. Drop anything that looks like a key, a token, an internal address or a customer name. Third-party libraries dominate both lists, so check a family against the linked frameworks before crediting it to the app.

## Rendering resources

```sh
find "$APP" -name '*.metallib' -exec ls -l {} \;
find "$APP" \( -name '*.ttf' -o -name '*.otf' -o -name '*.ttc' \) -exec ls -l {} \;
find "$APP" -name 'Assets.car' -exec xcrun assetutil --info {} \; | jq -r '.[1:] | group_by(.AssetType) | map("\(.[0].AssetType) \(length)") | .[]'
find "$APP/Contents/Resources" \( -name '*.json' -o -name '*.plist' -o -name '*.css' \) -size -200k | head -50
```

Metal libraries show that the app draws with its own GPU passes, and their count and sizes hint at how many. Function names in their `strings` output suggest what each pass does, and that is as far as it goes: shader code is never disassembled, extracted or converted.

Bundled fonts show that the app controls its own typography, and the file names give the family names. Asset catalogs list named colors, images, symbols and gradients, which reveal how the app organizes its tokens, so count the kinds and read the naming scheme without exporting any asset. Theme, token and configuration files show how the design system is structured: how many tokens there are, how they are named, and how they layer. Summarize that structure rather than copying values.

## Updates, telemetry and the command-line surface

Update frameworks show up as bundled frameworks and as Info.plist keys, while crash reporters and analytics SDKs show up as linked frameworks and string families. Note which ones exist, and leave their endpoints out of the notes.

For a bundled command-line tool, read the shell completion files, man pages and docs the bundle ships. They list commands and flags without anything being run.

## Tools that stay off an exemplar

Debuggers and tracers (`lldb`, `dtrace`, `dtruss`), samplers and profilers (`sample`, `spindump`, Instruments and `xctrace`), process inspectors (`vmmap`, `heap`, `leaks`, `lsof -p`, `fs_usage`), library injection through `DYLD_INSERT_LIBRARIES`, and anything that opens the app's sockets or ports all act on a running process, so none of them is used on an app under study. They remain the right tools for profiling your own builds, where the principles get tested.
