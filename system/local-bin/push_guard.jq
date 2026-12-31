# push-guard's command reader, a jq library. actions($defs) reads one Bash command string, with $defs
# the session shell's aliases and functions from compile_defs, and prints one shell-quoted push-guard
# handler call per line for each cd, pushd, popd, GIT_* assignment, git call, gh call and computed
# command it finds.
# The command is split the way sh would (quotes, separators, comments, sh -c, eval), assignments,
# wrappers and redirections are dropped, and aliases and functions are expanded before reading.

def add($c): .w = ((.w // "") + $c);
def flushw: if .w == null then . else .cmd += [.w] | .w = null end;
def flushc: flushw | if (.cmd | length) > 0 then .cmds += [.cmd] | .cmd = [] else . end;
def lex:
  reduce (explode[] | [.] | implode) as $c ({q: "", w: null, cmd: [], cmds: [], esc: "", comment: false, prev: ""};
    (if .comment then (if $c == "\n" then .comment = false | flushc else . end)
    elif .esc == "u" then (if $c == "\n" then . else add($c) end) | .esc = ""
    elif .esc == "d" then (if ($c | test("^[$`\"\\\\\n]$")) then add($c) else add("\\" + $c) end) | .esc = ""
    elif .q == "s" then (if $c == "\u0027" then .q = "" else add($c) end)
    elif .q == "d" then (if $c == "\"" then .q = "" elif $c == "\\" then .esc = "d" else add($c) end)
    elif $c == "\\" then .esc = "u"
    elif $c == "\u0027" then .q = "s" | add("")
    elif $c == "\"" then .q = "d" | add("")
    elif $c == "#" and .w == null then .comment = true
    elif $c == " " or $c == "\t" then flushw
    elif $c == "&" and (.prev == ">" or .prev == "<") then add($c)
    elif $c == "(" and ((.w // "") | test("[$<>]$")) then .w |= .[:-1] | (if .w == "" then .w = null else . end) | flushc
    elif ($c | test("^[;&|()`\n]$")) then flushc
    else add($c) end) | .prev = $c)
  | flushw | flushc | .cmds;
def unredir:
  reduce .[] as $x ({out: [], skip: false};
    if .skip then .skip = false
    elif ($x | test("^[0-9]*(<|>|>>|<<|<<<|>&|<&|>[|])$")) then .skip = true
    elif ($x | test("^[0-9]*[<>]")) then .
    else .out += [$x] end) | .out;
def valopts($w): {sudo: ["-u","-g","-h","-p","-C","-U","-r","-t","-D"], env: ["-u","-C","-S"], nice: ["-n"],
  xargs: ["-I","-n","-P","-L","-d","-E","-s","-a"], timeout: ["-s","-k"]}[$w];
def dropopts($w):
  if length > 0 and (.[0] | startswith("-")) then
    (if (.[0] | IN(valopts($w)[])) then .[2:] else .[1:] end) | dropopts($w)
  elif $w == "timeout" then .[1:]
  else . end;
def assignment: test("^[A-Za-z_][A-Za-z0-9_]*=");
# Words to {w, env, xargs}: the command's own words, the assignments before it, and whether xargs feeds it.
def strip:
  def go($s):
    if length == 0 then $s + {w: []}
    elif (.[0] | assignment) then .[0] as $x | .[1:] | go($s | .env[$x | sub("=.*"; "")] = ($x | sub("^[^=]*="; "")))
    elif (.[0] | IN("do","then","else","elif","if","while","until","!","{","}","time","command","builtin","exec","nohup")) then .[1:] | go($s)
    elif (.[0] | IN("sudo","env","nice","xargs","timeout")) then .[0] as $w | .[1:] | dropopts($w) | go($s | .xargs = ($s.xargs or $w == "xargs"))
    else $s + {w: .} end;
  go({env: {}, xargs: false});
def base: sub("^.*/"; "");
def unknown_word: test("[$`]") or . == "";
# Replaces a function's positional parameters with the words it was called with, unquoted.
def bind($args):
  ($args | join(" ")) as $all
  | gsub("\\$[@*]|\\$\\{[@*]\\}"; $all)
  | reduce range(1; 10) as $i (.; gsub("\\$\\{\($i)\\}|\\$\($i)(?![0-9])"; $args[$i - 1] // ""));
def simple($defs; $seen):
  def more($text; $name): $text | simple($defs; $seen + [$name]);
  def nested:
    . as $c | $c.w as $a
    | if $a == [] then [$c]
      elif ($a[0] | base | IN("sh","bash","zsh","dash","ksh")) then
        ([range(1; $a | length) | select($a[.] | test("^-[A-Za-z]*c[A-Za-z]*$"))] | first) as $i
        | if $i != null and $a[$i + 1] != null then [$c] + ($a[$i + 1] | simple($defs; $seen)) else [$c] end
      elif $a[0] == "eval" then [$c] + ($a[1:] | join(" ") | simple($defs; $seen))
      elif ($seen | index([$a[0]])) != null then [$c]
      elif $defs.aliases[$a[0]] != null then more($defs.aliases[$a[0]] + " " + ($a[1:] | map(@sh) | join(" ")); $a[0])
      elif $defs.functions[$a[0]] != null then [$c] + more($defs.functions[$a[0]] | bind($a[1:]); $a[0])
      else
        ([range(1; $a | length) | select($a[.] | base | IN("git", "gh"))] | first) as $i
        | if $i != null and ($a[0] | base | IN("git", "gh", "echo", "printf") | not) then
            [$c] + ($c | .w = ($a[$i:] | .[:index([";"]) // length]) | nested)
          else [$c] end
      end;
  lex | map(unredir | strip | select(.w != [] or .env != {}) | nested) | add // [];
def gitparse($C; $D):
  if length == 0 then {C: $C, gitdir: $D, sub: null, args: [], aliasover: false}
  elif .[0] == "-C" then .[1] as $d | .[2:] | gitparse($C + [$d]; $D)
  elif .[0] == "--git-dir" then .[1] as $d | .[2:] | gitparse($C; $d)
  elif (.[0] | startswith("--git-dir=")) then (.[0] | sub("^--git-dir="; "")) as $d | .[1:] | gitparse($C; $d)
  elif (.[0] | IN("-c", "--config-env")) and ((.[1] // "") | ascii_downcase | startswith("alias.")) then
    {C: $C, gitdir: $D, sub: null, args: [], aliasover: true}
  elif (.[0] | ascii_downcase | startswith("--config-env=alias.")) then {C: $C, gitdir: $D, sub: null, args: [], aliasover: true}
  elif (.[0] | IN("-c","--config-env","--work-tree","--namespace","--exec-path","--super-prefix","--list-cmds")) then .[2:] | gitparse($C; $D)
  elif (.[0] | startswith("-")) then .[1:] | gitparse($C; $D)
  else {C: $C, gitdir: $D, sub: .[0], args: .[1:], aliasover: false} end;
def pushparse:
  reduce .[] as $x ({force: false, all: false, tags: false, del: false, dry: false, pos: [], pend: null, repo: null};
    if .pend == "repo" then .repo = $x | .pend = null
    elif .pend != null then .pend = null
    elif $x == "--repo" then .pend = "repo"
    elif ($x | IN("-o","--push-option","--receive-pack","--exec")) then .pend = "skip"
    elif ($x | startswith("--repo=")) then .repo = ($x | sub("^--repo="; ""))
    elif ($x | test("^--(force($|=|-with-lease|-if-includes)|mirror$)")) then .force = true
    elif ($x | IN("--all","--branches")) then .all = true
    elif $x == "--tags" then .tags = true
    elif $x == "--delete" then .del = true
    elif $x == "--dry-run" then .dry = true
    elif ($x | startswith("--")) then .
    elif ($x | test("^-[A-Za-z0-9]+$")) then
      (if ($x | test("f")) then .force = true else . end) | (if ($x | test("d")) then .del = true else . end)
      | (if ($x | test("n")) then .dry = true else . end)
      | (if ($x | endswith("o")) then .pend = "skip" else . end)
    else .pos += [$x] end)
  | .remote = (.repo // .pos[0])
  | .refs = (if .repo != null then .pos else .pos[1:] end)
  | (if any(.refs[]; startswith("+")) then .force = true else . end)
  | .del as $del | .targets = ([.refs[] | ltrimstr("+")
      | if test("^\\$\\((git (branch --show-current|rev-parse --abbrev-ref HEAD|symbolic-ref --short HEAD)|git_current_branch)\\)$") then "HEAD"
        elif test("[$`]") then "@unknown"
        elif . == "" then "@default"
        else (if $del or (contains(":") | not) then . else sub("^[^:]*:"; "") end)
          | ltrimstr("refs/heads/") | if . == "@" then "HEAD" else . end end]
      + (if .all then ["main"] else [] end)
      + (if .tags then ["@tags"] else [] end))
  | (if .targets == [] then .targets = ["@default"] else . end)
  | {force, dry, remote, targets};
# gh's own commands; any other first word may be a gh alias.
def ghcmds: ["pr","issue","repo","api","auth","alias","run","workflow","release","gist","search","browse","codespace",
  "config","extension","gpg-key","label","ruleset","secret","ssh-key","status","variable","cache","attestation","project",
  "org","co","completion","help","agent-task","preview","copilot","accessibility"];
def ghparse:
  reduce .[] as $x ({pos: [], pend: null, repo: null, host: null, method: null, fields: [], input: null};
    if .pend == "repo" then .repo = $x | .pend = null
    elif .pend == "host" then .host = $x | .pend = null
    elif .pend == "method" then .method = ($x | ascii_upcase) | .pend = null
    elif .pend == "field" then .fields += [$x] | .pend = null
    elif .pend == "input" then .input = $x | .pend = null
    elif .pend != null then .pend = null
    elif ($x | IN("-R","--repo")) then .pend = "repo"
    elif ($x | startswith("--repo=")) then .repo = ($x | sub("^--repo="; ""))
    elif $x == "--hostname" then .pend = "host"
    elif ($x | startswith("--hostname=")) then .host = ($x | sub("^--hostname="; ""))
    elif .pos[0] == "api" and ($x | IN("-X","--method")) then .pend = "method"
    elif .pos[0] == "api" and ($x | startswith("--method=")) then .method = ($x | sub("^--method="; "") | ascii_upcase)
    elif .pos[0] == "api" and ($x | IN("-f","-F","--field","--raw-field")) then .pend = "field"
    elif .pos[0] == "api" and ($x | test("^--(raw-)?field=")) then .fields += [$x | sub("^--[a-z-]+="; "")]
    elif .pos[0] == "api" and $x == "--input" then .pend = "input"
    elif .pos[0] == "api" and ($x | startswith("--input=")) then .input = ($x | sub("^--input="; ""))
    elif .pos[0] == "api" and ($x | IN("-H","--header","-q","--jq","-t","--template","--cache","-p","--preview")) then .pend = "skip"
    elif ($x | IN("-b","--body","-F","--body-file","-t","--subject","-A","--author-email","--match-head-commit")) then .pend = "skip"
    elif ($x | startswith("-")) then .
    else .pos += [$x] end);
# The last value of api field $k, or null.
def field($fields; $k): [$fields[] | select(startswith($k + "=")) | sub("^[^=]*="; "")] | last;
def merge_mutation: test("\\b(mergePullRequest|enablePullRequestAutoMerge|mergeBranch)\\b");
def push_mutation: test("\\b(createCommitOnBranch|updateRefs?|createRef|deleteRef)\\b");
# A gh call as a handler: a merge (pr merge, the REST merge endpoints, a GraphQL merge mutation), or a
# possible gh alias. Everything else is not gated.
def ghcall($cmd):
  ghparse as $g | ($g.method // (if $g.fields != [] or $g.input != null then "POST" else "GET" end)) as $m
  | ($g.pos[1] // "" | ltrimstr("/") | sub("[?#].*$"; "")) as $ep | ($g.pos[0] // "") as $s | . as $words
  | (($ep | capture("^repos/(?<o>[^/]+)/(?<r>[^/]+)/")) // null) as $p
  | (if $p == null or ($p.o | test("^[{:]")) then "" elif $g.host != null then "\($g.host)/\($p.o)/\($p.r)"
     else "\($p.o)/\($p.r)" end) as $repo
  | if $g.pos[0:2] == ["pr","merge"] then
      @sh "gate on_merge \(if $g.host != null and $g.repo != null then $g.host + "/" + $g.repo else $g.repo // "" end)"
    elif $g.pos[0] == "api" and $m != "GET" and ($ep | test("^repos/[^/]+/[^/]+/(pulls/[^/]+/merge|merges)/?$")) then
      @sh "gate on_merge \($repo)"
    elif $g.pos[0] == "api" and $m != "GET" and ($ep | test("^repos/[^/]+/[^/]+/git/refs(/|$)")) then
      (($ep | sub("^repos/[^/]+/[^/]+/git/refs/?"; "")) as $r | if $r != "" then $r else field($g.fields; "ref") // "@unknown" end) as $t
      | (if any($g.fields[]; test("^force=(true|1)$")) then "true" elif $g.input != null then "@input" else "false" end) as $f
      | @sh "gate on_api_push \($repo) \($f) \($t) \($g.input // "")"
    elif $g.pos[0] == "api" and $m != "GET" and ($ep | test("^repos/[^/]+/[^/]+/contents/")) then
      @sh "gate on_api_push \($repo) false \(field($g.fields; "branch") // "@default") \($g.input // "")"
    elif $g.pos[0] == "api" and $ep == "graphql" then
      if ($g.fields | any(push_mutation)) or ($cmd | push_mutation) then @sh "gate on_graphql_push"
      elif ($g.fields | any(merge_mutation)) or ($cmd | merge_mutation) then @sh "gate on_graphql_merge"
      else ([$g.fields[] | select(test("^[^=]+=@")) | sub("^[^=]+=@"; "")] + [$g.input // empty]) as $files
        | if $files == [] then empty else @sh "gate on_graphql_files \($files)" end end
    elif ($s | test("^[A-Za-z][A-Za-z0-9_-]*$")) and ($s | IN(ghcmds[]) | not) then @sh "gate on_gh_alias \($s) \($words[1:])"
    else empty end;
def gitenv($c): $c.env | to_entries[] | select(.key | test("^GIT_(DIR|CONFIG_PARAMETERS|CONFIG_KEY_[0-9]+)$"));
def aliasenv: (.key | startswith("GIT_CONFIG")) and (.value | ascii_downcase | contains("alias."));
# The shell's aliases and functions, from `alias` lines and `name () {` ... `}` blocks as a Claude Code
# shell snapshot or `alias -L; functions` print them. Global and suffix aliases are skipped.
def compile_defs:
  split("\n") | reduce .[] as $l ({aliases: {}, functions: {}, fn: null, body: []};
    if .fn != null then
      (if $l == "}" then .functions[.fn] = (.body | join("\n")) | .fn = null | .body = [] else .body += [$l] end)
    elif ($l | test("^alias (-- )?[^-\\s]")) then
      ($l | sub("^alias (-- )?"; "") | lex[0][0] // "") as $d | ($d | index("=")) as $i
      | if $i == null or $i == 0 then . else .aliases[$d[:$i]] = $d[$i + 1:] end
    elif ($l | test("^[^\\s()]+ \\(\\) \\{$")) then .fn = ($l | sub(" .*"; ""))
    else . end)
  | {aliases, functions: (.functions | with_entries(select(.value | test("\\b(git|gh|push|merge)\\b"))))};
def actions($defs):
. as $cmd
| ($cmd | test("\\b(push|merge)\\b")) as $mentions
| simple($defs; [])[] as $c | $c.w as $w
| ([gitenv($c)] | any(aliasenv)) as $aliasenv
| if $w == [] or $w[0] == "export" then
    ([gitenv($c)] + [$w[1:][] | select(test("^GIT_[A-Z_0-9]+=")) | {key: sub("=.*"; ""), value: sub("^[^=]*="; "")}]) as $sets
    | if ($sets | any(aliasenv)) then @sh "gate on_alias_override"
      else $sets[] | select(.key == "GIT_DIR") | @sh "on_gitdir \(.value)" end
  elif $w[0] == "unset" then ($w[1:][] | select(. == "GIT_DIR") | @sh "on_gitdir ''")
  elif $w[0] == "cd" or $w[0] == "pushd" then
    ([$w[1:][] | select(startswith("-") | not)][0]) as $d
    | if $w[0] == "pushd" and $d == null then empty else @sh "on_cd \($w[0]) \($d // "~")" end
  elif $w[0] == "popd" then "on_popd"
  elif ($w[0] == "push" or $w[0:2] == ["pr", "merge"] or (($w[0] | unknown_word) and ($w[1:] | index(["push"]) != null or index(["pr", "merge"]) != null))
        or ($mentions and (($w[0] == "eval" and any($w[1:][]; test("[$`]")))
          or ($c.xargs and ($w[0] | base | IN("git","gh")) and ($w[1:] | all(startswith("-"))))))) then
    @sh "gate on_computed \($w[0])"
  elif $aliasenv then @sh "gate on_alias_override"
  elif ($w[0] | base) == "git" then ($w[1:] | gitparse([]; $c.env.GIT_DIR // null)) as $g
    | if $g.aliasover then @sh "gate on_alias_override"
      elif $g.sub == "push" then ($g.args | pushparse) as $p
        | @sh "gate on_push \($p.force) \($p.dry) \($p.remote // "") \($g.C | @sh) \($g.gitdir // "@") \($p.targets | @sh)"
      elif $g.sub != null and ($g.sub | test("^[A-Za-z][A-Za-z0-9_.-]*$")) then
        @sh "gate on_git_alias \($g.C | @sh) \($g.gitdir // "@") \($g.sub) \($g.args)"
      else empty end
  elif ($w[0] | base) == "gh" then $w[1:] | ghcall($cmd)
  else empty end;
