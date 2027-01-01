# settings.zsh: reads a settings file as plain text. It is never run as code.

# Every setting Lucy knows is named here, in her own code. A file that names anything else is
# either a typo or somebody else's work, and both would quietly weaken the check-up, so she stops.

typeset -gA SKIP ACCEPT
typeset -g SETTINGS_PROBLEM=
typeset -ga SETTING_NAMES=(brand accent roles admins apps.allowed ports.allowed backup.other private_folders code_folders
  proxy.expected require_profiles macos.stay_on timeout every_days report.to report.from)
typeset -ga LIMIT_NAMES=(backup_days defer_days idle_seconds install_log_days lock_seconds lockout_minutes log_days
  password_days password_history password_length sudo_minutes time_servers update_days wrong_passwords)
typeset -ga ROLE_NAMES=(developer)
# The settings can't switch these off, because they're what notices a change to the settings.
typeset -ga ALWAYS_ON=(watch_settings lucy_protected)

_settings_bad() { SETTINGS_PROBLEM="$1"; return 1 }

known_setting() {  # NAME
  case $1 in
    software.?*) return 0 ;;
    limit.*) (( ${LIMIT_NAMES[(Ie)${1#limit.}]} )) ;;
    *) (( ${SETTING_NAMES[(Ie)$1]} )) ;;
  esac
}

load_settings() {  # FILE
  local file=$1 line key value n=0
  local -a f; local -A at; local day='2[0-9](#c3)-[01][0-9]-[0-3][0-9]'
  [[ -r $file ]] || { _settings_bad "Can't read $file"; return 1 }
  while IFS= read -r line || [[ -n $line ]]; do
    (( n++ ))
    line=${line## #}; line=${line%% #}
    [[ -z $line || $line == \#* ]] && continue
    [[ $line == *=* ]] || { _settings_bad "Line $n of ${file:t} has no = sign"; return 1 }
    key=${${line%%=*}%% #}; value=${${line#*=}## #}
    [[ $key =~ '^[A-Za-z0-9_.-]+$' ]] || { _settings_bad "Line $n of ${file:t} has a name Lucy can't use"; return 1 }
    # Two answers to one question: the second would quietly win.
    (( ${+at[$key]} )) && { _settings_bad "Line $n of ${file:t} sets $key again. Line $at[$key] already does"; return 1 }
    at[$key]=$n
    case $key in
      skip.*)
        [[ -n $value ]] || { _settings_bad "Line $n of ${file:t}: skipping a check needs a reason"; return 1 }
        SKIP[${key#skip.}]=$value ;;
      accept.*)
        # accept.CHECK = who | date accepted | review by | reason
        f=("${(@s:|:)value}"); f=("${(@)f## #}"); f=("${(@)f%% #}")
        [[ ${#f} == 4 && -n $f[1] && -n $f[4] && $f[2] == ${~day} && $f[3] == ${~day} ]] \
          || { _settings_bad "Line $n of ${file:t}: an accepted risk needs who | date | review by | reason"; return 1 }
        ACCEPT[${key#accept.}]="${(pj:\t:)f}" ;;
      *)
        known_setting "$key" || { _settings_bad "Line $n of ${file:t} names a setting that doesn't exist: $key"; return 1 }
        [[ -n $value ]] || { _settings_bad "Line $n of ${file:t}: $key has no value"; return 1 }
        CFG[$key]=$value ;;
    esac
  done <"$file"
  return 0
}

# A value she can't use would silently do nothing, or something else, so it stops the run too.
check_settings() {
  local id part; local -a f
  for id in ${(k)SKIP} ${(k)ACCEPT}; do
    (( ${+CHECK_TITLE[$id]} )) || { _settings_bad "The settings name a check that doesn't exist: $id"; return 1 }
    (( ${ALWAYS_ON[(Ie)$id]} )) && { _settings_bad "The settings try to switch off $id. It notices changes to Lucy herself, so it always runs"; return 1 }
  done
  [[ ${CFG[timeout]:-120} == <1-3600> ]] || { _settings_bad "timeout must be a number of seconds"; return 1 }
  [[ ${CFG[every_days]:-7} == <1-31> ]] || { _settings_bad "every_days must be a number from 1 to 31"; return 1 }
  [[ ${CFG[macos.stay_on]:-1} == <1-999> ]] || { _settings_bad "macos.stay_on must be a number, such as 26"; return 1 }
  [[ ${CFG[accent]:-#0E4A52} =~ '^#[0-9A-Fa-f]{6}$' ]] || { _settings_bad "accent must be a colour, such as #0E4A52"; return 1 }
  for id in require_profiles proxy.expected; do
    [[ ${CFG[$id]:-no} == (yes|no) ]] || { _settings_bad "$id must be yes or no"; return 1 }
  done
  for id in report.to report.from; do
    [[ ${CFG[$id]:-a@b.c} =~ '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$' ]] || { _settings_bad "$id must be one email address"; return 1 }
  done
  for part in "${(@s:,:)${CFG[code_folders]:-~/x}}"; do
    part=${${part## #}%% #}
    [[ $part == \~/?* && /$part/ != */(.|..)/* ]] || { _settings_bad "code_folders must be folders in your own, such as ~/src, ~/work"; return 1 }
  done
  for part in ${=${CFG[roles]:-}//,/ }; do
    (( ${ROLE_NAMES[(Ie)$part]} )) || { _settings_bad "roles names one that doesn't exist: $part. Lucy knows: ${(j:, :)ROLE_NAMES}"; return 1 }
  done
  for part in ${(s:,:)${CFG[ports.allowed]:-}}; do
    [[ ${${part## #}%% #} == ?*:(<1-65535>|\*) ]] || { _settings_bad "ports.allowed must look like program@maker:port. This part doesn't: $part"; return 1 }
  done
  for id in ${(k)CFG}; do
    [[ $id == limit.time_servers ]] && continue
    [[ $id == limit.* && $CFG[$id] != <-> ]] && { _settings_bad "$id must be a number"; return 1 }
    [[ $id == software.* ]] || continue
    f=("${(@s:|:)CFG[$id]}"); f=("${(@)f## #}"); f=("${(@)f%% #}")
    [[ ${#f} == <3-5> && $f[1] == /* && $f[2] =~ '^[A-Z0-9]{10}$' && -n $f[3] ]] \
      || { _settings_bad "$id must be path | Apple team ID | program name, then a background service and a system extension if it has them"; return 1 }
  done
  return 0
}

# What to do about it. Somebody who can change this file already has admin rights.
settings_advice() {  # FILE
  print -r -- "Lucy didn't check anything, because settings she can't trust could hide a problem.
  If you wrote that line, correct it in $1 and run her again.
  If you didn't, somebody with admin rights may have changed your settings. In that case:
    1. Don't approve anything, and don't type passwords on this Mac.
    2. Disconnect it from the internet, but leave it on and keep the file. It's evidence.
    3. Tell whoever looks after security. From another device, change the passwords you use here.
    4. Compare the file with your own copy before you put that one back."
}

# Settings a person can change without an editor. The rest could allow a program or lower a limit.
typeset -ga CHANGEABLE=(report.to every_days)
change_setting() {  # NAME [VALUE]
  local name=${1:-} value=${2:-} WAS
  (( ${CHANGEABLE[(Ie)$name]} )) || die "This only changes: ${(j:, :)CHANGEABLE}. For anything else, edit $STORE/settings.conf"
  [[ $value != *[[:cntrl:]]* ]] || die "$name can't have a line break in it. Nothing was changed"
  write_setting "$name" "$value"
  if [[ $WAS == "$value" ]]; then print -r -- "$name is already ${value:-not set}."
  else print -r -- "$name was ${WAS:-not set}, and is now ${value:-not set}.$(own_change_words)"; fi
}

# leave_out CHECK REASON, and take_back CHECK. The report still lists the check, with the reason.
leave_out() {
  local id=${1:-} reason=${${2:-}## ##} WAS
  reason=${reason%% ##}
  _can_leave_out "$id"
  [[ -n $reason ]] || die "Leaving a check out needs a reason. Nothing was changed"
  (( ${#reason} <= 200 )) || die "The reason can't be longer than 200 characters. Nothing was changed"
  [[ $reason != *[[:cntrl:]]* && $reason == "$(plain_words "$reason")" ]] || die "The reason has a character in it that Lucy can't use. Nothing was changed"
  write_setting "skip.$id" "$reason"
  print -r -- "Lucy now leaves out \"$CHECK_TITLE[$id]\".$(own_change_words)"
}
take_back() {
  local id=${1:-} WAS
  _can_leave_out "$id"
  write_setting "skip.$id" ""
  if [[ -z $WAS ]]; then print -r -- "Lucy wasn't leaving out \"$CHECK_TITLE[$id]\"."
  else print -r -- "Lucy checks \"$CHECK_TITLE[$id]\" again.$(own_change_words)"; fi
}
_can_leave_out() {  # CHECK
  [[ $1 == [a-z0-9_-]## ]] && (( ${+CHECK_TITLE[$1]} )) || die "There's no check with that name. lucy-audit list shows them. Nothing was changed"
  (( ! ${ALWAYS_ON[(Ie)$1]} )) || die "\"$CHECK_TITLE[$1]\" notices changes to Lucy herself, so it always runs. Nothing was changed"
}

# write_setting NAME VALUE: changes one line of this Mac's settings, or takes it out when VALUE is empty.
# Sets WAS to what it was before.
_setting_now() { [[ $1 == skip.* ]] && VALUE=${SKIP[${1#skip.}]:-} || VALUE=${CFG[$1]:-} }
write_setting() {
  local name=$1 value=$2 file=$STORE/settings.conf new=$STORE/pending/settings.conf from line key found=0 sha
  [[ ! -L $file ]] || die "$file is a link, so it isn't safe to change"
  from=$file; [[ -e $from ]] || from=$LUCY_DIR/settings/default.conf
  owned_safely "$from" || die "Only an administrator should be able to change $from. Fix that first"
  CFG=() SKIP=() ACCEPT=()
  load_settings "$from" && check_settings || { print -ru2 -- "lucy-audit: $SETTINGS_PROBLEM."; settings_advice "$from" >&2; exit 78 }
  _setting_now "$name"; WAS=$VALUE
  [[ $WAS == "$value" ]] && return 0
  while IFS= read -r line || [[ -n $line ]]; do
    key=${${${line%%=*}## #}%% #}
    if [[ $line == *=* && $key == "$name" ]]; then found=1; [[ -z $value ]] || print -r -- "$name = $value"
    else print -r -- "$line"; fi
  done <"$from" >"$new" || die "Couldn't write the settings. Nothing was changed"
  if (( ! found )) && [[ -n $value ]]; then print -r -- "$name = $value" >>"$new" || die "Couldn't write the settings. Nothing was changed"; fi
  # Read it back the way a run will, before it counts.
  CFG=() SKIP=() ACCEPT=()
  load_settings "$new" && check_settings && _setting_now "$name" && [[ $VALUE == "$value" ]] || { /bin/rm -f "$new"; die "${SETTINGS_PROBLEM:-The new settings came out wrong}. Nothing was changed" }
  # The part that sends the email runs as the person, so an administrator's account has to be able to read this.
  if (( EUID == 0 )) && [[ $OSTYPE == darwin* ]]; then /usr/sbin/chown 0:80 "$new" || die "Couldn't protect the settings. Nothing was changed"; fi
  /bin/chmod 640 "$new" && sha=$(/usr/bin/shasum -a 256 <"$new") || die "Couldn't protect the settings. Nothing was changed"
  add_record setting "$name" "${sha%% *}" "$(who_did_it)" && /bin/mv -f "$new" "$file" || die "Couldn't save the settings"
  approve_own_change "$name" "$value"
}

# approve_own_change NAME VALUE: a person just asked for exactly this change with the rights that approving
# needs, so the next report doesn't ask about it. Every other line of the approved list stays as it was,
# and a change made any other way is still news.
typeset -g OWN_CHANGE=
approve_own_change() {
  local list=$STORE/approved/watch_settings line; local -a SEEN keep
  OWN_CHANGE=asks
  [[ -f $list && ! -L $list && $1 != (brand|accent) ]] || return 0
  # Saving over a list that somebody tampered with would make it look approved.
  verify_store >/dev/null || return 0
  [[ -z $2 ]] || saw "$1" "$2"
  for line in ${(f)"$(<$list)"}; do [[ $line == "$1$TAB"* ]] || keep+=("$line"); done
  SEEN+=("$keep[@]")
  { (( ${#SEEN} )) && print -rl -- ${(ou)SEEN}; true } >"$STORE/pending/watch_settings" || die "The setting is saved, but approving it failed. Your next report asks about it"
  keep_approval watch_settings
  OWN_CHANGE=approved
}
own_change_words() { [[ $OWN_CHANGE == asks ]] && print -r -- " Your next report asks about it, like any changed setting." || print -r -- " It counts from your next report." }
