# review-round.jq: the review stops review-round.sh open applies, as pure jq functions it loads with
# jq -L <this folder> 'include "review-round"; ...' over the ledger's lines as one array.

def answered($l; $v):
  any($l[]; (.event == "fix-list" and .i > $v.o)
    or ((.event == "check" or .event == "redesign") and .class == $v.c and .i > $v.i));

def repeats($l; $other):
  [.[] as $v | $v.classes | .[] | select(startswith("other:") == $other) | {c: ., i: $v.i, o: $v.o, r: $v.round}]
  | group_by(.c)[] | select(length > 1) | select($other or (answered($l; last) | not))
  | [(if $other then "warn" else "stop4" end), .[0].c, (map(.r | tostring) | join(",")), (last | .r)];

def rounds($opens): group_by(.round) | map(.[0].round as $r | {round: $r, i: (map(.i) | max),
  o: ([$opens[] | select(.round == $r) | .i] | first // -1),
  classes: (map(.classes[]?) | unique), counts: {high: (map(.counts.high) | max)}});

# open_rows($t; $cap): 1 "head" row for ticket $t (next round, its mode, the unrecorded round, the
# boundary file), then 1 row per stop or warning that applies, with fields joined by U+001F. $cap is
# the number of rounds recorded before a fix list is due.
def open_rows($t; $cap):
  [.[] | select(.ticket == $t)] | to_entries | map(.value + {i: .key}) | . as $l
  | map(select(.event == "review-open")) as $opens
  | (map(select(.event == "review")) | rounds($opens)) as $revs
  | map(select(.event == "fix-list")) as $fixes
  | (($fixes | length) > 0 and any($opens[]; .i > $fixes[0].i)) as $verified
  | ["head", ($opens | length) + 1,
      (if ($fixes | length) > 0 and ($fixes | last | .i) > (($opens | last | .i) // -1)
       then "verification" else "review" end),
      ([$opens[].round] - [$revs[].round] | first // ""),
      (map(select(.event == "boundary")) | last | .file // "")],
    (if $verified then ["stop3", ([$opens[] | select(.i > $fixes[0].i) | .round] | first)] else empty end),
    (if ($verified | not) and ($revs | length) >= $cap
       and ([$fixes[] | select(.i > $revs[$cap - 1].o)] | length) == 0
     then ["stop2", ($revs[0:$cap] | map(.round | tostring) | join(",")), $cap] else empty end),
    ($revs | repeats($l; false)),
    ($revs | repeats($l; true)),
    ($revs[-2:] | if length == 2 and .[1].counts.high > 0 and .[1].counts.high >= .[0].counts.high
       and ($fixes | length) == 0
     then ["stop5", .[0].round, .[0].counts.high, .[1].round, .[1].counts.high] else empty end)
  | map(tostring) | join("\u001f");
