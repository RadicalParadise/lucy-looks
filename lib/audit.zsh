# audit.zsh: runs every check, applies the settings, and adds up the result.

typeset -gA R_STATE R_DETAIL R_TIME
typeset -gA COUNT_OF
typeset -g SCORE= VERDICT= VERDICT_TEXT=
typeset -g VERSION=0.5.2-draft
# Goes up whenever the same Mac would get a different score, so nobody compares the two.
typeset -g SCORING=4

weight() { case $1 in critical) print 5 ;; important) print 3 ;; *) print 1 ;; esac }

settle() {  # ID STATE DETAIL: applies skips and accepted risks
  local id=$1 state=$2 detail=$3
  local -a a
  if [[ $state == fail && -n ${ACCEPT[$id]:-} ]]; then
    a=("${(@ps:\t:)ACCEPT[$id]}")
    if [[ $a[3] < $TODAY ]]; then detail="$detail. $a[1] accepted this until $a[3], so it's time to look again"
    else state=accepted detail="$detail. Accepted by $a[1] on $a[2] until $a[3]: $a[4]"; fi
  fi
  R_STATE[$id]=$state R_DETAIL[$id]=$detail
}

wanted() {  # ID: sets VALUE to a reason when the check shouldn't run
  local id=$1 who=$CHECK_WHO[$1]
  VALUE=
  [[ -n ${SKIP[$id]:-} ]] && { VALUE="Left out by your settings: $SKIP[$id]"; return 1 }
  if [[ $who == role:* ]]; then
    [[ " ${CFG[roles]:-} " == *" ${who#role:} "* ]] || { VALUE="Only for people whose role is ${who#role:}"; return 1 }
  fi
  return 0
}

run_all() {
  local id
  for id in $CHECK_IDS; do
    local -F began=$EPOCHREALTIME
    if wanted $id; then run_check $id; settle $id "$STATE" "$VALUE"
    else settle $id not_here "$VALUE"; fi
    printf -v "R_TIME[$id]" %.1f $(( EPOCHREALTIME - began ))
    [[ -t 2 ]] && print -nu2 "\r\e[K$CHECK_TITLE[$id]"
  done
  [[ -t 2 ]] && print -nu2 "\r\e[K"
  add_up
}

# The score counts "couldn't check" and "waiting for you" as not passed, so it
# can't rise because a check stopped working. Accepted risks and checks that don't apply are left out.
add_up() {
  local id s w got=0 all=0 badcrit=0 blindcrit=0 waitcrit=0
  COUNT_OF=(pass 0 fail 0 accepted 0 waiting 0 unknown 0 not_here 0)
  for id in $CHECK_IDS; do
    s=$R_STATE[$id] w=$(weight $CHECK_WEIGHT[$id])
    (( COUNT_OF[$s]++ ))
    case $s in
      pass) (( got += w, all += w )) ;;
      fail) (( all += w )); [[ $CHECK_WEIGHT[$id] == critical ]] && (( badcrit++ )) ;;
      waiting) (( all += w )); [[ $CHECK_WEIGHT[$id] == critical ]] && (( waitcrit++ )) ;;
      unknown) (( all += w )); [[ $CHECK_WEIGHT[$id] == critical ]] && (( blindcrit++ )) ;;
    esac
  done
  (( all )) && SCORE=$(( got * 100 / all )) || SCORE=0
  if (( badcrit )); then VERDICT=red VERDICT_TEXT="Needs attention now"
  elif (( blindcrit )); then VERDICT=amber VERDICT_TEXT="Can't say yet"
  elif (( waitcrit )); then VERDICT=amber VERDICT_TEXT="Waiting for you"
  elif (( COUNT_OF[fail] )); then VERDICT=amber VERDICT_TEXT="Some things to improve"
  elif (( COUNT_OF[unknown] + COUNT_OF[waiting] )); then VERDICT=amber VERDICT_TEXT="Good, with some gaps"
  else VERDICT=green VERDICT_TEXT="All clear"; fi
}

j() {  # one JSON string
  local s=${1//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$TAB/\\t}; s=${s//$NL/\\n}
  print -rn -- "\"$s\""
}

yes_no() { (( $1 )) && print true || print false }

write_json() {
  local id sep=
  print -r -- "{"
  print -r -- "  \"lucy\": $(j $VERSION), \"checks_fingerprint\": $(j $CODE_SHA), \"settings_fingerprint\": $(j $SETTINGS_SHA),"
  print -r -- "  \"started\": $(j $STARTED), \"finished\": $(j $FINISHED), \"admin\": $(is_admin && print true || print false),"
  print -r -- "  \"locked\": $(yes_no $LOCKED), \"lock\": {\"no_changes\": $(yes_no $LOCK_FILES), \"no_connections\": $(yes_no $LOCK_NET), \"no_lookups\": $(yes_no $LOCK_NAMES)}, \"scoring\": $SCORING, \"macos\": $(j "$MACOS"), \"score\": $SCORE, \"verdict\": $(j $VERDICT),"
  print -r -- "  \"counts\": {\"pass\": $COUNT_OF[pass], \"fail\": $COUNT_OF[fail], \"accepted\": $COUNT_OF[accepted], \"waiting\": $COUNT_OF[waiting], \"unknown\": $COUNT_OF[unknown], \"not_here\": $COUNT_OF[not_here]},"
  print -r -- "  \"results\": ["
  for id in $CHECK_IDS; do
    print -rn -- "$sep    {\"id\": $(j $id), \"result\": $(j $R_STATE[$id]), \"detail\": $(j "$R_DETAIL[$id]"), \"title\": $(j "$CHECK_TITLE[$id]"), \"area\": $(j "$CHECK_AREA[$id]"), \"weight\": $(j $CHECK_WEIGHT[$id]), \"who\": $(j "$CHECK_WHO[$id]"), \"source\": $(j "$CHECK_REF[$id]"), \"left_out\": $(yes_no $(( ${+SKIP[$id]} ))), \"seconds\": ${R_TIME[$id]:-0}}"
    sep=",$NL"
  done
  print -r -- "$NL  ]$NL}"
}
