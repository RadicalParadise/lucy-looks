#!/bin/zsh -f
# The promises Lucy makes about every check, the score, the settings and the record.
source "${0:A:h}/harness.zsh"

# ---------- A check that can't run never passes ----------
# Every check, with every macOS tool missing, failing, silent, talking nonsense or refused.
CHECK_IDS=(${CHECK_IDS:#watch_settings})  # it reads no tool, only what Lucy already has
CFG_ALL=(timeout 20 roles developer admins alex software.Guard "/Applications/Guard.app | ABCDE12345 | Guard")
all_blind() {  # HOW: every check, with every tool failing in that way
  local how=$1 id; OKS=0 BADS=0 WORK=$T/blind-$1; mkdir "$WORK"
  for id in $CHECK_IDS; do
    reset; CFG=("$CFG_ALL[@]"); MODE=$how
    run_check $id
    if [[ $STATE == pass ]]; then bad "$id passed although every tool was $how: $VALUE"
    elif [[ $STATE == not_here && $id != homebrew_updates ]]; then bad "$id said it doesn't apply although every tool was $how: $VALUE"
    else ok; fi
  done
  print "$OKS $BADS" >"$T/blind-$how.sum"
}
HOWS=(gone broken empty noise denied) pids=()
for how in $HOWS; do all_blind $how & pids+=($!); done
wait $pids
for how in $HOWS; do read -r o b <"$T/blind-$how.sum" || { o=0 b=1; bad "the $how round stopped" }; (( OKS += o, BADS += b )); done

# ---------- Admin rights only where they're needed ----------
who() {  # USER|ROOT CHECK TOOL ARG…
  local want=$1; shift
  if as_who "$@"; then [[ $want == USER ]] && ok || bad "$* ran as the person"; else [[ $want == ROOT ]] && ok || bad "$* ran with admin rights"; fi
}
reset
who USER os_sip_enable /usr/bin/csrutil status
who ROOT open_ports /usr/sbin/lsof -nP
who USER watch_startup /usr/bin/plutil -extract Program raw -o - /Users/alex/Library/LaunchAgents/x.plist
who USER watch_startup /usr/bin/codesign --verify /Users/alex/.evil
who ROOT watch_startup /usr/bin/plutil -extract Program raw -o - /Library/LaunchDaemons/x.plist
who USER watch_startup /usr/bin/plutil -extract Program raw -o - /Users/alexandra/x.plist
who USER watch_startup /usr/bin/codesign --verify /private/tmp/evil
who USER watch_startup /usr/bin/shasum -a 256 /Library/../private/tmp/evil
who USER open_ports /usr/bin/codesign -dv --verbose=3 -a arm64 /opt/evil
who ROOT open_ports /usr/bin/codesign -dv --verbose=3 +501
who ROOT watch_helpers /usr/bin/codesign --verify "-R=anchor apple" /Library/PrivilegedHelperTools/x
evil="/opt/a]\$(touch $T/ran)[\`touch $T/ran\`"; who USER watch_startup /usr/bin/shasum -a 256 "$evil"; who USER watch_startup /usr/bin/shasum -a 256 "$evil"
[[ -e $T/ran ]] && bad "a file name ran as a command" || ok
mkdir "$T/planted"; : >"$T/planted/file"; ln -s "$T/planted/file" "$T/link"; ln -s "$T/planted/later" "$T/dangling"
for f in link dangling; do for tool in shasum codesign; do who USER watch_startup /usr/bin/$tool "$T/$f"; done; done
# The person's own crontab, in a folder that's closed to them
who ROOT watch_jobs /usr/bin/shasum -a 256 /private/var/at/tabs/alex
who USER watch_jobs /usr/bin/codesign --verify /private/var/at/tabs/alex
who ROOT os_anti_virus_installed /bin/cat "$WORK/xprotect-status"
LUCY_USER=; who ROOT os_sip_enable /usr/bin/csrutil status
reset; ADMIN=0; who ROOT os_sip_enable /usr/bin/csrutil status
for id in $NEEDS_ADMIN; do (( ${+CHECK_TITLE[$id]} )) && ok || bad "$id needs admin rights, but doesn't exist"; done
check t_switch Test critical everyone Test "Can't switch" "Fix it"; t_switch() { run /usr/bin/csrutil status; passed "yes" }
reset; fakes_=$functions[exec_tool]; exec_tool() { return 97 }; run_check t_switch; [[ $STATE == unknown && $VALUE == *switch* ]] && ok || bad "a failed switch gave $STATE"; functions[exec_tool]=$fakes_

# ---------- Checks that misbehave ----------
for id in t_crash t_silent t_slow t_forge t_good t_after; do check $id Test critical everyone Test "Test $id" "Fix it"; done
t_crash() { exit 3 }
t_silent() { : }
t_slow() { sleep 30; passed "too late" }
t_forge() { failed "one${NL}pass${TAB}two" }
t_good() { passed "yes" }
t_after() { ( passed "from inside" ); return 1 }
reset; CFG[timeout]=1
run_check t_crash; [[ $STATE == unknown ]] && ok || bad "a crash gave $STATE"
run_check t_silent; [[ $STATE == unknown ]] && ok || bad "silence gave $STATE"
start=$EPOCHREALTIME
run_check t_slow; [[ $STATE == unknown && $VALUE == *longer* ]] && ok || bad "a stuck check gave $STATE"
(( EPOCHREALTIME - start < 5 )) && ok || bad "a stuck check held everything up"
run_check t_forge; [[ $STATE == fail && $VALUE == "one pass two" ]] && ok || bad "a detail faked an answer: $STATE $VALUE"
run_check t_after; [[ $STATE == unknown ]] && ok || bad "a check that failed after answering gave $STATE"
run_check t_good; [[ $STATE == pass ]] && ok || bad "a good check gave $STATE"

# ---------- Accepted risks, skips, roles and the score ----------
CHECK_IDS=(t_good t_forge t_silent); TODAY=2026-12-27
reset; run_all
[[ $COUNT_OF[pass]$COUNT_OF[fail]$COUNT_OF[unknown] == 111 && $SCORE == 33 && $VERDICT == red ]] && ok || bad "score with an unknown: $SCORE $VERDICT"
ACCEPT[t_forge]="Alex${TAB}2026-12-01${TAB}2027-06-01${TAB}Needed"; run_all
[[ $R_STATE[t_forge] == accepted && $SCORE == 50 && $VERDICT == amber ]] && ok || bad "accepted risk: $R_STATE[t_forge] $SCORE $VERDICT"
ACCEPT[t_forge]="Alex${TAB}2026-01-01${TAB}2026-06-01${TAB}Needed"; run_all
[[ $R_STATE[t_forge] == fail && $R_DETAIL[t_forge] == *"look again"* ]] && ok || bad "an out-of-date acceptance still counted"
ACCEPT=(t_silent "Alex${TAB}2026-12-01${TAB}2027-06-01${TAB}Needed"); run_all
[[ $R_STATE[t_silent] == unknown ]] && ok || bad "accepting a risk hid a check that couldn't run"
ACCEPT=() SKIP=(t_forge "not for us" t_silent "not for us"); run_all
[[ $R_STATE[t_forge] == not_here && $R_DETAIL[t_forge] == *"not for us"* && $SCORE == 100 && $VERDICT == green ]] && ok || bad "skips"
CHECK_WHO[t_good]=role:developer SKIP=(); run_all
[[ $R_STATE[t_good] == not_here ]] && ok || bad "a developer check ran for everyone"
CFG[roles]="design developer"; run_all; [[ $R_STATE[t_good] == pass ]] && ok || bad "a developer check didn't run for a developer"

# ---------- The first line of the report agrees with the rest ----------
for id in t_wait t_minor; do check $id Test critical everyone Test "Test $id" "Fix it"; done
t_wait() { waiting "3 to look through" }
t_minor() { failed "small" }
CHECK_WEIGHT[t_minor]=minor
says() {  # VERDICT TEXT CHECK…
  local verdict=$1 text=$2; shift 2; CHECK_IDS=("$@"); reset; run_all; opening
  [[ $VERDICT == $verdict && "$SAY $GAPS" == *"$text"* ]] && ok || bad "$*: $VERDICT, $SAY $GAPS"
}
CHECK_WHO[t_good]=everyone
says green "Nothing I could check needs fixing" t_good
says amber "can't say this Mac is safe yet" t_good t_silent
says amber "couldn't check 2 important protections" t_silent t_crash t_minor
[[ "$SAY$VERDICT_TEXT" != *"look fine"* && $VERDICT_TEXT == "Can't say yet" ]] && ok || bad "she said it looks fine: $SAY $VERDICT_TEXT"
says amber "main protections look fine" t_good t_minor
says red "isn't working" t_forge t_silent t_wait
says amber "One important list is waiting for you" t_good t_wait t_minor
[[ $COUNT_OF[waiting] == 1 && $SCORE == 45 && $VERDICT_TEXT == "Waiting for you" ]] && ok || bad "waiting: $COUNT_OF[waiting] $SCORE $VERDICT_TEXT"
CHECK_WEIGHT[t_wait]=minor; says amber "One list is waiting for you. Run: lucy-audit approve" t_good t_wait
ACCEPT[t_wait]="Alex${TAB}2026-12-01${TAB}2027-06-01${TAB}Needed"; run_all; [[ $R_STATE[t_wait] == waiting ]] && ok || bad "accepting a risk hid a list nobody looked at"

# ---------- Settings ----------
conf() { SKIP=() ACCEPT=() SETTINGS_PROBLEM=; CFG=(); print -r -- "$1" >"$T/c.conf"; load_settings "$T/c.conf" && check_settings }
CHECK_IDS+=(open_ports)
conf 'brand = $(touch '$T'/ran) `touch '$T'/ran`' && [[ ! -e $T/ran && $CFG[brand] == '$(touch'* ]] && ok || bad "settings ran as code"
conf "skip.open_ports = We know" && [[ $SKIP[open_ports] == "We know" ]] && ok || bad "a good skip was refused"
conf "accept.open_ports = Alex | 2026-12-01 | 2027-06-01 | Support tool" && ok || bad "a good acceptance was refused: $SETTINGS_PROBLEM"
for text in "skip.open_ports =" "skip.no_such_check = x" "accept.open_ports = Alex | soon | later | x" "accept.open_ports = Alex | 2026-12-01 | 2027-06-01" "just words" "limit.idle_seconds = many" "macos.stay_on = path[1]" "accept.open_ports = Alex | 26-12-01 | 27-06-01 | x" "timeout = 0" \
  "port.allowed = x@ABCDE12345:1" "Timeout = 20" "limit.idle_second = 900" "limit.x = 1" "software. = x" "skip = x" "timeout.x = 3" "timeout = 20${NL}timeout = 30" "skip.open_ports = a${NL}skip.open_ports = b" \
  "admins =" "skip.watch_settings = no thanks" "accept.lucy_protected = Alex | 2026-12-01 | 2027-06-01 | x" "require_profiles = maybe" "proxy.expected = 1" "roles = developper" "accent = green" \
  "code_folders = src" "code_folders = /Users/alex/src" "code_folders = ~/" "code_folders = ~/src, ~/../sam" "code_folders = ~/src,, ~/work" "every_days = 0" "every_days = 90" "report.to = a@b.c, d@e.f" "report.to = me" "ports.allowed = x@ABCDE12345" "ports.allowed = x:1, y:70000" \
  "software.Guard = /Applications/Guard.app | ABCDE12345" "software.Guard = Guard.app | ABCDE12345 | Guard" "software.Guard = /Applications/Guard.app | ABCDE1234 | Guard"; do
  if conf "$text"; then bad "accepted a bad setting: $text"
  elif [[ -n $SETTINGS_PROBLEM ]]; then ok; else bad "no reason given for: $text"; fi
done
conf "software.Guard = /Applications/Guard.app | ABCDE12345 | Guard | | com.guard.filter${NL}ports.allowed = x@ABCDE12345:7070, y@apple:*${NL}limit.time_servers = a.example${NL}report.to = me@example.com${NL}roles = developer${NL}code_folders = ~/src , ~/My Work/code.d" && ok || bad "refused good settings: $SETTINGS_PROBLEM"
conf "brand = x${NL}${NL}# note${NL}port.allowed = y"; [[ $SETTINGS_PROBLEM == "Line 4 of c.conf"*"port.allowed" ]] && ok || bad "didn't name the line: $SETTINGS_PROBLEM"
# Every name the checks use is one the settings accept, and the other way round.
used=(${(u)${(f)"$(grep -rhoE 'CFG\[[a-z._]+\]' "$LUCY_DIR"/{lib,checks,bin} | sed 's/CFG.//;s/.$//')"}}) limits=(${(u)${(f)"$(grep -rhoE '[(]limit [a-z_]+' "$LUCY_DIR"/checks | sed 's/.limit //')"}})
[[ ${(j: :)${(o)used}} == ${(j: :)${(o)SETTING_NAMES}} ]] && ok || bad "settings in use: ${(oj: :)used}. Known: ${(oj: :)SETTING_NAMES}"
[[ ${(j: :)${(o)limits}} == ${(j: :)${(o)LIMIT_NAMES}} ]] && ok || bad "limits in use: ${(oj: :)limits}. Known: ${(oj: :)LIMIT_NAMES}"
used=(${(u)${(f)"$(print -rl -- $CHECK_WHO | grep '^role:' | sed 's/role://')"}}); [[ ${(j: :)${(o)used}} == ${(j: :)${(o)ROLE_NAMES}} ]] && ok || bad "roles in use: $used"
[[ $(settings_advice /x) == *"changed your settings"*"Don't approve"*"evidence"* ]] && ok || bad "no advice about a changed file"
CFG=(); load_settings "$LUCY_DIR/settings/default.conf" && check_settings && ok || bad "the default settings: $SETTINGS_PROBLEM"

# ---------- Reports and the record ----------
ADMIN=0 CHECK_IDS=(t_good t_forge) LOCKED=1 LOCK_FILES=1 LOCK_NET=1 LOCK_NAMES=0 STARTED=2026-12-27T10:00:00+0200 FINISHED=2026-12-27T10:01:00+0200 MACOS="macOS 26" CODE_SHA=x SETTINGS_SHA=y INSIDE=no
t_forge() { failed '<script>"\ & </script>' }
CFG=(timeout 20 accent 'red;}</style>') SKIP=() ACCEPT=(); run_all
mkdir -p "$STORE"/{runs,pending}
save_run && first=${RUN_DIR:t} && ok || bad "couldn't save"
WORK=$T/work2; mkdir "$WORK"
save_run && [[ ${RUN_DIR:t} != $first && -e $STORE/runs/$first/results.json ]] && ok || bad "the second report replaced the first"
grep -q '"detail": "<script>\\"\\\\ & </script>"' "$STORE/runs/$first/results.json" && ok || bad "results.json isn't escaped"
[[ ! -x /usr/bin/plutil ]] || /usr/bin/plutil -convert xml1 -o /dev/null "$STORE/runs/$first/results.json" && ok || bad "results.json isn't valid"
grep -q '<script>' "$STORE/runs/$first/report.html" && bad "a detail got into the page as code" || ok
grep -q "default-src 'none'" "$STORE/runs/$first/report.html" && ok || bad "the page would load things"
grep -q 'red;}' "$STORE/runs/$first/report.html" && bad "a setting got into the page's style" || ok
grep -q 'blocked her from changing files, connecting to the internet. Nothing blocked her from looking up website names' "$STORE/runs/$first/report.html" && ok || bad "the report doesn't say what the lock did"
grep -q '"locked": true, "lock": {"no_changes": true, "no_connections": true, "no_lookups": false}, "scoring": 4' "$STORE/runs/$first/results.json" && ok || bad "results.json doesn't say what the lock did"
verify_store >/dev/null && ok || bad "a clean record didn't verify"
CLEAN=$STORE n=0
spoil() {  # each time on a fresh copy
  STORE=$T/spoil$(( ++n )); cp -R "$CLEAN" "$STORE"
  eval "$2"; verify_store >/dev/null && bad "didn't notice: $1" || ok
}
spoil "an edited report" 'print x >>"$STORE/runs/$first/report.html"'
spoil "a missing report" 'mv "$STORE/runs/$first" "$T/moved"'
spoil "an extra file" 'print x >"$STORE/runs/$first/extra"'
spoil "an edited record" 'sed "1s/run/ran/" "$CLEAN/record.tsv" >"$STORE/record.tsv"'
spoil "a removed line" 'sed 1d "$CLEAN/record.tsv" >"$STORE/record.tsv"'
spoil "a planted report" 'mkdir "$STORE/runs/planted"'
spoil "a planted approval" 'print x >"$STORE/approved/watch_ssh"'
spoil "a link among the approvals" 'ln -s /etc/hosts "$STORE/approved/watch_ssh"'
print x >"$CLEAN/approved/watch_jobs"; STORE=$CLEAN; VALUE=$(/usr/bin/shasum -a 256 <"$CLEAN/approved/watch_jobs"); add_record approve watch_jobs "${VALUE%% *}" alex
verify_store >/dev/null && ok || bad "an approval didn't verify"
grep -q 'settings came from\|Her settings' "$STORE/runs/$first/report.html" && ok || bad "the report doesn't name its settings"
last_link; LINK=$VALUE
verify_store "$LINK" | grep -q "is in the record" && ok || bad "a link from an email wasn't found"
verify_store "${LINK/[0-9a-f]/x}" >/dev/null && bad "a wrong link was accepted" || ok
spoil "a removed approval" 'rm "$STORE/approved/watch_jobs"'

# ---------- Stopped halfway through saving ----------
halt() {  # each time on a fresh copy, with the two steps of saving taken apart
  STORE=$T/halt$(( ++n )); cp -R "$CLEAN" "$STORE"; mkdir -p "$STORE/pending"
  eval "$2"; finish_pending; [[ -z $(ls -A "$STORE/pending") ]] && verify_store >/dev/null && eval "$3" && ok || bad "$1: $(verify_store)"
}
newest() { local d=("$1"/*(/NOn:t)); print -r -- "$d[1]" }
LAST_RUN=$(newest "$CLEAN/runs")
folder_sha "$CLEAN/runs/$LAST_RUN"; RUN_SHA=$VALUE
halt "stopped before the record" 'mkdir "$STORE/pending/2027-01-01-000000"; print half >"$STORE/pending/2027-01-01-000000/results.json"' '[[ ! -e $STORE/runs/2027-01-01-000000 ]]'
halt "stopped between the record and the move" 'cp -R "$STORE/runs/$first" "$STORE/pending/2027-01-01-000000"; folder_sha "$STORE/pending/2027-01-01-000000"; add_record run 2027-01-01-000000 "$VALUE" alex' '[[ -e $STORE/runs/2027-01-01-000000/results.json ]]'
halt "stopped while saving an approval" 'print y >"$STORE/pending/watch_jobs"; VALUE=$(/usr/bin/shasum -a 256 <"$STORE/pending/watch_jobs"); add_record approve watch_jobs "${VALUE%% *}" alex' '[[ $(<"$STORE/approved/watch_jobs") == y ]]'
halt "stopped while a person was answering" 'print y >"$STORE/pending/watch_jobs"' '[[ $(<"$STORE/approved/watch_jobs") == x ]]'
halt "a working folder left behind" 'mkdir "$STORE/.work.abcdefgh"' '[[ ! -e $STORE/.work.abcdefgh ]]'
STORE=$T/halted; cp -R "$CLEAN" "$STORE"; cp -R "$STORE/runs/$first" "$STORE/pending/2027-01-01-000000"; folder_sha "$STORE/pending/2027-01-01-000000"
add_record run 2027-01-01-000000 "$VALUE" alex; print x >>"$STORE/pending/2027-01-01-000000/report.html"; finish_pending
verify_store >/dev/null && bad "a report that was edited while pending was saved as if nothing happened" || ok
STORE=$CLEAN

# ---------- Running by herself ----------
STORE=$T/sched; mkdir -p "$STORE/runs"
due 7 && ok || bad "a first run isn't due"
at() { local d; strftime -s d '%Y-%m-%d-%H%M%S' $(( EPOCHSECONDS - $1 )); rm -rf "$STORE"/runs/*; mkdir "$STORE/runs/$d${2:-}" }
at 3600; due 7 && bad "due an hour after a run" || ok
at $(( 6 * 86400 )); due 7 && bad "due a day early" || ok
at $(( 7 * 86400 - 3600 )) b; due 7 && ok || bad "not due after a week"
at $(( 90 * 86400 )); due 7 && ok || bad "not due after three months away"
at $(( -30 * 86400 )); due 7 && ok || bad "a report from the future switched her off"
_plist x.y "$AT_ONCE" /bin/zsh -f "/a & b" >"$T/x.plist"; grep -q '<string>/a &amp; b</string>' "$T/x.plist" && ok || bad "the startup file isn't escaped"
[[ ! -x /usr/bin/plutil ]] || /usr/bin/plutil -lint -s "$T/x.plist" && ok || bad "the startup file isn't valid"
if (( $+commands[python3] )); then for part in "$GENTLE" "$AT_ONCE"; do _plist x.y "$part" /bin/zsh -f "/a b"; done >"$T/two"; _plist x.y "$GENTLE" /a >"$T/y.plist"
  python3 -I -c 'import plistlib,sys
x,y=[plistlib.load(open(p,"rb")) for p in sys.argv[1:]]
assert y["ProcessType"]=="Background" and y["LowPriorityIO"] is True and y["Nice"]==10 and y["ProgramArguments"]==["/a"]
assert len(x["WatchPaths"])==2 and "ProcessType" not in x and x["StartInterval"]==3600' "$T/x.plist" "$T/y.plist" && ok || bad "the startup files don't say what they should"; fi

mkdir -p "$T/fake/bin" "$T/fake/settings"; print 'timeout = 20' >"$T/fake/settings/default.conf"
print '#!/bin/sh\necho ran $* >>'$T'/ran-it; cat '$T'/says >&2; exit $(cat '$T'/code)' >"$T/fake/bin/lucy-audit"; chmod 755 "$T/fake/bin/lucy-audit"
hourly() {  # CODE WORDS: what the hourly start does when a run would end like this
  rm -f "$T/ran-it"; print $1 >"$T/code"; print -r -- "$2" >"$T/says"
  ( LUCY_DIR=$T/fake; CFG=() SKIP=() ACCEPT=(); run_if_due ); RC=$?; [[ -e $T/ran-it ]]
}
ADMIN=1 LUCY_USER=alex; at 60
hourly 0 "" && bad "ran again within the hour" || ok
at $(( 8 * 86400 )); hourly 0 "" && [[ $(<"$T/ran-it") == "ran --patient run" ]] && ok || bad "a scheduled run isn't patient: $(<"$T/ran-it")"
at $(( 8 * 86400 )); hourly 1 "lucy-audit: The disk is full${NL}more" && [[ $RC == 1 && $(<"$STORE/stopped") == "The disk is full" ]] && ok || bad "a run that stopped wasn't noted"
at 60; hourly 0 "" && [[ ! -e $STORE/stopped ]] && ok || bad "after a stopped run she didn't try again, or kept the note"
at $(( 8 * 86400 )); hourly 1 "lucy-audit: Another run is still going"; [[ ! -e $STORE/stopped ]] && ok || bad "a run that was already going was called a problem"
at 60; print 'tiemout = 5' >"$STORE/settings.conf"; hourly 78 "lucy-audit: Line 1" && [[ $(<"$STORE/stopped") == "Line 1" ]] && ok || bad "changed settings waited until the next run was due"
rm "$STORE/stopped" "$STORE/settings.conf"; at $(( 8 * 86400 )); LUCY_USER=; hourly 0 "" && bad "ran while nobody was signed in" || ok

# ---------- Telling you about it ----------
source "$LUCY_DIR/lib/tell.zsh"
MINE=$T/mine; mkdir "$MINE"; TOLD=$T/told MAILED=$T/mailed
notify() { print -r -- "$1: $2" >>"$TOLD" }
send_mail() { print -r -- "$1$NL$2$NL${3:t}$NL${CFG[report.to]}" >>"$MAILED"; [[ ! -e $T/mail-is-broken ]] }
make_pdf() { print pdf >"$2" }
tells() {  # NOTE TEXT-OR-NOTHING: runs lucy-tell and looks at what it said
  : >"$TOLD"; CFG=() SKIP=() ACCEPT=(); tell_all
  if [[ -z $2 ]]; then [[ ! -s $TOLD ]] && ok || bad "$1: said $(<"$TOLD")"; else [[ $(<"$TOLD") == *"$2"* ]] && ok || bad "$1: said $(<"$TOLD")"; fi
}
rm -rf "$STORE"/runs/*; CHECK_IDS+=(watch_ssh); print 'timeout = 20' >"$STORE/settings.conf"
tells "no reports" "hasn't checked this Mac yet"; tells "no reports, again" ""
at 60; RUN=$(newest "$STORE/runs"); print '{ "score": 74, "verdict": "red" }' >"$STORE/runs/$RUN/results.json"; print "One thing is wrong.${NL}more" >"$STORE/runs/$RUN/summary.txt"; print page >"$STORE/runs/$RUN/report.html"
print -r -- "a${TAB}run${TAB}b${TAB}c${TAB}d${TAB}start${TAB}thelink" >"$STORE/record.tsv"
tells "a new report" "Lucy checked this Mac: 74 out of 100: One thing is wrong."; tells "the same report" ""
[[ ! -e $MAILED ]] && ok || bad "an email went out although no address is set"
print "timeout = 20${NL}report.to = me@example.com" >"$STORE/settings.conf"; touch "$T/mail-is-broken"
tells "an email that fails" "couldn't send"; [[ ! -e $MINE/emailed ]] && ok || bad "a failed email was ticked off"
rm "$T/mail-is-broken" "$MAILED"; tells "an email" ""
if [[ ${RUN[1,7]} == $(date +%Y-%m) ]]; then
  [[ $(<"$MAILED") == *"One thing is wrong"*"paste this code:${NL}thelink"*"Lucy never asks you"*"Lucy ${RUN[1,10]}.pdf"*"me@example.com"* ]] && ok || bad "the email: $(<"$MAILED")"
  rm "$MAILED"; tells "a second email" ""; [[ ! -e $MAILED ]] && ok || bad "two emails in one month"
fi
[[ ! -e $MAILED || $(<"$MAILED") != *sudo* ]] && ok || bad "the email teaches people to paste commands"
# While the app is open it does the talking, apart from what only this part knows.
program_of() { [[ $1 == 4242 ]] && print "$APP  "; [[ $1 == 4343 ]] && print /tmp/Lucy }
print 4242 >"$MINE/app-tells"; rm "$MINE/told"; tells "the app is open" ""; [[ -e $MINE/told ]] && ok || bad "she'll say it again when the app closes"
rm "$MINE/app-tells"; tells "the app closed" ""
for part in 4343 1 "" "4242; x" "a[\$(touch $T/ran3)]"; do print -r -- "$part" >"$MINE/app-tells"; rm "$MINE/told"; tells "app-tells says $part" "Lucy checked this Mac"; done; [[ ! -e $T/ran3 ]] && ok || bad "app-tells ran as code"
print 4242 >"$MINE/app-tells"; print x >"$STORE/stopped"; rm -f "$MINE/stopped"; tells "she stopped, with the app open" ""; rm "$STORE/stopped"
print 'tiemout = 20' >"$STORE/settings.conf"; rm -f "$MINE/settings"; tells "changed settings, with the app open" "settings have a problem"; print 'timeout = 20' >"$STORE/settings.conf"
rm -f "$MINE/app-tells" "$MINE/stopped" "$MINE/settings"
[[ -z $(ls "$MINE" | grep '^Lucy ') ]] && ok || bad "a copy of the report was left behind"
print "Line 3 names a setting that doesn't exist: x" >"$STORE/stopped"; tells "she stopped" "couldn't check this Mac: Line 3"; tells "she stopped, again the same day" ""; rm "$STORE/stopped"
print 'tiemout = 20' >"$STORE/settings.conf"; tells "changed settings" "settings have a problem"; print 'timeout = 20' >"$STORE/settings.conf"
mv "$STORE/runs/$RUN" "$STORE/runs/2026-01-05-100000"; tells "a missed run" "hasn't checked this Mac for"
STORE=$CLEAN

# ---------- Approving: what a person sees, and what a no leaves alone ----------
S1=${(l:64::1:)} S2=${(l:64::2:)} A_=$T/approve; mkdir "$A_"
tell() {  # ID ANSWERS SEEN [OLD]: runs the questions and keeps the screen in SCREEN, the list in LIST
  rm -f "$A_"/*; print -rn -- "$3" >"$A_/seen"; (( $# > 3 )) && print -rn -- "$4" >"$A_/old"
  SCREEN=$(print -rn -- "$2" | approve_list $1 "$A_/seen" "$A_/old" "$A_/new"); RC=$?; LIST=$(<"$A_/new")
}
shows() { [[ $SCREEN == *"$1"* ]] && ok || bad "approving doesn't show \"$1\": $SCREEN" }
GOOD="/a.plist$TAB$S1 | /opt/a signed:ABCDE12345:com.a" ODD="/b.plist$TAB$S1 | /opt/b $S2" APPLE="/c.plist$TAB$S1 | /usr/bin/true apple:com.apple.true"
SHELL_="/d.plist$TAB$S1 | /bin/bash apple:com.apple.bash"
tell watch_startup "yes${NL}yes$NL" "$GOOD$NL$ODD$NL$APPLE$NL"
(( RC == 0 )) && [[ $LIST == "$GOOD$NL$ODD$NL$APPLE" ]] && ok || bad "yes to everything: $RC $LIST"
shows "New: /a.plist, contents 111111111111, /opt/a made by ABCDE12345 as com.a"; shows "only uses Apple's own programs: /c.plist"; shows "by itself: /b.plist"
[[ $SCREEN != *"New: /b.plist"* ]] && ok || bad "an unsigned program was in the crowd"
tell watch_startup "yes${NL}no$NL" "$GOOD$NL$ODD$NL"; [[ $RC == 0 && $LIST == "$GOOD" ]] && ok || bad "no to the unsigned one: $RC $LIST"
tell watch_startup "no${NL}yes$NL" "$GOOD$NL$ODD$NL"; [[ $RC == 0 && $LIST == "$ODD" ]] && ok || bad "yes only to the unsigned one: $RC $LIST"
tell watch_startup "no${NL}no$NL" "$GOOD$NL$ODD$NL"; (( RC )) && ok || bad "a double no was recorded"
tell watch_startup "" "$GOOD$NL$ODD$NL"; (( RC )) && ok || bad "silence was taken for a yes"
tell watch_startup "yes$NL" "$SHELL_$NL"; shows "by itself: /d.plist"
tell watch_startup "no$NL" "$ODD$NL" "${ODD/$S2/$S1}$NL"; (( RC )) && [[ $LIST == "${ODD/$S2/$S1}" ]] && ok || bad "a refused change replaced what was approved"
shows "before: contents 111111111111, /opt/b contents 111111111111"; shows "now:    contents 111111111111, /opt/b contents 222222222222"
tell watch_system_extensions "yes$NL" "g${TAB}ABCDE12345 on$NL" "g${TAB}ABCDE12345 on${NL}h${TAB}ABCDE12345 on$NL"; shows "Gone: h, which was ABCDE12345 on"; [[ $RC == 0 && $LIST == g* && $LIST != *h* ]] && ok || bad "a removal wasn't approved"
tell watch_system_extensions "no$NL" "" "h${TAB}ABCDE12345 on$NL"; (( RC )) && [[ $LIST == h* ]] && ok || bad "a refused removal was approved"
tell watch_background "no${NL}no${NL}no$NL" "#shape 2${NL}a (1)${TAB}none | at file:///a$NL""b (2)${TAB}ABCDE12345 | at file:///b.plist | /bin/bash apple:com.apple.bash$NL""c (3)${TAB}ABCDE12345 | at file:///Applications/C.app/${NL}"
shows "by itself: a (1)"; shows "by itself: b (2)"; shows "New: c (3)"; shows "no maker named"; (( RC )) && ok || bad "three times no was recorded"
tell watch_background "yes$NL" "#shape 2${NL}c (3)${TAB}ABCDE12345 | at file:///C.app/$NL" "c (3)${TAB}ABCDE12345${NL}d (4)${TAB}none$NL"
shows "records more about these now"; [[ $RC == 0 && $LIST == "#shape 2${NL}c (3)"* && $LIST != *"d (4)"* ]] && ok || bad "an older list wasn't replaced: $RC $LIST"
tell watch_background "no$NL" "#shape 2${NL}c (3)${TAB}ABCDE12345 | at file:///C.app/$NL" "c (3)${TAB}ABCDE12345$NL"; (( RC )) && ok || bad "a no replaced an older list"
tell watch_background "no$NL" "(null) (Unknown Developer)${TAB}AAAAA11111$NL"; shows "by itself: (null)"
tell watch_helpers "no$NL" "tool$TAB$S1${NL}tool${TAB}signed:ABCDE12345:x$NL"; shows "by itself: tool"
tell watch_startup "no$NL" "/tmp/x$TAB$S1 | /tmp/y apple:z unreadable$NL"; [[ $SCREEN != *"only uses Apple"* ]] && ok || bad "a file's name posed as Apple's"
tell watch_ssh "yes$NL" ""; (( RC == 0 )) && [[ -z $LIST ]] && ok || bad "an empty list couldn't be approved"
tell watch_ssh "no$NL" ""; (( RC )) && ok || bad "a refused empty list was approved"

# ---------- Approving from Lucy's app: only what the person was shown ----------
die() { print -ru2 -- "lucy-audit: $1"; exit 1 }
owned_safely() { [[ $1 != "${NOT_SAFE:-}" ]] }  # the real one has its own tests below
STORE=$T/app RUN_=2027-01-02-030405; mkdir -p "$STORE"/{runs/$RUN_/seen,approved,pending}
seen_() { print -rn -- "$2" >"$STORE/runs/$RUN_/seen/$1" }
sealed() {  # makes the record fit what's there, as if she had saved it
  local f; rm -f "$STORE/record.tsv"; print x >"$STORE/runs/$RUN_/results.json"; folder_sha "$STORE/runs/$RUN_"; add_record run $RUN_ "$VALUE" alex
  for f in "$STORE"/approved/*(N); do VALUE=$(/usr/bin/shasum -a 256 <"$f"); add_record approve ${f:t} "${VALUE%% *}" alex; done
}
look_() { JSON=$(list_changes) }
print_of() { [[ $JSON =~ "\"id\": \"$1\"[^}]*\"fingerprint\": \"([0-9a-f]{64})\"" ]] && VALUE=$match[1] || VALUE=none }
exactly() { SCREEN=$( (approve_changes --exactly "$@") 2>&1 ); RC=$? }
untouched() { [[ -z $(diff -r "$STORE/approved" "$T/app-before") ]] && (( RC )) && ok || bad "$1: $RC $SCREEN" }
HOSTILE='/x"$(touch '$T'/ran2)]`touch '$T'/ran2`.plist'
seen_ watch_startup "$GOOD$NL$ODD$NL$APPLE$NL$HOSTILE$TAB$S1$NL"; seen_ watch_ssh ""; seen_ watch_helpers "tool${TAB}signed:ABCDE12345:x$NL"
print -r -- "tool${TAB}signed:ABCDE12345:old${NL}gone${TAB}$S1" >"$STORE/approved/watch_helpers"; sealed; look_
cp -R "$STORE/approved" "$T/app-before"
if (( $+commands[python3] )); then print -r -- "$JSON" | python3 -I -c '
import json,sys
d={l["id"]:l for l in json.load(sys.stdin)["lists"]}
s=d["watch_startup"]["changes"]; h=d["watch_helpers"]["changes"]
assert [c["number"] for c in s]==[1,2,3,4] and [c["name"][:3] for c in s]==["/a.","/b.","/c.","/x\""]
assert [c["alone"] for c in s]==[False,True,False,True] and [c["apple"] for c in s]==[False,False,True,False]
assert s[0]["before"] is None and s[0]["now"]=="contents 111111111111, /opt/a made by ABCDE12345 as com.a"
assert [(c["name"],c["kind"]) for c in h]==[("gone","gone"),("tool","changed")] and h[0]["now"] is None
assert d["watch_ssh"]["changes"]==[] and d["watch_startup"]["weight"]=="critical"' && ok || bad "the app can't read what changed: $JSON"; fi
print_of watch_startup; P1=$VALUE; print_of watch_helpers; P2=$VALUE; print_of watch_ssh; P3=$VALUE
exactly; untouched "approved without saying what"
for part in "watch_startup" "watch_startup:$P1" "watch_startup:$P1:" "watch_startup:$P1:1," "watch_startup:$P1:x" "watch_startup:$P1:0" "watch_startup:$P1:5" "watch_startup:$P1:1,5" "watch_startup:$P2:1" "watch_ssh:$P3:1" \
  "watch_nothing:$P1:1" "../watch_ssh:$P3:0" "watch_startup:$P1:1${NL}x" "watch_startup:$P1:a[\$(touch $T/ran2)]"; do exactly "$part"; untouched "took $part"; done
exactly "watch_startup:$P1:1" "watch_helpers:$P1:1"; untouched "saved the first although the second was wrong"
exactly "watch_startup:$P1:1" "watch_startup:$P1:2"; untouched "took one list twice"
exactly "watch_startup:$P1:1,3" "watch_ssh:$P3:0"
[[ $RC == 0 && $(<"$STORE/approved/watch_startup") == "$GOOD$NL$APPLE" && ! -s $STORE/approved/watch_ssh && -e $STORE/approved/watch_ssh ]] && verify_store >/dev/null && ok || bad "exactly two of them: $RC $SCREEN $(verify_store)"
[[ -z $(ls -A "$STORE/pending") && ! -e $T/ran2 ]] && ok || bad "something was left behind, or a name ran as code"
rm -rf "$T/app-before"; cp -R "$STORE/approved" "$T/app-before"
exactly "watch_startup:$P1:2"; untouched "an old answer still counted"
look_; [[ $JSON != *'"watch_ssh"'* && $JSON == *"/b.plist"* && $JSON != *"/a.plist"* ]] && ok || bad "what's left: $JSON"
print_of watch_startup; P1=$VALUE
seen_ watch_startup "$GOOD$NL${ODD/$S2/$S1}$NL$APPLE$NL$HOSTILE$TAB$S1$NL"; sealed; exactly "watch_startup:$P1:1"; untouched "approved another version of a program than the one it showed"
seen_ watch_startup "$GOOD$NL$ODD$NL$APPLE$NL$HOSTILE$TAB$S1$NL"; sealed; mv "$STORE/runs/$RUN_" "$STORE/runs/2027-01-03-030405"; RUN_=2027-01-03-030405; sealed; exactly "watch_startup:$P1:1"; untouched "approved from a report the person didn't see"
look_; print_of watch_startup; print x >>"$STORE/approved/watch_ssh"; cp "$STORE/approved/watch_ssh" "$T/app-before/"; exactly "watch_startup:$VALUE:1"; untouched "approved although the reports were tampered with"
LONG=/${(l:1500::a:)}/end.plist; : >"$STORE/approved/watch_ssh"; seen_ watch_startup "$LONG$TAB$S1$NL"; sealed; look_; [[ $JSON == *"/end.plist"* ]] && ok || bad "a long name lost its end"
seen_ watch_background "a (1)${TAB}none$NL"; sealed; ( list_changes ) >/dev/null 2>&1 && bad "offered a list from another version" || ok
rm "$STORE/runs/$RUN_/seen/watch_background"; seen_ watch_background "#shape 2${NL}c (3)${TAB}ABCDE12345 | at file:///C.app/$NL"; print -r -- "c (3)${TAB}ABCDE12345" >"$STORE/approved/watch_background"; sealed; look_
print_of watch_background; [[ $JSON == *'"shown_again": true'* ]] && exactly "watch_background:$VALUE:1" && [[ $RC == 0 && $(<"$STORE/approved/watch_background") == "#shape 2${NL}c (3)"* ]] && ok || bad "a list in an older form: $RC $SCREEN $JSON"
SUDO_USER= ADMIN=1 LUCY_USER=alex; [[ $(who_did_it) == *alex* ]] && ok || bad "the record won't say who was there"; ADMIN=0

# ---------- Changing a setting ----------
STORE=$T/set; mkdir -p "$STORE"/{runs,approved,pending}; SET=$STORE/settings.conf
sets() { SCREEN=$( (change_setting "$@") 2>&1 ); RC=$? }
sets report.to me@example.com
[[ $RC == 0 && $(tail -n 1 "$SET") == "report.to = me@example.com" && $(grep -vc '^report.to = ' "$SET") == $(grep -c '' "$LUCY_DIR/settings/default.conf") ]] && ok || bad "an address: $RC $SCREEN"
grep -q "${TAB}setting${TAB}report.to${TAB}" "$STORE/record.tsv" && ! grep -q example "$STORE/record.tsv" && verify_store >/dev/null && ok || bad "a changed setting isn't in the record"
sets report.to; [[ $RC == 0 && $(<"$SET") == "$(<"$LUCY_DIR/settings/default.conf")" ]] && ok || bad "taking out the last line: $RC $SCREEN"
print -r -- "# mine${NL}  every_days=3${NL}skip.open_ports = We know${NL}  report.to   = old@example.com${NL}brand = X" >"$SET"
sets report.to new@example.com; [[ $RC == 0 && $(<"$SET") == "# mine${NL}  every_days=3${NL}skip.open_ports = We know${NL}report.to = new@example.com${NL}brand = X" ]] && ok || bad "a new address: $(<"$SET")"
sets every_days 14; sets report.to; [[ $RC == 0 && $(<"$SET") == "# mine${NL}every_days = 14${NL}skip.open_ports = We know${NL}brand = X" && $SCREEN == *"now not set"* ]] && ok || bad "taking the address out: $(<"$SET")"
sets report.to; [[ $RC == 0 && $SCREEN == *already* ]] && ok || bad "taking it out twice: $SCREEN"
print -rn -- "timeout = 20" >"$SET"; sets every_days 5; [[ $(<"$SET") == "timeout = 20${NL}every_days = 5" ]] && ok || bad "a last line without an end: $(<"$SET")"
WAS=$(<"$SET")
for part in "report.to|me" "report.to|a@b.c, d@e.f" "report.to|a@b.c${NL}skip.open_ports = x" "every_days|0" "every_days|soon" "timeout|1" "skip.open_ports|x" "apps.allowed|x" "|x"; do
  sets "${part%%|*}" "${part#*|}"; [[ $RC != 0 && $(<"$SET") == "$WAS" && ! -e $STORE/pending/settings.conf ]] && ok || bad "accepted $part: $(<"$SET")"
done
NOT_SAFE=$SET; sets every_days 6; [[ $RC != 0 && $(<"$SET") == "$WAS" ]] && ok || bad "changed settings that others can write to"; NOT_SAFE=
print "tiemout = 5" >"$SET"; sets every_days 5; [[ $RC == 78 && $(<"$SET") == "tiemout = 5" ]] && ok || bad "changed a file that somebody else had been in: $RC"
mv "$SET" "$T/elsewhere"; ln -s "$T/elsewhere" "$SET"; sets every_days 5; (( RC )) && [[ -L $SET ]] && ok || bad "followed a link"
rm "$SET"; print "timeout = 9" >"$STORE/pending/settings.conf"; VALUE=$(/usr/bin/shasum -a 256 <"$STORE/pending/settings.conf"); add_record setting timeout "${VALUE%% *}" alex; finish_pending; [[ $(<"$SET") == "timeout = 9" ]] && ok || bad "stopped while saving a setting"

# ---------- Leaving a check out ----------
does() { SCREEN=$( ("$@") 2>&1 ); RC=$? }
STORE=$T/out; mkdir -p "$STORE"/{runs/2027-01-02-030405/seen,approved,pending}; RUN_=2027-01-02-030405 SET=$STORE/settings.conf WORK=$T/work3; mkdir "$WORK"
print -r -- "timeout = 20" >"$SET"
settings_seen() { CFG=() SKIP=() ACCEPT=(); load_settings "$SET" && check_settings; run_check watch_settings; [[ $STATE == "$1" ]] && ok || bad "$2: $STATE $VALUE" }
settings_seen waiting "nothing approved yet"; cp "$WORK/seen.watch_settings" "$STORE/runs/$RUN_/seen/watch_settings"
does leave_out open_ports "- We know; \$(touch $T/ran4) \"it's\""; [[ $RC == 0 && $SCREEN == *"next report asks"* && ! -e $STORE/approved/watch_settings ]] && ok || bad "approved a list nobody has looked at: $SCREEN"
does take_back open_ports; [[ $RC == 0 && $(<"$SET") == "timeout = 20" ]] && ok || bad "bringing a check back: $(<"$SET")"
cp "$WORK/seen.watch_settings" "$STORE/approved/watch_settings"; sealed
does leave_out open_ports "  - We know; \$(touch $T/ran4) \"it's\" "; [[ $RC == 0 && $(tail -n 1 "$SET") == "skip.open_ports = - We know; \$(touch $T/ran4) \"it's\"" && $SCREEN == *"counts from your next report"* && ! -e $T/ran4 ]] && ok || bad "leaving a check out: $RC $SCREEN"
verify_store >/dev/null && ok || bad "the record after leaving one out: $(verify_store)"
settings_seen pass "her own change came back as news"
look_; [[ $JSON != *watch_settings* ]] && ok || bad "the last report asks to take it back: $JSON"
does leave_out open_ports "Another reason"; [[ $(<"$SET") == "timeout = 20${NL}skip.open_ports = Another reason" ]] && settings_seen pass "a new reason" || bad "a new reason: $(<"$SET")"
does leave_out os_safari_prevent_cross-site_tracking_enable x; [[ $RC == 0 ]] && ok || bad "a name with a hyphen: $SCREEN"; does take_back os_safari_prevent_cross-site_tracking_enable
print "skip.watch_ssh = planted" >>"$SET"; settings_seen fail "a planted line"; does change_setting report.to me@example.com; settings_seen fail "her own change hid somebody else's"; [[ $VALUE == *watch_ssh* && $VALUE != *report.to* ]] && ok || bad "after both: $VALUE"
cp "$WORK/seen.watch_settings" "$STORE/runs/$RUN_/seen/watch_settings"; look_; [[ $JSON == *skip.watch_ssh* && $JSON != *'"report.to"'* ]] && ok || bad "both, in the app: $JSON"
print "skip.watch_dns${TAB}planted" >>"$STORE/approved/watch_settings"; does change_setting every_days 9; [[ $RC == 0 && $SCREEN == *"next report asks"* ]] && ! verify_store >/dev/null && ok || bad "a tampered list was saved as approved: $SCREEN"
WAS=$(<"$SET")
for part in "watch_settings|x" "lucy_protected|x" "no_such|x" "|x" "a b|x" "a[\$(touch $T/ran4)]|x" "../x|x" "open_ports|" "open_ports|   " "open_ports|a${NL}timeout = 1" "open_ports|a${TAB}b" "open_ports|a"$'\e'"[2J" "open_ports|a"$'\xe2\x80\xae'"b" "open_ports|${(l:201::x:)}"; do
  does leave_out "${part%%|*}" "${part#*|}"; [[ $RC != 0 && $(<"$SET") == "$WAS" && ! -e $T/ran4 ]] && ok || bad "left out: $part"
done
does take_back no_such; (( RC )) && ok || bad "brought back a check that doesn't exist"
does take_back web_proxy; [[ $RC == 0 && $SCREEN == *"wasn't leaving out"* && $(<"$SET") == "$WAS" ]] && ok || bad "bringing back one that was never out: $SCREEN"
SKIP=(open_ports x os_sip_enable x); [[ $(left_out_words) == " Your settings leave out 2, 1 of them critical." ]] && ok || bad "the report hides what's left out: $(left_out_words)"; SKIP=(); [[ -z $(left_out_words) ]] && ok || bad "nothing is left out"
t_slow() { /bin/sleep 1.5; passed "slow" }; CFG=(timeout 1); PATIENCE=1; run_check t_slow; [[ $STATE == unknown ]] && ok || bad "no limit"; PATIENCE=4; run_check t_slow; [[ $STATE == pass ]] && ok || bad "not patient: $VALUE"; PATIENCE=1
# Rests: twice the work, never past half the limit, and none while a person waits
naps() { local -F rested=0 began=$EPOCHREALTIME; local n; for n in "$@"; do breathe $n; done; TOOK=$(( EPOCHREALTIME - began )) RESTED=$rested }
CFG=(timeout 1); naps 5; (( TOOK < 0.2 )) && ok || bad "she rests while a person waits: $TOOK"
PATIENCE=4; naps 0.1 0.1; (( RESTED > 0.39 && RESTED < 0.41 && TOOK > 0.35 )) && ok || bad "a rest: $RESTED $TOOK"; naps 30 30; (( RESTED < 2.01 && TOOK < 3 )) && ok || bad "rests can use up the limit: $RESTED $TOOK"
WAS=$STORE STORE=$T/no-reports; mkdir -p "$STORE/runs"; naps 5; (( TOOK < 0.2 )) && ok || bad "she rests in her first check-up: $TOOK"; STORE=$WAS PATIENCE=1
STORE=$CLEAN

# ---------- An admin run only trusts what an administrator alone can change ----------
if (( EUID == 0 )); then
  A=~root; A=$(mktemp -d "${A:A}/lucy-guard.XXXXXXXX") || exit 70
  trap '/bin/rm -rf -- "${T:?}" "${A:?}"' EXIT
  chmod 755 "$A" && cp -R "$LUCY_DIR"/{bin,lib,checks,settings} "$A/" && chown -R 0:0 "$A" && chmod -R go-w "$A"
  guard() { "$A/bin/lucy-audit" list >/dev/null 2>&1 }
  guard && ok || bad "refused a safe copy"
  for part in "" /lib /lib/core.zsh /checks/cis.zsh; do
    chmod o+w "$A$part"; guard && bad "ran although others can change ${part:-her folder}" || ok; chmod o-w "$A$part"
    chown 12345 "$A$part"; guard && bad "ran although another account owns ${part:-her folder}" || ok; chown 0 "$A$part"
  done
  mv "$A/lib/report.zsh" "$A/moved"; ln -s "$A/moved" "$A/lib/report.zsh"; guard && bad "ran with a link in her folder" || ok
fi
finish
