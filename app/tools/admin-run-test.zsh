#!/bin/zsh -f
# admin-run-test: proves that Set up and lucy-audit work when macOS starts them with admin rights, as
# the app asks it to. Build the app first, with --pictures. It adds an administrator with a known password, so it only runs on a throwaway machine.
#   zsh -f app/tools/admin-run-test.zsh --yes-break-this-mac
emulate -R zsh
setopt no_unset
[[ ${1:-} == --yes-break-this-mac && -n ${GITHUB_ACTIONS:-} ]] || { print -u2 "Only for a throwaway machine"; exit 64 }
HERE=${${(%):-%x}:A:h:h:h} WORD=$(/usr/bin/uuidgen)
sudo /usr/sbin/sysadminctl -addUser lucytest -password "$WORD" -admin 2>/dev/null
RUNS="/Library/Application Support/Lucy/runs"
# These machines carry several copies of Xcode, which take minutes each to verify.
sudo /bin/mkdir -p /private/var/parked && sudo /bin/mv /Applications/Xcode*.app(N) /private/var/parked/ || exit 1
as_macos() {  # COMMAND: what the app does, with the password typed in for it
  /usr/bin/osascript - "$1" "$WORD" <<'S'
on run a
  do shell script (item 1 of a) user name "lucytest" password (item 2 of a) with administrator privileges
end run
S
}
as_macos "/usr/bin/id; /bin/echo real \$(/usr/bin/id -ru) home \$HOME" || exit 1

print "Set up refuses a changed archive:"
/usr/bin/ditto "$HERE/app/build/Lucy.app" "$RUNNER_TEMP/Changed.app"; print x >>"$RUNNER_TEMP/Changed.app/Contents/Resources/engine.tar"
as_macos "$("$HERE/app/build/LucyShots" --set-up-command "$RUNNER_TEMP/Changed.app")" && exit 1
[[ ! -e /Library/Lucy ]] || { print "It installed something"; exit 1 }

print "Set up installs her, and she starts by herself:"
as_macos "$("$HERE/app/build/LucyShots" --set-up-command "$HERE/app/build/Lucy.app")" || exit 1
/bin/launchctl print system/looks.lucy.audit | /usr/bin/grep -E "state|program" || exit 1
began=$SECONDS
for n in {1..200}; do runs=("$RUNS"/*/results.json(N)); (( ${#runs} )) && break; sleep 3; done
(( ${#runs} == 1 )) || {
  print "Her first check-up left no report after $(( SECONDS - began )) seconds. What she's doing:"; sudo cat "$RUNS:h/stopped"
  sudo /bin/launchctl print system/looks.lucy.audit | /usr/bin/grep -E "state =|last exit"
  /bin/ps -axo pid,ppid,etime,time,stat,command | /usr/bin/grep -E "[l]ucy|[s]pctl|[c]odesign"; exit 1
}
print "Her first check-up took $(( SECONDS - began )) seconds"

print "Check now:"
sleep 5; as_macos "/Library/Lucy/bin/lucy-audit run" || exit 1
runs=("$RUNS"/*(NOn)) && (( ${#runs} == 2 )) || { print "There's no new report"; exit 1 }
/usr/bin/grep -q '"admin": true' "$runs[1]/results.json" || { print "She didn't have admin rights"; exit 1 }
print "An administrator's account can read it without sudo:"; /bin/ls -l "$runs[1]/results.json"; /usr/bin/head -c 300 "$runs[1]/results.json"
