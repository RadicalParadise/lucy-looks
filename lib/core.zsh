# core.zsh: how a check runs and how it may answer.
#
# A check ends the moment it calls passed, failed, waiting, unknown or not_here.
# Anything else (a crash, a timeout, no answer at all) becomes "unknown",
# so a check that didn't run can never look like a pass.

typeset -ga CHECK_IDS
typeset -gA CHECK_TITLE CHECK_AREA CHECK_WEIGHT CHECK_WHO CHECK_REF CHECK_FIX
typeset -gA CFG
typeset -g OUT= ERR= RC=0 CHECK_NOW= WORK= LUCY_USER= LUCY_UID= LUCY_HOME=
typeset -g VALUE= STATE=
typeset -g NL=$'\n' TAB=$'\t'

# check ID AREA WEIGHT WHO REF TITLE FIX
#   WEIGHT critical | important | minor
#   WHO    everyone | installed (only when the software is there) | role:NAME
check() {
  (( $# == 7 )) || { print -u2 "check $1: expected 7 fields, got $#"; exit 70 }
  (( ${+CHECK_TITLE[$1]} )) && { print -u2 "check $1 is defined twice"; exit 70 }
  CHECK_IDS+=("$1")
  CHECK_AREA[$1]=$2 CHECK_WEIGHT[$1]=$3 CHECK_WHO[$1]=$4 CHECK_REF[$1]=$5 CHECK_TITLE[$1]=$6 CHECK_FIX[$1]=$7
}

# ---------- Answers ----------

# Invisible characters and ones that reverse the text around them (U+200B-200F, 202A-202E, 2066-2069, FEFF).
typeset -ga SNEAKY=($'\xe2\x80'{$'\x8b',$'\x8c',$'\x8d',$'\x8e',$'\x8f',$'\xaa',$'\xab',$'\xac',$'\xad',$'\xae'} $'\xe2\x81'{$'\xa6',$'\xa7',$'\xa8',$'\xa9'} $'\xef\xbb\xbf')
# One line, and anything hidden shows as "?", so a name can't fake a second answer or pose as another.
plain_words() {  # the same words, without anything that could hide or fake some of them
  local s=${1//[$'\n\r\t']/ }
  s=${s//[[:cntrl:]]/?}
  print -r -- "${s//(${(~j:|:)SNEAKY})/?}"
}
clean() {
  local s; s=$(plain_words "$1")
  (( ${#s} > 900 )) && s="${s[1,900]}…"
  print -r -- "$s"
}
answer()   { print -r -u3 -- "$1$TAB$(clean "$2")"; exit 0 }
passed()   { answer pass "$1" }
failed()   { answer fail "$1" }
unknown()  { answer unknown "$1" }
waiting()  { answer waiting "$1" }  # she looked, and a person has to decide
not_here() { answer not_here "$1" }

# The protection is on, but only because somebody set it here.
passed_here() {
  [[ ${CFG[require_profiles]:-no} == yes ]] && failed "$1, but no company profile enforces it"
  passed "$1"
}

# ---------- Running macOS tools ----------
# The self-tests replace exec_tool, have_tool and is_admin. There is
# deliberately no setting or environment variable that can.

exec_tool() { "$@" }
have_tool() { [[ -x $1 ]] }
is_admin()  { (( EUID == 0 )) }

# An admin run uses admin rights only where macOS insists. For every other check the tools run as the
# person at the Mac, so a flaw in one of them, or a trap in a file it opens, gains nobody anything.
# The checks themselves keep the approved lists and the answers, where no other program can reach them.
# The real-Mac test compares every answer with and without this.
typeset -ga NEEDS_ADMIN=(security_software open_ports lucy_protected
  watch_startup watch_background watch_helpers watch_jobs watch_system_files watch_profiles
  os_root_disable os_world_writable_system_folder_configure system_settings_remote_management_disable
  system_settings_time_server_configure system_settings_time_server_enforce)
# admins_only TOOL PATH: 0 when nobody but an administrator could have put something here for TOOL to open.
# The path as it's written counts, and so does the place it leads to.
# Tools that only copy or add up bytes can't be tricked by what's in a file, just by a swapped one, so
# for those the folders count. A crontab is like that: the person's own, in a folder closed to them.
typeset -gA ADMINS_ONLY
# macOS keeps some folders in the name of its own service accounts, such as daemon. Numbers from 500 are people.
not_theirs() {  # PATH
  local -A s; local acl
  zstat -LH s -- "$1" 2>/dev/null && (( s[uid] < 500 && (s[mode] & 8#022) == 0 )) || return 1
  acl=$(/bin/ls -lde -- "$1") || return 1
  [[ $acl != *" allow "*(write|append|add_|delete|chown)* ]]
}
admins_only() {
  local p kind=reads answer; [[ $1 == (cat|head|shasum) ]] && kind=copies
  local key="$kind $2"; answer=${ADMINS_ONLY[$key]:-}
  if [[ -z $answer ]]; then
    answer=yes; [[ $2/ == */../* || -L $2 && ! -e $2 ]] && answer=no
    for p in "${2:a}" "${2:A}"; do
      [[ $kind == copies ]] && p=${p:h}
      while [[ $answer == yes ]]; do
        not_theirs "$p" || answer=no
        [[ $p == / ]] && break
        p=${p:h}
      done
    done
    ADMINS_ONLY[$key]=$answer
  fi
  [[ $answer == yes ]]
}
# as_who CHECK TOOL ARG…: 0 when this tool should run as the person
as_who() {
  local id=$1 tool=$2; shift 2
  is_admin && [[ -n $LUCY_USER ]] || return 1
  [[ -n ${(M)@:#$WORK/*} ]] && return 1  # her own notes, which only she can read
  (( ${NEEDS_ADMIN[(Ie)$id]} )) || return 0
  # A startup item can name a file anywhere. What the person could have planted or changed is never
  # opened with admin rights, wherever it is.
  [[ ${tool:t} == (plutil|codesign|cat|head|shasum) ]] || return 1
  local p; for p in "${(@M)@:#/*}"; do admins_only "${tool:t}" "$p" || return 0; done
  return 1
}

# run TOOL [ARG…] sets OUT, ERR and RC. Tools always have a full path.
run() {
  [[ $1 == /* ]] || { print -u2 "run needs a full path: $1"; exit 70 }
  have_tool "$1" || unknown "${1:t} isn't on this Mac"
  if [[ $1 != /bin/launchctl || ${2:-} != asuser ]] && as_who "$CHECK_NOW" "$@"; then
    set -- /bin/launchctl asuser "$LUCY_UID" /bin/zsh -fc "$AS_USER" lucy "$LUCY_USER" "$LUCY_UID" "$LUCY_HOME" "$@"
  fi
  exec_tool "$@" >"$TRY.out" 2>"$TRY.err" 3>&- </dev/null
  RC=$?
  OUT=$(<"$TRY.out") ERR=$(<"$TRY.err")
  # Zsh couldn't switch to the person, so the tool never ran.
  [[ $1 == /bin/launchctl && ${2:-} == asuser ]] && (( RC == 97 )) && unknown "Couldn't switch to the account $LUCY_USER"
  return 0
}
run_ok() {
  run "$@"
  (( RC == 0 )) || unknown "${1:t} stopped with error $RC${ERR:+: ${ERR%%$NL*}}"
}

# The same, as the person at the Mac. Admin runs must not read root's settings by mistake.
# zsh gives up its admin rights by itself, because the lock doesn't allow sudo.
typeset -g AS_USER='USERNAME=$1; [[ $UID == $2 && $EUID == $2 ]] || exit 97; export HOME=$3 USER=$1 LOGNAME=$1; shift 3; cd /; exec "$@"'
run_user() {
  [[ -n $LUCY_USER ]] || unknown "Nobody is signed in, so personal settings can't be read"
  if is_admin; then
    have_tool "$1" || unknown "${1:t} isn't on this Mac"
    run /bin/launchctl asuser "$LUCY_UID" /bin/zsh -fc "$AS_USER" lucy "$LUCY_USER" "$LUCY_UID" "$LUCY_HOME" "$@"
  else
    run "$@"
  fi
}
run_user_ok() {
  run_user "$@"
  (( RC == 0 )) || unknown "${1:t} stopped with error $RC${ERR:+: ${ERR%%$NL*}}"
}
need_admin() { is_admin || unknown "Needs admin rights" }

# can_open FILE: 0 when it opens, 1 when it doesn't exist. A blocked file ends the check.
can_open() {
  run /usr/bin/head -c 1 "$1"
  (( RC == 0 )) && return 0
  [[ $ERR == *"No such file"* ]] && return 1
  unknown "Not allowed to read $1"
}

# find_ok [-part] [-L] ROOT ARG… : a find whose output must begin with ROOT itself.
# That proves the search ran, so an empty list means "nothing found".
# Leaves the matches in OUT, and RC says whether every part could be searched.
# With -part the caller promises to look at RC and ERR when nothing was found.
# -H follows ROOT if it's a link. Otherwise moving a folder and leaving a link would hide what's in it.
find_ok() {
  local how=-H part=; [[ $1 == -part ]] && { part=1; shift }
  [[ $1 == -L ]] && { how=-L; shift }
  local root=$1; shift
  run /usr/bin/find $how "$root" \( -path "$root" -o "$@" \) -print
  [[ ${OUT%%$NL*} == "$root" ]] || unknown "Couldn't search $root"
  if [[ $OUT == *$NL* ]]; then OUT=${OUT#*$NL}; else OUT=; fi
  [[ -z $OUT$part && $RC != 0 ]] && unknown "Could only search part of $root"
  return 0
}

# ---------- Reading settings ----------

norm() {
  case ${(L)1} in
    1|true|yes) print 1 ;;
    0|false|no) print 0 ;;
    *) print -r -- "$1" ;;
  esac
}

typeset -g MANAGED_JS='function run(a){const d=$.NSUserDefaults.alloc.initWithSuiteName(a[0]);if(!d.objectIsForcedForKey(a[1]))return "not managed";return "managed:"+ObjC.unwrap(d.objectForKey(a[1]))}'

# managed DOMAIN KEY: 0 and VALUE when a configuration profile enforces the setting.
managed() {
  VALUE=
  if [[ -n $LUCY_USER ]]; then run_user_ok /usr/bin/osascript -l JavaScript -e "$MANAGED_JS" "$1" "$2"
  else run_ok /usr/bin/osascript -l JavaScript -e "$MANAGED_JS" "$1" "$2"; fi
  case $OUT in
    "not managed") return 1 ;;
    managed:*) VALUE=$(norm "${OUT#managed:}"); return 0 ;;
    *) unknown "Couldn't tell whether a profile sets $2" ;;
  esac
}

_defaults_answer() {  # KEY
  VALUE=
  if (( RC == 0 )); then VALUE=$(norm "$OUT"); return 0; fi
  # The first is macOS 26, the other two are macOS 27.
  [[ $ERR == *("does not exist"|"Could not find key '"*"' in domain '"|"Domain '"*"' not found")* ]] && return 1
  unknown "Couldn't read the setting $1"
}
# system_pref DOMAIN-OR-PATH KEY / user_pref DOMAIN KEY / host_pref DOMAIN KEY
# 0 and VALUE when set, 1 when never set.
system_pref() {
  local file=$1; [[ $file == /* ]] || file=/Library/Preferences/$file
  file=${file%.plist}
  can_open "$file.plist" || { VALUE=; return 1 }
  run /usr/bin/defaults read "$file" "$2"; _defaults_answer "$2"
}
user_pref() { run_user /usr/bin/defaults read "$1" "$2"; _defaults_answer "$2" }
host_pref() { run_user /usr/bin/defaults -currentHost read "$1" "$2"; _defaults_answer "$2" }

# want SCOPE DOMAIN KEY VALUE UNSET GOOD BAD
#   SCOPE system | user | host | managed (only a profile can set it)
#   UNSET pass | fail | unknown: what it means when nobody ever set it
want() {
  local scope=$1 domain=$2 key=$3 good=$4 unset=$5 yes=$6 no=$7
  if managed "$domain" "$key"; then
    [[ $VALUE == "$good" ]] && passed "$yes, enforced by a profile"
    failed "$no, set by a profile"
  fi
  local set=1
  case $scope in
    system) system_pref "$domain" "$key" && set=0 ;;
    user)   user_pref "$domain" "$key" && set=0 ;;
    host)   host_pref "$domain" "$key" && set=0 ;;
    managed) ;;
    *) print -u2 "want: unknown scope $scope"; exit 70 ;;
  esac
  if (( set == 0 )); then
    [[ $VALUE == "$good" ]] && passed_here "$yes"
    failed "$no"
  fi
  case $unset in
    pass) passed_here "$yes" ;;
    fail) failed "$no" ;;
    *)    unknown "Never set on this Mac, so macOS's own default applies" ;;
  esac
}

# service_off LABEL NAME: neither loaded nor switched on for the next restart.
service_off() {
  local label=$1 name=$2
  run_ok /bin/launchctl print-disabled system
  [[ $OUT == *"=>"* ]] || unknown "launchctl gave no list of services"
  local list=$OUT
  run /bin/launchctl print "system/$label"
  (( RC == 0 )) && failed "$name is on"
  [[ $OUT$ERR == *"Could not find service"* ]] || unknown "launchctl couldn't say whether $name is loaded"
  [[ $list == *"\"$label\" => enabled"* ]] && failed "$name is set to start"
  passed_here "$name is off"
}

# plist_after KEY TYPE TEXT: the first value of that type after a key in an XML plist.
plist_after() {
  local flat=${3//$NL/ }
  [[ $flat =~ "<key>$1</key>[[:space:]]*(<array>[[:space:]]*)?<$2>([^<]*)</$2>" ]] || { VALUE=; return 1 }
  VALUE=${match[2]}
}
plist_bool() {  # KEY TEXT: sets VALUE to true or false
  local flat=${2//$NL/ }
  [[ $flat =~ "<key>$1</key>[[:space:]]*<(true|false)/>" ]] || { VALUE=; return 1 }
  VALUE=${match[1]}
}

limit() { print -r -- "${CFG[limit.$1]:-$2}" }

join_lines() { print -r -- "${${1%%$NL}//$NL/, }" }

# ---------- Running a check ----------

_kill_tree() {
  local kid
  for kid in $(/usr/bin/pgrep -P "$1" 2>/dev/null); do _kill_tree "$kid"; done
  kill -KILL "$1" 2>/dev/null
}

# macOS gives a scheduled run less of the processor and the disk, so each check may take longer then.
typeset -gi PATIENCE=1

# breathe SECONDS: after heavy work, a scheduled run rests twice as long as that work took, so the Mac
# isn't busy for long at a time. Resting stops at half the time limit, so it can't use the limit up.
# The check keeps the total in rested. A person who is waiting gets no rests, and neither does the very
# first check-up, because somebody has just set her up and wants to see a score.
breathe() {
  local -a reports=("${STORE:-}"/runs/*(N/))
  (( PATIENCE > 1 && ${#reports} )) || return 0
  local -F left=$(( ${CFG[timeout]:-120} * PATIENCE / 2.0 - rested )) rest=$(( $1 * 2 ))
  (( rest > left )) && (( rest = left ))
  (( rest >= 0.01 )) || return 0
  local -i ticks=$(( rest * 100 ))
  (( rested += rest )); zselect -t $ticks
  return 0
}

# run_check ID: sets STATE and VALUE (the detail).
run_check() {
  local id=$1 limit=$(( ${CFG[timeout]:-120} * PATIENCE )) pid line CHECK_NOW=$1 nap=1
  local -F ends
  # Its own files, so a stuck check that was stopped can't spill into the next one.
  local TRY=$WORK/try.$id
  if (( ! ${+functions[$id]} )); then STATE=unknown VALUE="This check has no code"; return; fi
  : >| "$TRY.answer"
  ( "$id" ) 3>"$TRY.answer" >/dev/null 2>"$TRY.crash" &
  pid=$!
  (( ends = EPOCHREALTIME + limit ))
  while kill -0 $pid 2>/dev/null; do
    (( EPOCHREALTIME > ends )) && { _kill_tree $pid; wait $pid 2>/dev/null; STATE=unknown VALUE="Took longer than $limit seconds"; return }
    # Looks often at first, because most checks are quick. A slow one doesn't need 50 looks a second.
    (( nap < 20 )) && (( nap++ )); zselect -t $nap
  done
  wait $pid; local rc=$?
  line=$(<"$TRY.answer")
  STATE=${line%%$TAB*} VALUE=${line#*$TAB}
  if (( rc != 0 )) || [[ $line == *$NL* ]] || [[ $STATE != (pass|fail|waiting|unknown|not_here) ]]; then
    STATE=unknown VALUE="The check stopped before it had an answer"
  fi
}
