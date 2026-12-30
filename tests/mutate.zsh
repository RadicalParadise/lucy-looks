#!/bin/zsh -f
# Do the tests notice when a check lies? Turns one "passed" into "failed", or the other way round,
# runs the tests, and expects them to complain. A change nobody notices is a gap in the tests.
#   zsh -f tests/mutate.zsh [HOW-MANY-AT-ONCE]
emulate -R zsh
setopt no_nomatch extended_glob no_monitor
SRC=${0:A:h:h}
if [[ ${1:-} == --one ]]; then
  file=$2 n=$3 test=cis; [[ $file == cis ]] || test=more
  T=$(mktemp -d) || exit 1
  trap '/bin/rm -rf -- "${T:?}"' EXIT
  cp -R "$SRC"/{lib,checks,settings,tests} "$T/"
  sed "${n}s/passed/PPP/g;${n}s/failed/passed/g;${n}s/PPP/failed/g" "$SRC/checks/$file.zsh" >"$T/checks/$file.zsh"
  zsh -f "$T/tests/$test-test.zsh" >/dev/null 2>&1 && print -r -- "UNNOTICED  checks/$file.zsh:$n  $(sed -n "${n}p" "$SRC/checks/$file.zsh")"
  exit 0
fi
for f in cis more watch; do
  grep -nE '\b(passed|passed_here|failed) "' "$SRC/checks/$f.zsh" | grep -v ':#' | sed "s/^\([0-9]*\):.*/$f \1/"
done >"${TMPDIR:-/tmp}/lucy-flips.$$"
flips=$(wc -l <"${TMPDIR:-/tmp}/lucy-flips.$$")
out=$(xargs -P "${1:-4}" -n 2 zsh -f "$SRC/tests/mutate.zsh" --one <"${TMPDIR:-/tmp}/lucy-flips.$$")
/bin/rm -f "${TMPDIR:-/tmp}/lucy-flips.$$"
[[ -n $out ]] && print -r -- "$out"
print -r -- "$(( flips )) lies told, $(( ${#${(f)out}} )) unnoticed"
[[ -z $out ]]
