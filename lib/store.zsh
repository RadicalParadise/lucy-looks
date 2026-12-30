# store.zsh: keeps every report, the approved lists, and a record that shows edits.
#
#   runs/TIME/       results.json, report.html, summary.txt, seen/
#   approved/        what a person approved, one list for each "watch" check
#   record.tsv       one line for each run, approval or setting, each linked to the line before
#   pending/         something that is being saved right now
#   settings.conf    the settings for this Mac
#   stopped          why the last scheduled run didn't finish, if it didn't
#
# An administrator could rewrite the whole folder. Only a copy kept somewhere
# else proves that didn't happen.

open_store() {  # [look|read]: with these it leaves everything as it is. "read" doesn't need admin rights
  if [[ -z $STORE ]]; then
    if is_admin; then STORE="/Library/Application Support/Lucy"
    else STORE="$HOME/Library/Application Support/Lucy"; fi
  fi
  if [[ ${1:-} == read ]]; then [[ -r $STORE/runs ]] || die "There are no reports you can read in $STORE"; STORE=${STORE:A}; owned_safely "$STORE" || die "Only an administrator should be able to change $STORE"; return 0; fi
  [[ -d $STORE && ! -w $STORE ]] && die "Only an administrator can use the reports in $STORE. Put sudo in front"
  if [[ ${1:-} == look ]]; then STORE=${STORE:A}; owned_safely "$STORE" || die "Only an administrator should be able to change $STORE"; return 0; fi
  [[ -d $STORE ]] || /bin/mkdir -p "$STORE" || die "Couldn't create $STORE"
  STORE=${STORE:A}
  owned_safely "$STORE" || die "Only an administrator should be able to change $STORE"
  /bin/mkdir -p "$STORE/runs" "$STORE/approved" "$STORE/pending" || die "Couldn't create folders in $STORE"
  typeset -g LOCK_FD
  if [[ $INSIDE == no ]]; then
    # Only the owner may open it. Being able to read it is enough to hold it, so any program of an
    # administrator's account could keep her from ever running.
    : >>"$STORE/.lock" && /bin/chmod 600 "$STORE/.lock" || die "Couldn't open $STORE/.lock"
    if ! zsystem flock -t 0 -f LOCK_FD "$STORE/.lock" 2>/dev/null; then
      # A person can wait a moment for a scheduled run. A schedule just tries again later.
      [[ -t 2 ]] && print -ru2 "Lucy is already checking this Mac. Waiting for her to finish." \
        && zsystem flock -t 600 -f LOCK_FD "$STORE/.lock" 2>/dev/null || die "Another run is still going"
    fi
    finish_pending
  fi
}

# Saving takes two steps: the record first, then the move into place. If the Mac stopped between
# the two, the last line of the record says exactly what is missing, so it can be finished.
# Anything else in pending was never recorded, so it's a half-finished run that nobody has seen.
finish_pending() {
  local p line= last=; local -a f
  [[ -e $STORE/record.tsv ]] && while IFS= read -r line; do last=$line; done <"$STORE/record.tsv"
  f=("${(@ps:\t:)last}")
  for p in "$STORE"/pending/*(DN); do
    if [[ ${f[2]:-} == run && -d $p && ! -L $p && ${p:t} == "$f[3]" && ! -e $STORE/runs/$f[3] ]] && folder_sha "$p" && [[ $VALUE == "$f[4]" ]]; then
      /bin/mv "$p" "$STORE/runs/$f[3]" || die "Couldn't finish saving the report $f[3]"
    elif [[ ${f[2]:-} == approve && -f $p && ! -L $p && ${p:t} == "$f[3]" ]] && VALUE=$(/usr/bin/shasum -a 256 <"$p") && [[ ${VALUE%% *} == "$f[4]" ]]; then
      /bin/mv -f "$p" "$STORE/approved/$f[3]" || die "Couldn't finish saving the approval of $f[3]"
    elif [[ ${f[2]:-} == setting && -f $p && ! -L $p && ${p:t} == settings.conf ]] && VALUE=$(/usr/bin/shasum -a 256 <"$p") && [[ ${VALUE%% *} == "$f[4]" ]]; then
      /bin/mv -f "$p" "$STORE/settings.conf" || die "Couldn't finish saving the setting $f[3]"
    else /bin/rm -rf -- "$p"; fi
  done
  # A run that was stopped leaves its working folder. No other run is going, so nobody needs it.
  for p in "$STORE"/.work.*(/DN); do /bin/rm -rf -- "$p"; done
}

_sha_text() { print -rn -- "$1" | /usr/bin/shasum -a 256 | read -r VALUE _ }

# folder_sha FOLDER: one fingerprint for everything in it, names included
folder_sha() {
  local f all=
  for f in "$1"/**/*(.ND); do
    VALUE=$(/usr/bin/shasum -a 256 <"$f") || return 1
    all+="${VALUE%% *} ${f#$1/}$NL"
  done
  [[ -n $all ]] || return 1
  _sha_text "$all"
}

