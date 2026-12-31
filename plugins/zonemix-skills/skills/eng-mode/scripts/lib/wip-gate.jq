# wip-gate.jq: the ledger and claim rules wip-gate.sh applies, as pure jq functions it loads with
# jq -L <this folder> 'include "wip-gate"; ...'.

def open_launches:
  to_entries as $e
  | [$e[] | select(.value.event == "launch") | .key as $k | .value as $l
    | select(any($e[]; .key > $k and .value.agent == $l.agent and .value.event == "status"
        and (.value.status == "merged" or .value.status == "abandoned")) | not)
    | $l + {reports: [$e[] | select(.key > $k and .value.agent == $l.agent and .value.event == "report") | .value]}];

def claim_words: [splits("[,\n]") | gsub("^\\s+|\\s+$"; "") | select(length > 0)];

def bad_claim:
  claim_words | map(select(startswith("/") or test("[*?\\[]") or (split("/") | any(. == "..")))) | first // empty;

def claims:
  claim_words | map(split("/") | map(select(. != "" and . != ".")) | if length == 0 then "." else join("/") end) | unique;

def parts: ascii_downcase | split("/") | map(select(. != "" and . != "."));

def within($x; $y): ($x | parts) as $p | ($y | parts) | .[0:($p | length)] == $p;

def launch_line:
  $ARGS.named
  | {event: "launch", agent, role, ticket, repo, branch, base, worktree, brief, claims, done_check}
    + (if .pid == "" then {} else {pid: (.pid | tonumber), started} end)
    + (if .model == "" then {} else {model} end)
    + (if .estimate_usd == "" then {} else {estimate_usd: (.estimate_usd | tonumber)} end)
    + (if .check_runner == "" then {} else {check_runner: (.check_runner | fromjson)} end);

def report_line:
  $ARGS.named
  | {event: "report", agent, ticket: .launch.ticket, branch: .launch.branch, commit, gate, exit, runner, check_log,
     log_sha256, added_lines};

def passed_at($c): any(.reports[]; .commit == $c and .gate == "pass");

def newest_passed_at($c): .reports | map(select(.commit == $c)) | last | .gate == "pass";

def overlap($mine):
  first(.[] | .agent as $a | (.claims // [] | if type == "array" then .[] else empty end) as $c
    | $mine[] as $m | select(within($m; $c) or within($c; $m))
    | "claim '\($m)' overlaps '\($c)' held by the open launch of \($a); narrow --claims, or wait until \($a) is merged or abandoned")
  // empty;
