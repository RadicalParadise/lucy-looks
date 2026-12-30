# harness.zsh: runs a real check against made-up answers from macOS.
# It swaps the one function that starts programs, so nothing on this machine is read.
emulate -R zsh
setopt no_nomatch extended_glob typeset_silent no_monitor
zmodload zsh/datetime zsh/zselect zsh/system zsh/stat || exit 70
LUCY_DIR=${${(%):-%x}:A:h:h}
for part in core settings audit report store schedule; do source "$LUCY_DIR/lib/$part.zsh" || exit 70; done
for part in cis more watch; do source "$LUCY_DIR/checks/$part.zsh" || exit 70; done

T=$(mktemp -d) || exit 70
trap '/bin/rm -rf -- "${T:?}"' EXIT
WORK=$T/work STORE=$T/store; mkdir -p $WORK $STORE/approved
ADMIN=1
typeset -a FAKES       # pattern, exit code, stdout, stderr; the last match wins
typeset -a MISSING     # tools that aren't there
MODE=fakes
LUCY_USER=alex LUCY_UID=501 LUCY_HOME=/Users/alex
typeset -gi OKS=0 BADS=0

is_admin() { (( ADMIN )) }
not_theirs() { [[ $1 != (/Users|/Applications|/private/tmp|/tmp|/opt|$T/planted|${T:A}/planted|/private/var/at/tabs/alex)(|/*) ]] }
have_tool() { [[ $MODE != gone ]] && (( ! ${MISSING[(I)$1]} )) }
exec_tool() {
  # An admin run reads personal settings through launchctl and zsh.
  [[ $1 == /bin/launchctl && $2 == asuser ]] && shift 10
  while [[ $1 == /usr/bin/env ]]; do shift; while [[ $1 == *=* ]]; do shift; done; done
  local call="$*" i
  case $MODE in
    empty) return 0 ;;
    broken) return 1 ;;
    noise) print "unexpected words"; print -u2 "unexpected words"; return 0 ;;
    denied) print -u2 "Operation not permitted"; return 1 ;;
  esac
  for (( i = ${#FAKES} - 3; i > 0; i -= 4 )); do
    if [[ $call == ${~FAKES[i]} ]]; then
      [[ -n $FAKES[i+2] ]] && print -r -- "$FAKES[i+2]"
      [[ -n $FAKES[i+3] ]] && print -ru2 -- "$FAKES[i+3]"
      return $FAKES[i+1]
    fi
  done
  print -ru2 -- "no made-up answer for: $call"; print -r -- "$call" >>"$T/unfaked"
  return 1
}
# fake PATTERN CODE [STDOUT [STDERR]]
fake() { FAKES+=("$1" "$2" "${3:-}" "${4:-}") }
reset() {
  FAKES=() MISSING=() ADMIN=1 MODE=fakes; CFG=(timeout 20) SKIP=() ACCEPT=()
  LUCY_USER=alex LUCY_UID=501 LUCY_HOME=/Users/alex
  # What an ordinary Mac without a company profile says.
  fake '/usr/bin/osascript *' 0 'not managed'
  fake '/usr/bin/head -c 1 *' 0 x
  fake '/usr/bin/defaults *' 1 '' 'The domain/default pair of (x, y) does not exist'
}
ok() { (( OKS++ )) }
bad() { (( BADS++ )); print -r -- "NOT OK  $1" }
typeset -gA COVER
# expect ID STATE [TEXT]: runs the check and compares
expect() {
  run_check $1
  COVER[$1:$2]=1
  if [[ $STATE == $2 && $VALUE == *"${3:-}"* ]]; then ok
  else bad "$1 (${NOTE:-}): wanted $2 ${3:-}, got $STATE: $VALUE"; fi
}
finish() { print -r -- "$OKS passed, $BADS failed"; (( BADS == 0 )) }