last_link() {  # sets VALUE to the newest link in the record
  local line= last=
  [[ -e $STORE/record.tsv ]] && while IFS= read -r line; do last=$line; done <"$STORE/record.tsv"
  VALUE=${last##*$TAB}; VALUE=${VALUE:-start}
}
add_record() {  # KIND NAME SHA WHO
  local when before body
  strftime -s when '%Y-%m-%dT%H:%M:%S%z' $EPOCHSECONDS
  last_link; before=$VALUE
  body="$when$TAB$1$TAB$2$TAB$3$TAB$(clean "$4")$TAB$before"
  _sha_text "$body"
  print -r -- "$body$TAB$VALUE" >>"$STORE/record.tsv"
}

save_run() {
  local name f tmp
  strftime -s name '%Y-%m-%d-%H%M%S' $EPOCHSECONDS
  # Never write over an earlier report, even one from the same second.
  while [[ -e $STORE/runs/$name || -e $STORE/pending/$name ]]; do name+=b; done
  RUN_DIR=$STORE/runs/$name tmp=$STORE/pending/$name
  /bin/mkdir "$tmp" "$tmp/seen" || return 1
  write_json >"$tmp/results.json" && write_html >"$tmp/report.html" && write_text >"$tmp/summary.txt" || return 1
  for f in "$WORK"/seen.*(.N); do /bin/cp "$f" "$tmp/seen/${f##*/seen.}" || return 1; done
  folder_sha "$tmp" || return 1
  add_record run "$name" "$VALUE" "${SUDO_USER:-$(/usr/bin/id -un)}" && /bin/mv "$tmp" "$RUN_DIR"
}

# verify_store [LINK]: 0 when every report and every link still matches. With a link from an old
# email it also shows that nothing up to that point was rewritten since.
verify_store() {
  local line before=start n=0 bad=0 body link=${1:-} found=
  local -a f; local -A known
  [[ -e $STORE/record.tsv ]] || { print -r -- "There are no reports in $STORE yet."; is_admin || print "Reports from runs with admin rights need sudo in front."; return 1 }
  while IFS= read -r line; do
    (( n++ ))
    f=("${(@ps:\t:)line}")
    body=${line%$TAB*}
    _sha_text "$body"
    if [[ ${#f} != 7 || $f[7] != "$VALUE" || $f[6] != "$before" ]]; then print -r -- "Line $n of the record was changed."; (( bad++ )); fi
    before=$f[7]; [[ -n $link && $before == "$link" ]] && found="$f[1] ($f[2] $f[3])"
    if [[ $f[2] == run ]]; then
      known[$f[3]]=1
      if [[ ! -d $STORE/runs/$f[3] ]]; then print -r -- "The report $f[3] is missing."; (( bad++ ))
      elif ! folder_sha "$STORE/runs/$f[3]" || [[ $VALUE != "$f[4]" ]]; then print -r -- "The report $f[3] was changed."; (( bad++ )); fi
    elif [[ $f[2] == approve ]]; then known[approve:$f[3]]=$f[4]; fi
  done <"$STORE/record.tsv"
  for f in "$STORE"/runs/*(/N:t); do (( ${+known[$f]} )) || { print -r -- "The report $f isn't in the record."; (( bad++ )) }; done
  for f in ${${(M)${(k)known}:#approve:*}#approve:}; do
    [[ -e $STORE/approved/$f ]] || { print -r -- "The approved list $f is missing."; (( bad++ )) }
  done
  for f in "$STORE"/approved/*(N); do
    [[ -f $f && ! -L $f ]] || { print -r -- "${f:t} doesn't belong with the approved lists."; (( bad++ )); continue }
    VALUE=$(/usr/bin/shasum -a 256 <"$f")
    [[ ${known[approve:${f:t}]:-} == ${VALUE%% *} ]] || { print -r -- "The approved list ${f:t} was changed without approval."; (( bad++ )) }
  done
  (( bad )) && return 1
  print -r -- "All $n entries match. Newest link: $before"
  if [[ -z $link ]]; then print -r -- "To check against a copy kept somewhere else, run: lucy-audit verify, then the link from one of Lucy's emails."
  elif [[ -n $found ]]; then print -r -- "Your link is in the record, from $found. Nothing up to then was rewritten."
  else print -r -- "Your link isn't in the record. Either it was typed wrong, or somebody rewrote the record."; return 1; fi
}

# told FINGERPRINT: the same thing in words a person can judge
told() {
  local part value rest words=
  for part in "${(@s: | :)1}"; do
    value=${part##* } rest=; [[ $part == *" "* ]] && rest="${part% *} "
    case $value in
      signed:*) value="made by ${${value#signed:}%%:*} as ${value#signed:*:}" ;;
      apple:*) value="Apple's own" ;;
      none) value="no maker named" ;;
      [0-9a-f](#c64)) value="contents ${value[1,12]}" ;;
    esac
    words+="${words:+, }$rest$value"
  done
  print -r -- "$words"
}
# only_apple FINGERPRINT: does it only use Apple's own programs?
only_apple() {
  local part found=1
  for part in "${(@s: | :)1}"; do
    case $part in ((*" "|)apple:[^[:space:]]##) found=0 ;; [0-9a-f](#c64)) ;; *) return 1 ;; esac
  done
  return $found
}
# stands_out ID NAME FINGERPRINT: a program that nobody signed, that has no name, or that runs
# whatever it's told to, gets its own question
stands_out() {
  local runs=$3
  [[ $2 == *("(null)"|"Unknown Developer")* ]] && return 0
  case $1 in
    watch_startup) [[ $3 == *" | "* ]] && runs=${3#* | } ;;  # the first part is the startup file itself
    watch_helpers|watch_hidden_programs) ;;
    watch_background)  # MAKER | at URL | PROGRAM…
      [[ $3 == *" | /"* ]] || { [[ $3 == none* ]]; return }
      runs=/${3#* | /} ;;
    *) return 1 ;;
  esac
  [[ $runs == */${~RUNNER}" "* ]] && return 0
  [[ "$runs " == (*[[:space:]]|)[0-9a-f](#c64)" "* || $runs == *" "(missing|unreadable)* ]]
}
yes_typed() {  # QUESTION
  local reply
  print -rn -- "$1 Type yes to approve: "
  read -r reply
  [[ $reply == yes ]]
}

# differences ID SEEN OLD: what the last report saw that differs from what was approved. It fills the
# caller's own variables: names (all), changed (those that differ), odd (which get their own question),
# apple (new, and only Apple's programs), old, now, before, after, head and again.
differences() {
  local id=$1 line name no list=$3
  shape_of "$2"; no=$VALUE; (( no > 1 )) && head="#shape $no$NL"
  if [[ -e $list ]] && { shape_of "$list"; (( VALUE != no )) }; then again=1 list=; fi
  [[ -e $list ]] && for line in ${(f)"$(<$list)"}; do [[ $line == *$TAB* ]] || continue; name=${line%%$TAB*}; old[$name]+="$line$NL" before[$name]+="${before[$name]:+ | }${line#*$TAB}"; done
  for line in ${(f)"$(<$2)"}; do [[ $line == *$TAB* ]] || continue; name=${line%%$TAB*}; now[$name]+="$line$NL" after[$name]+="${after[$name]:+ | }${line#*$TAB}"; done
  names=(${(ouk)now} ${(ouk)old}); names=(${(ou)names})
  for name in $names; do
    [[ ${old[$name]:-} == "${now[$name]:-}" ]] && continue
    [[ $id == watch_settings ]] && (( ${SETTLED[(Ie)$name]} )) && continue
    changed+=("$name")
    if [[ -n ${after[$name]:-} ]] && stands_out $id "$name" "$after[$name]"; then odd+=("$name")
    elif [[ -z ${before[$name]:-} ]] && only_apple "$after[$name]"; then apple+=("$name"); fi
  done
  return 0
}
# approved_lines NAME…: the new list. Anything that isn't named stays as it was, so Lucy keeps reporting it.
approved_lines() {
  local name
  print -rn -- "$head"
  for name in $names; do
    if (( ${@[(Ie)$name]} )); then print -rn -- "${now[$name]:-}"; else print -rn -- "${old[$name]:-}"; fi
  done
}

# approve_list ID SEEN OLD NEW: shows what changed, asks, and writes the approved lines to NEW.
approve_list() {
  local name was is said=0 head= again=0; local -A old now before after
  local -a names changed odd apple plain good
  differences $1 "$2" "$3"
  (( again )) && print -r -- "  Lucy records more about these now, so she shows all of them again."
  plain=(${changed:|odd})
  for name in $plain; do
    (( ${apple[(Ie)$name]} )) && continue
    was=${before[$name]:-} is=${after[$name]:-}
    if [[ -z $was ]]; then print -r -- "  New: $name, $(told "$is")"
    elif [[ -z $is ]]; then print -r -- "  Gone: $name, which was $(told "$was")"
    else print -r -- "  Changed: $name"; print -r -- "    before: $(told "$was")"; print -r -- "    now:    $(told "$is")"; fi
  done
  (( ${#apple} )) && print -r -- "  New, and only uses Apple's own programs: ${(j:, :)apple}"
  (( ${#changed} )) || print -r -- "  (none)"
  if (( ${#plain} || ! ${#changed} )); then
    if yes_typed "Do you recognise all of these?"; then said=1 good=($plain); else print -r -- "Left as they were."; fi
  fi
  for name in $odd; do
    was=${before[$name]:-} is=$after[$name]
    print -r -- "  Look at this one by itself: $name"
    [[ -n $was ]] && print -r -- "    before: $(told "$was")"
    print -r -- "    now:    $(told "$is")"
    if yes_typed "Do you know what this one is?"; then said=1; good+=("$name"); else print -r -- "Left as it was."; fi
  done
  approved_lines "$good[@]" >"$4"
  (( said ))  # when nothing was approved, there's nothing to record
}

# newest_run sets RUN to the last report. It's the only one that can be approved. SETTLED gets the settings
# that a person changed through Lucy since then: that report is out of date about those.
typeset -ga SETTLED
newest_run() {
  local line; local -a f runs=("$STORE"/runs/*(/NOn))
  (( ${#runs} )) || die "Run lucy-audit first, so there's something to approve"
  RUN=$runs[1] SETTLED=()
  [[ -e $STORE/record.tsv ]] && while IFS= read -r line; do
    f=("${(@ps:\t:)line}")
    case ${f[2]:-} in run) [[ $f[3] == ${RUN:t} ]] && SETTLED=() ;; setting) SETTLED+=("$f[3]") ;; esac
  done <"$STORE/record.tsv"
  return 0
}
# still_open ID: 1 when everything the last report saw is approved already
still_open() {
  [[ $1 == watch_[a-z_]## && ${+CHECK_TITLE[$1]} == 1 && -f $RUN/seen/$1 ]] || die "The last report has nothing to approve for $1"
  shape_of "$RUN/seen/$1"; (( VALUE == ${SHAPE[$1]:-1} )) || die "The last report is from another version of Lucy. Run lucy-audit first"
  [[ -e $STORE/approved/$1 ]] || return 0
  /usr/bin/cmp -s "$RUN/seen/$1" "$STORE/approved/$1" && return 1
  [[ $1 == watch_settings ]] && (( ${#SETTLED} )) || return 0
  local head= again=0; local -A old now before after; local -a names changed odd apple
  differences "$1" "$RUN/seen/$1" "$STORE/approved/$1"
  (( again || ${#changed} ))
}
# keep_approval ID: records the list that's ready in pending, then puts it in place
keep_approval() {
  local sha new=$STORE/pending/$1
  sha=$(/usr/bin/shasum -a 256 <"$new") && add_record approve "$1" "${sha%% *}" "$(who_did_it)" && /bin/mv -f "$new" "$STORE/approved/$1" || die "Couldn't save the approval"
}
# Whoever used sudo. The Mac's password window leaves no name, so then it's whoever was at the screen.
who_did_it() {
  if [[ -n ${SUDO_USER:-} ]]; then print -r -- "$SUDO_USER"
  elif is_admin && [[ -n $LUCY_USER ]]; then print -r -- "an administrator, while $LUCY_USER was signed in"
  else /usr/bin/id -un; fi
}

approve_changes() {
  local id RUN left=0; local -a ids
  if [[ ${1:-} == --exactly ]]; then shift; approve_exactly "$@"; return; fi
  [[ -t 0 && -t 1 ]] || die "Approving needs a person at the keyboard"
  verify_store >/dev/null || die "Something in $STORE was changed. Run: lucy-audit verify"
  newest_run
  ids=("$@"); (( ${#ids} )) || ids=("$RUN"/seen/*(.N:t))
  print -r -- "These come from the report of ${RUN:t}."
  for id in $ids; do
    still_open "$id" || continue
    print -r -- "$NL$CHECK_TITLE[$id]"
    approve_list "$id" "$RUN/seen/$id" "$STORE/approved/$id" "$STORE/pending/$id" || { /bin/rm -f "$STORE/pending/$id"; (( left++ )); continue }
    keep_approval "$id"
    print "Approved."
    still_open "$id" && (( left++ ))
  done
  # Say so clearly, or a person keeps typing yes to a Terminal that has moved on.
  print -r -- ""
  (( left == 0 )) && print "All done. There's nothing left to approve. Your next report will count it." \
    || print -r -- "All done. You left something out of $left $( (( left == 1 )) && print list || print lists), so Lucy keeps reporting it."
}

# ---------- For a program with its own window, such as Lucy's app ----------
#
# "changes" says what's waiting, and "approve --exactly" approves what the person picked from that.
# Each list has a fingerprint of everything "changes" said about it: the report, every name, and how
# it was before and after. If any of that is different by the time the answer arrives, nothing is
# approved, so a person can't approve something they weren't shown.

# fingerprint_of ID: sets VALUE. Needs what differences filled in.
fingerprint_of() {
  local name all="${RUN:t}$NL$1$NL$again$NL" n=0
  # Every line of a list holds a tab, so a line without one can't be mistaken for part of it.
  for name in $changed; do all+="$(( ++n ))${NL}before$NL${old[$name]:-}now$NL${now[$name]:-}"; done
  _sha_text "$all"
}

list_changes() {  # prints JSON
  local id RUN name n kind sep= inner was is head again; local -A old now before after; local -a names changed odd apple
  newest_run
  print -r -- "{ \"report\": $(j "${RUN:t}"), \"lists\": ["
  for id in "$RUN"/seen/*(.N:t); do
    still_open "$id" || continue
    head= again=0 old=() now=() before=() after=() names=() changed=() odd=() apple=()
    differences "$id" "$RUN/seen/$id" "$STORE/approved/$id"; fingerprint_of "$id"
    print -r -- "$sep  {\"id\": $(j "$id"), \"title\": $(j "$CHECK_TITLE[$id]"), \"weight\": $(j "$CHECK_WEIGHT[$id]"), \"fingerprint\": $(j "$VALUE"), \"shown_again\": $(yes_no $again), \"changes\": ["
    n=0 inner= sep=",$NL"
    for name in $changed; do
      was=${before[$name]:-} is=${after[$name]:-} kind=changed
      [[ -z $was ]] && kind=new; [[ -z $is ]] && kind=gone
      print -rn -- "$inner    {\"number\": $(( ++n )), \"name\": $(j "$(plain_words "$name")"), \"kind\": \"$kind\", \"before\": $([[ -n $was ]] && j "$(plain_words "$(told "$was")")" || print null), \"now\": $([[ -n $is ]] && j "$(plain_words "$(told "$is")")" || print null)"
      print -rn -- ", \"alone\": $(yes_no $(( ${odd[(Ie)$name]} > 0 ))), \"apple\": $(yes_no $(( ${apple[(Ie)$name]} > 0 )))}"
      inner=",$NL"
    done
    print -rn -- "$NL  ]}"
  done
  print -r -- "$NL] }"
}

# approve_exactly ID:FINGERPRINT:NUMBERS…: the numbers come from "changes", with commas between them.
# An empty list has nothing to number, so there it's 0.
approve_exactly() {
  local part id n RUN head again; local -a f picks good ids names changed odd apple; local -A old now before after seen
  (( $# )) || die "Say what to approve. lucy-audit changes lists it"
  verify_store >/dev/null || die "Something in $STORE was changed. Run: lucy-audit verify"
  newest_run
  # Look at all of them before saving any.
  for part in "$@"; do
    [[ $part =~ '^watch_[a-z_]+:[0-9a-f]{64}:[0-9]{1,5}(,[0-9]{1,5})*$' ]] || die "Lucy can't read this answer. Nothing was approved"
    f=("${(@s.:.)part}"); id=$f[1] picks=("${(@s:,:)f[3]}")
    (( ${+seen[$id]} )) && die "$id is in there twice. Nothing was approved"
    seen[$id]=1; ids+=("$id")
    head= again=0 old=() now=() before=() after=() names=() changed=() odd=() apple=() good=()
    still_open "$id" && differences "$id" "$RUN/seen/$id" "$STORE/approved/$id" && fingerprint_of "$id" && [[ $VALUE == "$f[2]" ]] \
      || die "This changed since you were shown it. Look again. Nothing was approved"
    for n in $picks; do
      if (( ${#changed} )); then (( n >= 1 && n <= ${#changed} )) || die "$id has no number $n. Nothing was approved"; good+=("$changed[n]")
      else (( n == 0 )) || die "$id has no number $n. Nothing was approved"; fi
    done
    approved_lines "$good[@]" >"$STORE/pending/$id" || die "Couldn't save the approval"
  done
  for id in $ids; do keep_approval "$id"; done
  print -r -- "Approved. Your next report will count it."
}
