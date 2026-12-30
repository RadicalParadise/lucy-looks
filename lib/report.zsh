# report.zsh: the page and the short text version.

h() { local s=${1//&/&amp;}; s=${s//</&lt;}; s=${s//>/&gt;}; s=${s//\"/&quot;}; print -rn -- "$s" }

typeset -gA WORD=(pass "Pass" fail "Fix" accepted "Accepted" waiting "For you" unknown "Couldn't check" not_here "Doesn't apply")
typeset -gA HUE=(pass "#1F7A4D" fail "#B3261E" accepted "#4A5B8C" waiting "#7A4B9A" unknown "#8A5A00" not_here "#5F6B73")

# Everything a person should act on, worst first.
todo_ids() {
  local w id
  for w in critical important minor; do
    for id in $CHECK_IDS; do [[ $R_STATE[$id] == fail && $CHECK_WEIGHT[$id] == $w ]] && print -r -- $id; done
  done
}

# opening sets SAY (what matters most) and GAPS (what she couldn't check)
opening() {
  local n=$COUNT_OF[fail] u=$COUNT_OF[unknown] w=$COUNT_OF[waiting] crit=0 blind=0 held=0 id s
  for id in $CHECK_IDS; do
    [[ $CHECK_WEIGHT[$id] == critical ]] || continue
    case $R_STATE[$id] in fail) (( crit++ )) ;; unknown) (( blind++ )) ;; waiting) (( held++ )) ;; esac
  done
  if (( crit == 1 )); then s="One important protection isn't working. Please sort that out first."
  elif (( crit )); then s="$crit important protections aren't working. Please sort those out first."
  # Never "looks fine" while something important is still open.
  elif (( blind == 1 )); then s="I couldn't check one important protection, so I can't say this Mac is safe yet."
  elif (( blind )); then s="I couldn't check $blind important protections, so I can't say this Mac is safe yet."
  elif (( held == 1 )); then s="One important list is waiting for you to look through it."
  elif (( held )); then s="$held important lists are waiting for you to look through them."
  elif (( n == 1 )); then s="Your main protections look fine. There's one smaller thing to improve."
  elif (( n )); then s="Your main protections look fine. There are $n smaller things to improve."
  else s="Nothing I could check needs fixing."; fi
  SAY=$s GAPS=
  (( u == 1 )) && GAPS="I couldn't check one thing, so please don't read that as a pass."
  (( u > 1 )) && GAPS="I couldn't check $u things, so please don't read those as passes."
  (( w == 1 )) && GAPS+="${GAPS:+ }One list is waiting for you. Run: lucy-audit approve."
  (( w > 1 )) && GAPS+="${GAPS:+ }$w lists are waiting for you. Run: lucy-audit approve."
  return 0
}

