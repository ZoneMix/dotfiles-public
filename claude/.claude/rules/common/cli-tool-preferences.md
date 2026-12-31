# CLI Tool Preferences

## JSON Formatting

Use `jq` (or `jq .` for pretty-print), NEVER `python3 -m json.tool`.

```bash
# CORRECT
curl -ks https://example.com/api | jq .
curl -ks https://example.com/api | jq '.data[] | .id'

# WRONG
curl -ks https://example.com/api | python3 -m json.tool
```

## HTTP Header Retrieval

Use `curl -I` (HEAD request) instead of `-o /dev/null -D -` when only headers are needed.

```bash
# CORRECT
curl -skI https://example.com/path

# WRONG
curl -sk -o /dev/null -D - https://example.com/path
```

Exception: use `-o /dev/null -D -` only when the server rejects HEAD requests or the response body is also needed alongside headers.

## Applies To

- All bash commands, scripts, and examples
- All skill files, references, and workflows