# A score without the checks that somebody switched off should say so.
left_out_words() {
  (( ${#SKIP} )) || return 0
  local id crit=0; for id in ${(k)SKIP}; do [[ ${CHECK_WEIGHT[$id]:-} == critical ]] && (( crit++ )); done
  print -rn -- " Your settings leave out ${#SKIP}"
  (( crit )) && print -rn -- ", $crit of them critical"
  print -rn -- "."
}

write_text() {
  local id n=0
  opening
  print -r -- "$SAY${GAPS:+ $GAPS}"
  print -r -- ""
  print -r -- "Score: $SCORE out of 100. $VERDICT_TEXT."
  print -r -- "$COUNT_OF[pass] passed, $COUNT_OF[fail] to fix, $COUNT_OF[accepted] accepted, $COUNT_OF[waiting] waiting for you, $COUNT_OF[unknown] couldn't be checked, $COUNT_OF[not_here] don't apply.$(left_out_words)"
  print -r -- ""
  (( COUNT_OF[fail] )) && print -r -- "These should be true, but aren't yet:"
  for id in $(todo_ids); do
    (( ++n > 5 )) && { print -r -- "And $(( COUNT_OF[fail] - 5 )) more in the full report."; break }
    print -r -- "$n. $CHECK_TITLE[$id]. Now: $R_DETAIL[$id]. To fix: $CHECK_FIX[$id]"
  done
}

# Says only what this run tested.
lock_words() {
  local -a held loose
  (( LOCK_FILES )) && held+=("changing files") || loose+=("changing files")
  (( LOCK_NET )) && held+=("connecting to the internet") || loose+=("connecting to the internet")
  (( LOCK_NAMES )) && held+=("looking up website names") || loose+=("looking up website names")
  (( ${#held} )) && print -rn -- "While she ran, macOS blocked her from ${(j:, :)held}. "
  (( ${#loose} )) && print -rn -- "Nothing blocked her from ${(j:, :)loose}. "
  print -rn -- "She tested this at the start."
}

_rows() {  # ID…
  local id
  for id in "$@"; do
    print -r -- "<tr><td class=s style=\"color:$HUE[$R_STATE[$id]]\">$(h "$WORD[$R_STATE[$id]]")</td><td><b>$(h "$CHECK_TITLE[$id]")</b><br><span class=d>$(h "$R_DETAIL[$id]")</span></td><td class=r>$(h "$CHECK_REF[$id]")</td></tr>"
  done
}

write_html() {
  local id area brand=${CFG[brand]:-Lucy} accent=${CFG[accent]:-#0E4A52} n=0 k
  [[ $accent =~ '^#[0-9A-Fa-f]{6}$' ]] || accent=#0E4A52
  local -aU areas; local -a ids todo=($(todo_ids))
  for id in $CHECK_IDS; do areas+=("$CHECK_AREA[$id]"); done
  print -r -- "<!DOCTYPE html><html lang=en><head><meta charset=utf-8><meta http-equiv=Content-Security-Policy content=\"default-src 'none'; style-src 'unsafe-inline'\"><meta name=viewport content=\"width=device-width\"><title>$(h "$brand") security check, ${STARTED%%T*}</title><style>
body{margin:0;background:#F3F6F6;color:#1B2529;font:16px/1.5 -apple-system,'Helvetica Neue',Arial,sans-serif}
main{max-width:760px;margin:0 auto;padding:32px 20px 64px}
header{border-top:6px solid $accent;background:#fff;padding:24px 28px;border-radius:0 0 8px 8px}
h1{font-size:26px;line-height:1.25;margin:0 0 8px}h2{font-size:19px;margin:40px 0 10px}
p{margin:0 0 10px}.d,.m{color:#4C5960;font-size:14px}.score{font-size:40px;font-weight:700;line-height:1.1}
table{width:100%;border-collapse:collapse;background:#fff;border-radius:8px}
td{padding:11px 14px;border-bottom:1px solid #E1E7E8;vertical-align:top}tr:last-child td{border:0}
.s{width:104px;font-weight:700;font-size:14px;white-space:nowrap}.r{color:#5F6B73;font-size:13px;width:88px}
ol{background:#fff;border-radius:8px;margin:0;padding:8px 20px 8px 44px}li{padding:10px 0}
td,li{overflow-wrap:anywhere}@page{size:A4;margin:12mm}@media print{body{background:#fff}main{padding:0}tr,li{break-inside:avoid}h2{break-after:avoid}*{print-color-adjust:exact;-webkit-print-color-adjust:exact}}@media(max-width:560px){.r{display:none}.s{width:84px;white-space:normal}}
</style></head><body><main><header>"
  opening
  print -r -- "<h1>$(h "$SAY")</h1><p class=score>$SCORE<span class=m> out of 100</span></p>"
  print -r -- "<p><b>$(h "$VERDICT_TEXT").</b> $COUNT_OF[pass] passed, $COUNT_OF[fail] to fix, $COUNT_OF[accepted] accepted, $COUNT_OF[waiting] waiting for you, $COUNT_OF[unknown] couldn't be checked, $COUNT_OF[not_here] don't apply.$(left_out_words)</p>"
  [[ -n $GAPS ]] && print -r -- "<p>$(h "$GAPS")</p>"
  print -r -- "<p class=m>$(h "$brand"), ${STARTED%%T*}. $(h "$MACOS").</p></header>"
  if (( ${#todo} )); then
    print -r -- "<h2>What to do, most important first</h2><p class=m>Each line in bold should be true, but isn't yet.</p><ol>"
    for id in $todo; do
      print -r -- "<li><b>$(h "$CHECK_TITLE[$id]")</b><br>Now: $(h "$R_DETAIL[$id]").<br>To fix: $(h "$CHECK_FIX[$id]")</li>"
    done
    print -r -- "</ol>"
  fi
  ids=(); for id in $CHECK_IDS; do [[ $R_STATE[$id] == waiting ]] && ids+=($id); done
  if (( ${#ids} )); then
    print -r -- "<h2>Waiting for you</h2><p class=m>Lucy found these, but only you can say whether they belong. Run lucy-audit approve to see each one.</p><table>"; _rows $ids; print -r -- "</table>"
  fi
  ids=(); for id in $CHECK_IDS; do [[ $R_STATE[$id] == unknown ]] && ids+=($id); done
  if (( ${#ids} )); then
    print -r -- "<h2>What couldn't be checked</h2><p class=m>These count against the score until they can be checked.</p><table>"; _rows $ids; print -r -- "</table>"
  fi
  for area in $areas; do
    ids=(); for id in $CHECK_IDS; do [[ $CHECK_AREA[$id] == $area && $R_STATE[$id] != (unknown|waiting) ]] && ids+=($id); done
    (( ${#ids} )) || continue
    print -r -- "<h2>$(h "$area")</h2><table>"; _rows $ids; print -r -- "</table>"
  done
  print -r -- "<h2>About this report</h2><p class=m>Lucy looks at settings and changes. She doesn't detect or stop a live attack, and a program with admin rights could mislead her. She changed nothing on this Mac.</p>"
  print -r -- "<p class=m>Version $VERSION, scoring $SCORING. $(h "$(lock_words)") Her settings came from $(h "${SETTINGS:t}"), fingerprint ${SETTINGS_SHA[1,12]}. CIS rule names and some commands are adapted from the NIST macOS Security Compliance Project, CC BY 4.0. This isn't a CIS certification.</p></main></body></html>"
}
