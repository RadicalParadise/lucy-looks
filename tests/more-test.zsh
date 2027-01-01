#!/bin/zsh -f
# The checks beyond CIS, and the ten ways the old audit could mislead.
source "${0:A:h}/harness.zsh"
try() {
  local id=$1 state=$2 text=$3; shift 3
  reset; NOTE="$*"
  while (( $# )); do fake "$1" "${2:-0}" "${3:-}" "${4:-}"; shift $(( $# < 4 ? $# : 4 )); done
  (( ${#PRE} )) && CFG+=("$PRE[@]")
  expect "$id" "$state" "$text"
}
typeset -a PRE
GONE=": No such file or directory"
H=/Users/alex

# Updates, including the macOS 27 nagging
strftime -s LATELY '%Y-%m-%d' $(( EPOCHSECONDS - 2 * 86400 ))
SEEN_ON=("/usr/bin/defaults read *LastFullSuccessfulDate" 0 "$LATELY 08:00:00 +0000" "")
E="/usr/bin/plutil -extract RecommendedUpdates"
try pending_updates pass "as of $LATELY" "$SEEN_ON[@]" "$E raw*" 0 0 ""
try pending_updates pass None "$SEEN_ON[@]" "$E raw*" 1 "No value at that key path" ""
ONE=("$SEEN_ON[@]" "$E raw*" 0 1 "" "$E.0.Display Name*" 0 "macOS 27.3.1" "" "$E.0.Display Version*" 0 27.3.1 "")
try pending_updates fail 27.3.1 "$ONE[@]"
PRE=(macos.stay_on 26)
try pending_updates pass "on hold" "$ONE[@]"
try pending_updates fail "26.7.6" "$ONE[@]" "$E raw*" 0 2 "" "$E.1.Display Name*" 0 "macOS 26.7.6" "" "$E.1.Display Version*" 0 26.7.6 ""
try pending_updates fail "Safari" "$SEEN_ON[@]" "$E raw*" 0 1 "" "$E.0.Display Name*" 0 "Safari 27.1" "" "$E.0.Display Version*" 0 27.1 ""
PRE=()
try pending_updates unknown "hasn't checked"
for n in 0 1; do try pending_updates unknown "last looked on 2025-01-02" "/usr/bin/defaults read *LastFullSuccessfulDate" 0 "2025-01-02 08:00:00 +0000" "" "$E raw*" $n "${${n/0/0}/1/No value at that key path}" ""; done
try pending_updates unknown "no readable date" "/usr/bin/defaults read *LastFullSuccessfulDate" 0 "a[1] 08:00" "" "$E raw*" 0 0 ""

GRP="/usr/bin/dscl . -read /Groups/admin GroupMembership"
WHO=("/usr/bin/dscl . -list /Users UniqueID" 0 "_www      70${NL}alex      501${NL}root      0" "" "/usr/bin/dsmemberutil checkmembership *" 0 "user is not a member of the group" "")
PRE=(admins alex)
try admin_accounts pass alex "$WHO[@]" "$GRP" 0 "GroupMembership: root alex" ""
try admin_accounts fail "mallory" "$WHO[@]" "$GRP" 0 "GroupMembership: root alex mallory" ""
try admin_accounts fail "Not on your list: alexa" "$WHO[@]" "$GRP" 0 "GroupMembership: root alex alexa" ""
# A company's rule: whoever uses the Mac, plus one service account
PRE=(admins "signed-in, helpdesk")
try admin_accounts pass "alex, helpdesk" "$WHO[@]" "$GRP" 0 "GroupMembership: root alex helpdesk" ""
try admin_accounts fail "Not on your list: mallory" "$WHO[@]" "$GRP" 0 "GroupMembership: root alex helpdesk mallory" ""
try admin_accounts fail "not an administrator: helpdesk" "$WHO[@]" "$GRP" 0 "GroupMembership: root alex" ""
try admin_accounts fail "Not on your list: mallory. Missing: helpdesk" "$WHO[@]" "$GRP" 0 "GroupMembership: root alex mallory" ""
# The person using the Mac may have an ordinary account, which is safer
try admin_accounts pass "helpdesk" "$WHO[@]" "$GRP" 0 "GroupMembership: root helpdesk" ""
reset; CFG[admins]="signed-in, helpdesk" LUCY_USER=
fake "$GRP" 0 "GroupMembership: root alex helpdesk"; fake "$WHO[@]"; fake "/usr/bin/dsmemberutil *" 0 "user is not a member of the group"
expect admin_accounts unknown "Nobody is signed in"
PRE=()
try admin_accounts unknown "Add the right ones" "$WHO[@]" "$GRP" 0 "GroupMembership: root alex" ""
# An administrator the group's own list leaves out, and a second root
PRE=(admins alex)
G1="GroupMembership: root alex"
try admin_accounts fail "Not on your list: _www" "$WHO[@]" "$GRP" 0 "$G1" "" "/usr/bin/dsmemberutil checkmembership -U _www *" 0 "user is a member of the group" ""
try admin_accounts fail "same rights as root: ghost" "$WHO[@]" "$GRP" 0 "$G1" "" "/usr/bin/dscl . -list /Users UniqueID" 0 "alex 501${NL}ghost 0${NL}root 0" ""
try admin_accounts unknown "didn't say whether _www" "$WHO[@]" "$GRP" 0 "$G1" "" "/usr/bin/dsmemberutil *" 1 "" "error"
PRE=()

# Security software: genuine, and really running
APP=/Applications/Guard.app
PRE=(software.Guard "$APP | ABCDE12345 | GuardAgent | com.guard.agent")
RUNS=("/bin/ls -d $APP" 0 $APP "" "/usr/bin/codesign --verify *ABCDE12345*" 0 "" "" "/usr/sbin/lsof *-c GuardAgent*" 0 "p9${NL}ftxt${NL}n$APP/Contents/MacOS/GuardAgent" "" "/bin/launchctl print system/com.guard.agent" 0 x "")
try security_software pass Guard "$RUNS[@]"
try security_software fail "isn't installed" "$RUNS[@]" "/bin/ls -d $APP" 1 "" "ls: $APP$GONE"
try security_software fail "real maker" "$RUNS[@]" "/usr/bin/codesign *" 3 "" "failed to satisfy specified code requirement"
# The old audit passed when any program had the right name.
try security_software fail "isn't running" "$RUNS[@]" "/usr/sbin/lsof *" 0 "p9${NL}ftxt${NL}n/tmp/GuardAgent" ""
try security_software fail "service" "$RUNS[@]" "/bin/launchctl print *" 113 "" "Could not find service"
PRE=(software.Guard "$APP | ABCDE12345 | GuardAgent | | com.guard.filter")
ext() { reply=("/usr/bin/systemextensionsctl list" 0 "2 extension(s)$NL		ABCDE12345	com.guard.filter (1/1)	Guard	[terminated waiting to uninstall on reboot]$NL*	*	${2:-ABCDE12345}	com.guard.filter (2/2)	Guard	[$1]" "") }
ext "activated enabled"; try security_software pass Guard "$RUNS[@]" "$reply[@]"
ext "activated disabled"; try security_software fail "system extension is off" "$RUNS[@]" "$reply[@]"
ext "activated enabled" EEEEE66666; try security_software fail "system extension is off" "$RUNS[@]" "$reply[@]"
try security_software unknown "" "$RUNS[@]" "/usr/bin/systemextensionsctl list" 1 "" "error"
PRE=(software.Guard "$APP | nonsense")
try security_software unknown "aren't complete" "$RUNS[@]"
PRE=()
try security_software unknown "don't name any security software"

AP=("/usr/bin/find -? /Applications *" 0 "/Applications$NL/Applications/Good.app$NL/Applications/Odd.app" "" "/usr/sbin/spctl *" 0 "" "")
try app_signatures fail Broken "$AP[@]" "/usr/sbin/spctl *Good.app" 1 "" "internal error" "/usr/bin/find *" 0 "/Applications$NL/Applications/Good.app$NL/Applications/Broken.app" "" "/usr/sbin/spctl *Broken.app" 1 "" "Broken.app: bundle format unrecognized, invalid, or unsuitable"
REJ=("/usr/sbin/spctl *Odd.app" 3 "" "/Applications/Odd.app: rejected")
try app_signatures pass "All 2" "$AP[@]"
try app_signatures fail Odd "$AP[@]" "$REJ[@]"
PATIENCE=4; try app_signatures pass "All 2" "$AP[@]"; try app_signatures fail Odd "$AP[@]" "$REJ[@]"; PATIENCE=1
try app_signatures unknown Odd "$AP[@]" "/usr/sbin/spctl *Odd.app" 1 "" "internal error"
PRE=(apps.allowed "Odd, Other"); try app_signatures pass "" "$AP[@]" "$REJ[@]"; PRE=()

ST=("/usr/bin/find -? $H/Desktop *" 0 $H/Desktop "" "/usr/bin/find -? $H/Downloads *" 0 $H/Downloads "" "/usr/bin/find -? $H/Documents *" 0 $H/Documents "")
try stray_apps pass "" "$ST[@]"
try stray_apps fail Downloads/X.app "$ST[@]" "/usr/bin/find -? $H/Downloads *" 0 "$H/Downloads$NL$H/Downloads/X.app" ""
try stray_apps unknown Desktop "$ST[@]" "/usr/bin/find -? $H/Desktop *" 1 "" "Operation not permitted"

BR=("*/brew --version" 0 "Homebrew 5.0" "")
try homebrew_updates pass "" "$BR[@]" "*/brew outdated --quiet" 0 "" ""
try homebrew_updates fail "2 out of date: jq, wget" "$BR[@]" "*/brew outdated --quiet" 0 "jq${NL}wget" ""
reset; MISSING=(/opt/homebrew/bin/brew /usr/local/bin/brew); NOTE="no Homebrew"; expect homebrew_updates not_here ""

# Ports: a program the old audit couldn't see without admin rights
T_="/usr/sbin/lsof *-iTCP*"; U_="/usr/sbin/lsof *-iUDP*"
QUIET=("$T_" 0 "p1${NL}ccupsd${NL}f5${NL}PTCP${NL}n127.0.0.1:631" "" "$U_" 0 "p2${NL}cmDNSResponder${NL}f6${NL}PUDP${NL}n*:5353" "")
# made PID PATH ID TEAM: a signed program that is really running. TEAM is "apple" for a part of macOS.
made() {
  reply=("/usr/sbin/lsof * -p $1 -d txt *" 0 "p$1${NL}ftxt${NL}n$2${NL}ftxt${NL}n/x" "" "/usr/bin/codesign --verify +$1" 0 "" ""
    "/usr/bin/codesign -dv --verbose=3 +$1" 0 "" "CDHash=ab$1" "/usr/bin/codesign -dv --verbose=3 $2" 0 "" "CDHash=ab$1"
    "/usr/bin/codesign -dv --verbose=2 $2" 0 "" "Identifier=$3${NL}TeamIdentifier=${4/apple/not set}")
  if [[ $4 == apple ]]; then reply+=("/usr/bin/codesign --verify -R=anchor apple* $2" 0 "" "")
  else reply+=("/usr/bin/codesign --verify -R=anchor apple generic $2" 0 "" "" "/usr/bin/codesign --verify -R=anchor apple $2" 3 "" ""); fi
}
AD=/Applications/ExampleDesk.app/Contents/MacOS/ExampleDesk
made 9 /usr/libexec/rapportd com.apple.rapportd apple; RAPPORT=("$reply[@]")
made 2 /usr/sbin/mDNSResponder com.apple.mDNSResponder apple; QUIET+=("$reply[@]")
made 1 $AD com.any AAAAA11111; ANY=("$reply[@]")
RAP="p9${NL}crapportd${NL}PTCP${NL}n*:54896"
ON() { reply=("$T_" 0 "p1${NL}cExampleDesk${NL}f5${NL}PTCP${NL}n*:$1" "") }
try open_ports pass "Nothing is open" "$RAPPORT[@]" "/usr/sbin/lsof *-i*" 0 "$RAP" ""
try open_ports fail "rapportd (TCP 54896)" "$RAPPORT[@]" "/usr/sbin/lsof *-i*" 0 "$RAP" "" "/usr/sbin/lsof * -p 9 -d txt *" 0 "p9${NL}ftxt${NL}n/tmp/rapportd${NL}ftxt${NL}n/usr/libexec/rapportd" ""
try open_ports pass "Nothing is open" "$QUIET[@]"
try open_ports fail "mDNSResponder (UDP 5353)" "$QUIET[@]" "/usr/sbin/lsof * -p 2 -d txt *" 0 "p2${NL}ftxt${NL}n/tmp/mDNSResponder" "" "/usr/bin/codesign * /tmp/*" 1 "" ""
ON 4321; OPEN=("$QUIET[@]" "$ANY[@]" "$reply[@]")
try open_ports fail "ExampleDesk (TCP 4321)" "$OPEN[@]"
try open_ports fail "tool (UDP 4000)" "$QUIET[@]" "$U_" 0 "p1${NL}ctool${NL}f5${NL}PUDP${NL}n*:4000" ""
try open_ports pass "short-lived ports: ExampleDesk (UDP 61234)" "$QUIET[@]" "$ANY[@]" "$U_" 0 "p1${NL}cExampleDesk${NL}f5${NL}PUDP${NL}n*:61234" ""
# Finding devices nearby: listed for any program, unless it borrows macOS's name, was swapped or can't be read
NEAR=("$QUIET[@]" "$ANY[@]" "$U_" 0 "p1${NL}cExampleDesk${NL}f5${NL}PUDP${NL}n*:5353" "")
try open_ports pass "Nothing is open. Also looking for devices nearby: ExampleDesk (UDP 5353)" "$NEAR[@]"
try open_ports pass "nearby: ExampleDesk" "$NEAR[@]" "/usr/bin/codesign --verify *$AD" 1 "" "" "/usr/bin/shasum *" 0 "${(l:64::c:)}  x" ""
try open_ports fail "ExampleDesk (UDP 5353)" "$NEAR[@]" "/usr/bin/codesign --verify +1" 1 "" "invalid signature"
try open_ports fail "ExampleDesk (UDP 5353)" "$NEAR[@]" "/usr/sbin/lsof * -p 1 -d txt *" 1 "" ""
try open_ports fail "mDNSResponder (UDP 5353)" "$NEAR[@]" "$U_" 0 "p1${NL}cmDNSResponder${NL}f5${NL}PUDP${NL}n*:5353" ""
try open_ports fail "ExampleDesk (TCP 5353)" "$NEAR[@]" "$U_" 0 "p1${NL}cExampleDesk${NL}f5${NL}PTCP${NL}n*:5353" ""
PRE=(ports.allowed "Other@BBBBB22222:1, ExampleDesk@AAAAA11111:4321")
try open_ports pass "Only what you allow: ExampleDesk (TCP 4321)" "$OPEN[@]"
ON 9; try open_ports fail "ExampleDesk (TCP 9)" "$OPEN[@]" "$reply[@]"
# Borrowing the name isn't enough, whoever signed it, and neither is swapping the file afterwards.
FAKE_=("/usr/sbin/lsof * -p 1 -d txt *" 0 "p1${NL}ftxt${NL}n/tmp/ExampleDesk" "")
try open_ports fail "not made by AAAAA11111" "$OPEN[@]" "$FAKE_[@]" "/usr/bin/codesign * /tmp/ExampleDesk" 1 "" "" "/usr/bin/shasum *" 0 "${(l:64::c:)}  x" ""
made 1 /tmp/ExampleDesk com.any EEEEE66666; try open_ports fail "not made by AAAAA11111" "$OPEN[@]" "$reply[@]"
try open_ports fail "changed while it ran" "$OPEN[@]" "/usr/bin/codesign -dv --verbose=3 +1" 0 "" "CDHash=ffff"
try open_ports fail "changed while it ran" "$OPEN[@]" "/usr/bin/codesign --verify +1" 1 "" "invalid signature"
try open_ports fail "maker couldn't be read" "$OPEN[@]" "/usr/sbin/lsof * -p 1 -d txt *" 1 "" ""
try open_ports pass "Only what you allow" "$OPEN[@]" "/usr/bin/codesign -dv --verbose=3 $AD" 0 "" "CDHash=ffff" "/usr/bin/codesign -dv --verbose=3 -a x86_64 $AD" 0 "" "CDHash=ab1"
PRE=(ports.allowed "ExampleDesk:4321")
try open_ports fail "allowed by name only. Its maker is AAAAA11111" "$OPEN[@]"
PRE=(ports.allowed "ExampleDesk@${(l:64::c:)}:*")
try open_ports pass "Only what you allow" "$OPEN[@]" "$FAKE_[@]" "/usr/bin/codesign * /tmp/ExampleDesk" 1 "" "" "/usr/bin/shasum *" 0 "${(l:64::c:)}  x" ""
try open_ports fail "not made by" "$OPEN[@]" "$FAKE_[@]" "/usr/bin/codesign * /tmp/ExampleDesk" 1 "" "" "/usr/bin/shasum *" 0 "${(l:64::d:)}  x" ""
PRE=()
reset; fake "$T_" 1; fake "$U_" 1; NOTE="lsof found nothing"; expect open_ports unknown ""
reset; ADMIN=0; fake "$T_" 1; fake "$U_" 1; NOTE="no admin rights"; expect open_ports unknown "Without admin rights"
PX="/usr/sbin/scutil --proxy"
try web_proxy pass "" "$PX" 0 "<dictionary> {${NL}  HTTPEnable : 0${NL}}" ""
try web_proxy fail SOCKS "$PX" 0 "<dictionary> {${NL}  SOCKSEnable : 1${NL}}" ""
PRE=(proxy.expected yes); try web_proxy pass "" "$PX" 0 "<dictionary> {${NL}  HTTPSEnable : 1${NL}}" ""; PRE=()

# Secrets
LS=("/bin/ls -d *" 1 "" "ls$GONE"); for d in Desktop Downloads Documents Projects; do LS+=("/bin/ls -d $H/$d" 0 x ""); done
FD=(); for d in Desktop Downloads Documents Projects; do FD+=("/usr/bin/find -? $H/$d *" 0 $H/$d ""); done
try loose_secrets pass "None found by name in Desktop, Downloads, Documents, Projects" "$LS[@]" "$FD[@]"
SRC=("/bin/ls -d $H/src" 0 x "" "/usr/bin/find -? $H/src *" 0 "$H/src$NL$H/src/app/.env" "")
try loose_secrets fail "in: src" "$LS[@]" "$FD[@]" "$SRC[@]"
PRE=(code_folders "~/work/code , ~/src"); try loose_secrets pass "in Desktop, Downloads, Documents, work/code" "$LS[@]" "$FD[@]" "/bin/ls -d $H/work/code" 0 x "" "/usr/bin/find -? $H/work/code *" 0 "$H/work/code" ""; PRE=()
try loose_secrets unknown "None of your usual" "/bin/ls *" 1 "" "ls$GONE"
try loose_secrets fail "1 file(s) look like secrets, in: Downloads" "$LS[@]" "$FD[@]" "/usr/bin/find -? $H/Downloads *" 0 "$H/Downloads$NL$H/Downloads/client_secret.json" ""
[[ $VALUE != *client_secret* ]] && ok || bad "the report names a secret file"
try loose_secrets fail "in: Desktop, Downloads" "$LS[@]" "$FD[@]" "/usr/bin/find -? $H/Downloads *" 0 "$H/Downloads$NL$H/Downloads/a/x.pem" "" "/usr/bin/find -? $H/Desktop *" 0 "$H/Desktop$NL$H/Desktop/x.pem" ""
try loose_secrets unknown "part of" "$LS[@]" "$FD[@]" "/usr/bin/find -? $H/Documents *" 1 "$H/Documents" "Operation not permitted"
GR=("$LS[@]" "/usr/bin/find *" 0 "$H/Projects$NL$H/Projects/app/.git" "")
PRE=(roles developer)
try git_secrets not_here "code_folders" "/bin/ls *" 1 "" "ls$GONE"
try git_secrets unknown "Couldn't look in src" "$GR[@]" "/bin/ls -d $H/src" 1 "" "Operation not permitted" "*gitleaks git *" 0 "" ""
try git_secrets fail "Found in: two" "$GR[@]" "/bin/ls -d $H/src" 0 x "" "/usr/bin/find -? $H/src *" 0 "$H/src$NL$H/src/two/.git" "" "*gitleaks git *" 0 "" "" "*gitleaks git $H/src/two *" 3 "" ""
try git_secrets unknown "part of Projects" "$GR[@]" "/usr/bin/find *" 1 "$H/Projects$NL$H/Projects/app/.git" "Operation not permitted" "*gitleaks git *" 0 "" ""
try git_secrets not_here "no code projects in Projects" "$LS[@]" "/usr/bin/find *" 0 "$H/Projects" ""
try git_secrets pass "None in 1 projects, in Projects" "$GR[@]" "*gitleaks git *" 0 "" ""
try git_secrets fail app "$GR[@]" "*gitleaks git *" 3 "" ""
# The old audit counted a crash as clean.
try git_secrets unknown app "$GR[@]" "*gitleaks git *" 2 "" "panic"
GH="/usr/bin/git config --global core.hooksPath"
HK=("$GH" 0 "~/hooks" "" "/usr/bin/head -c 200000 $H/hooks/pre-commit" 0 "gitleaks protect" "")
try git_hook pass "" "$HK[@]" "/usr/bin/stat *" 0 755 ""
try git_hook fail "allowed to run" "$HK[@]" "/usr/bin/stat *" 0 644 ""
try git_hook fail "No hook" "$GH" 1 "" ""
try git_hook fail "file is missing" "$HK[@]" "/usr/bin/head -c 1 *" 1 "" "head$GONE"
try git_hook fail "doesn't run gitleaks" "$HK[@]" "/usr/bin/head -c 200000 *" 0 "echo hi" "" "/usr/bin/stat *" 0 755 ""
PRE=()
try private_folders pass "" "/bin/ls -d *" 0 x "" "/usr/bin/stat *" 0 700 ""
try private_folders fail .ssh "/bin/ls -d *" 0 x "" "/usr/bin/stat *" 0 700 "" "/usr/bin/stat *.ssh" 0 755 "" "/usr/bin/find *" 0 "$H/.ssh$NL$H/.ssh/id" ""
try private_folders not_here "" "/bin/ls *" 1 "" "ls$GONE"

strftime -s D1 '%Y-%m-%d 08:00:00 +0000' $(( EPOCHSECONDS - 2 * 86400 ))
TM='{ "Destinations" => [ 0 => { "DestinationID" => "X" "SnapshotDates" => [ '
try recent_backup pass "" "/usr/bin/plutil -p *" 0 "${TM}0 => 2024-01-01 08:00:00 +0000 1 => $D1" ""
try recent_backup fail "days ago" "/usr/bin/plutil -p *" 0 "${TM}0 => 2024-01-01 08:00:00 +0000" ""
try recent_backup fail "never been set up" "/usr/bin/head -c 1 *" 1 "" "head$GONE"
try recent_backup fail "No backup has finished" "/usr/bin/plutil -p *" 0 '{ "DestinationID" => "x" }' ""
try recent_backup fail "no backup disk" "/usr/bin/plutil -p *" 0 '{ "AutoBackup" => 0 }' ""
PRE=(backup.other Dropbox); try recent_backup not_here "can't check that"; PRE=()

LP=("/usr/bin/stat *" 0 "0|755|/" "")
KIDS="0|755|/a${NL}0|644|/b${NL}0|644|/c${NL}0|644|/d${NL}0|644|/e"
try lucy_protected pass "" "$LP[@]" "/usr/bin/find *" 0 "$KIDS" ""
try lucy_protected fail "Another account" "$LP[@]" "/usr/bin/find *" 0 "$KIDS${NL}501|644|/f" ""
try lucy_protected fail "Others can change f" "$LP[@]" "/usr/bin/find *" 0 "$KIDS${NL}0|666|/f" ""

# ---------- Changes ----------
SHA_A=${(l:64::a:)} SHA_B=${(l:64::b:)}
approve_seen() { cp "$WORK/seen.$1" "$STORE/approved/$1" }
# An approved list with nothing in it, as this version of Lucy writes it
empty_list() { { (( ${SHAPE[$1]:-1} > 1 )) && print "#shape $SHAPE[$1]" } >"$STORE/approved/$1" }
missing_dirs() { fake "/bin/ls -d *" 1 "" "ls$GONE"; fake '/usr/bin/head -c 1 *' 1 "" "head$GONE" }
# changes ID SETUP NAME: waiting before approval, pass after, fail when something is added or altered
changes() {
  local id=$1 setup=$2 name=$3
  reset; missing_dirs; $setup $SHA_A; NOTE="$id first look"; expect $id waiting "Nothing is approved yet"
  [[ $(<"$WORK/seen.$id") == *"$name"* ]] && ok || bad "$id didn't notice $name"
  approve_seen $id
  NOTE="$id approved"; expect $id pass "Nothing new"
  if [[ ${4:-} != nochange ]]; then
    reset; missing_dirs; $setup $SHA_B; NOTE="$id altered"; expect $id fail "Changed: "
    # Looking again doesn't make it trusted.
    expect $id fail "Changed: "
  fi
  empty_list $id
  reset; missing_dirs; $setup $SHA_A; NOTE="$id added"; expect $id fail "New: "
}
s_startup() {
  local p=/Library/LaunchDaemons
  fake "/bin/ls -d $p" 0 x; fake "/usr/bin/find -? $p *" 0 "$p$NL$p/com.evil.plist"
  fake "/usr/bin/shasum *evil.plist" 0 "$SHA_A  x"
  # The startup file is unchanged. Only the program behind it was swapped.
  fake "/usr/bin/plutil -extract Program *" 0 /opt/tool; fake "/bin/ls -dL /opt/tool" 0 x
  fake "/usr/bin/codesign *" 1; fake "/usr/bin/shasum *tool" 0 "$1  /opt/tool"
}
changes watch_startup s_startup com.evil.plist
reset; missing_dirs; /bin/rm -f "$STORE/approved/watch_startup"; NOTE="nothing there, and nothing approved"; expect watch_startup pass "There are none"
s_background() { fake "/usr/bin/sfltool dumpbtm" 0 " #1:$NL    UUID: X$NL    Name: Helper$NL    Team Identifier: ${1[1,10]}$NL    Identifier: 4.com.x" }
changes watch_background s_background Helper
s_helpers() { local p=/Library/PrivilegedHelperTools; fake "/bin/ls -d $p" 0 x; fake "/usr/bin/find -? $p *" 0 "$p$NL$p/com.h"; fake "/usr/bin/codesign *" 1; fake "/usr/bin/shasum *" 0 "$1  x" }
changes watch_helpers s_helpers com.h
shut() { s_helpers x; fake "/usr/bin/shasum *" 1 "" "shasum: com.h: Permission denied" }
reset; shut; ADMIN=0; NOTE="a helper only root can read"; expect watch_helpers unknown "Needs admin rights to read com.h"
reset; shut; NOTE="a helper even root can't read"; expect watch_helpers unknown "Couldn't fingerprint com.h"
s_jobs() { local p=/private/var/at/tabs; fake "/bin/ls -d $p" 0 x; fake "/usr/bin/find -? $p *" 0 "$p$NL$p/alex"; fake '/usr/bin/head *tabs*' 0 x; fake "/usr/bin/shasum *" 0 "$1  x" }
changes watch_jobs s_jobs tabs/alex
s_shell() { fake "/usr/bin/head *.zshrc" 0 x; fake "/usr/bin/shasum *" 0 "$1  x"; fake "/bin/cat *" 0 "echo hi" }
changes watch_shell s_shell .zshrc
s_system() { fake "/usr/bin/head */etc/hosts" 0 x; fake "/usr/bin/shasum *" 0 "$1  x" }
changes watch_system_files s_system /etc/hosts
s_ssh() { fake "/usr/bin/head *authorized_keys" 0 x; fake "/usr/bin/shasum *" 0 "$1  x" }
changes watch_ssh s_ssh authorized_keys
s_profiles() { fake "/usr/bin/profiles *" 0 "_computerlevel[1] attribute: profileIdentifier: com.mdm${NL}_computerlevel[1] attribute: profileUUID: $1" }
changes watch_profiles s_profiles com.mdm
s_certs() { fake "/usr/bin/security find-certificate *" 0 "SHA-256 hash: ${(U)SHA_A}$NL    \"labl\"<blob>=\"Proxy CA\""; fake "/usr/bin/security dump-trust-settings*" 1 "" "No Trust Settings were found." }
P1=${(l:40::A:)} P2=${(l:40::B:)}
s_trust() {  # -d|'' SHA-1 [WHAT-FOR]: one certificate trusted by hand
  s_certs; local d=$1
  fake "/usr/bin/security dump-trust-settings${d:+ $d}" 0 "Number of trusted certs = 1${NL}Cert 0: Snoop CA"
  fake "/usr/bin/mktemp *" 0 /private/tmp/trust.x; fake "/bin/rm *" 0; fake "/usr/bin/security trust-settings-export *" 0 "...Trust Settings exported successfully."
  fake "/usr/bin/plutil -convert xml1 *" 0 "<dict>${NL}<key>trustList</key>${NL}<dict>${NL}<key>$2</key>${NL}<dict>${NL}<key>modDate</key>${NL}<date>$RANDOM</date>${NL}<string>${3:-all}</string>${NL}</dict>${NL}</dict>${NL}<key>trustVersion</key>${NL}<integer>1</integer>"
  fake "/usr/bin/security find-certificate -a -Z" 0 "SHA-1 hash: $P1$NL    \"labl\"<blob>=\"Snoop CA\"${NL}SHA-1 hash: $P2$NL    \"labl\"<blob>=\"Snoop CA\""
}
changes watch_certificates s_certs "Proxy CA" nochange
s_dns() { SCUTIL="DNS configuration${NL}resolver #1${NL}  nameserver[0] : 192.168.3.1${NL}  if_index : 12 (en0)${NL}resolver #2${NL}  nameserver[0] : ${1[1,1]}.1.1.1${NL}  if_index : 22 (utun7)"
  fake "/usr/sbin/networksetup -listallnetworkservices" 0 "An asterisk (*) denotes that a network service is disabled.${NL}Wi-Fi${NL}*iPhone USB"
  fake "/usr/sbin/networksetup -getdnsservers *" 0 "There aren't any DNS Servers set on Wi-Fi."
  fake "/usr/sbin/scutil --dns" 0 "$SCUTIL"
  fake "/usr/sbin/ipconfig getsummary en0" 0 "<dictionary> {${NL}yiaddr = 192.168.3.9${NL}domain_name_server (ip_mult): {192.168.3.1, 192.168.3.2}${NL}}"; }
reset; s_dns a; run_check watch_dns; approve_seen watch_dns
[[ $(<"$WORK/seen.watch_dns") == "a.1.1.1${TAB}set by a program" ]] && ok || bad "name servers: $(<"$WORK/seen.watch_dns")"
NOTE="a VPN's own server, approved"; expect watch_dns pass "Nothing new"
hand() { fake "/usr/sbin/networksetup -getdnsservers $1" 0 "$2"; }
reset; s_dns a; hand Wi-Fi "6.6.6.6${NL}8.8.8.8"; NOTE="set by hand"; expect watch_dns fail "New: Wi-Fi: 6.6.6.6, Wi-Fi: 8.8.8.8"
reset; s_dns a; hand "iPhone USB" 6.6.6.6; NOTE="on a network that's off"; expect watch_dns fail "New: iPhone USB: 6.6.6.6"
reset; s_dns b; NOTE="a program changed it"; expect watch_dns fail "New: b.1.1.1"
reset; s_dns a; fake "/usr/sbin/scutil --dns" 0 "${SCUTIL/192.168.3.1/192.168.3.9}"; NOTE="an address from the network that isn't a name server"; expect watch_dns fail "New: 192.168.3.9"
reset; s_dns a; fake "/usr/sbin/scutil --dns" 0 "${SCUTIL/192.168.3.1/fd00::53}"; NOTE="IPv6 from nowhere"; expect watch_dns fail "New: fd00::53"
reset; s_dns a; fake "/usr/sbin/scutil --dns" 0 "${SCUTIL/192.168.3.1/fe80::1%en0}"; fake "/usr/sbin/ipconfig getsummary en0" 0 "<dictionary> {${NL}  RDNSS : fe80::1${NL}}"; NOTE="IPv6 from the network"; expect watch_dns pass "Nothing new"
reset; s_dns a; fake "/usr/sbin/ipconfig getsummary en0" 1; NOTE="no answer from the network"; expect watch_dns unknown "handed out"
reset; s_dns a; hand Wi-Fi "Error: no"; NOTE="an odd answer"; expect watch_dns unknown "Wi-Fi"
s_sysext() { fake "/usr/bin/systemextensionsctl list" 0 "1 extension(s)$NL*	*	${(U)1[1,10]}	com.net.filter (1/1)	Filter	[activated enabled]" }
changes watch_system_extensions s_sysext com.net.filter
XID=${(l:32::a:)}
s_browser() { local p="$H/Library/Application Support/Google/Chrome"; fake "/bin/ls -d $p" 0 x; fake "/usr/bin/find -? $p *" 0 "$p$NL$p/Default/Extensions$NL$p/Default/Extensions/$XID" }
changes watch_browser_extensions s_browser $XID nochange
s_editor() { local p=$H/.vscode/extensions; fake "/bin/ls -d $p" 0 x; fake "/usr/bin/find -? $p *" 0 "$p$NL$p/evil.theme-1.2.3" }
changes watch_editor_extensions s_editor evil.theme nochange
reset; missing_dirs; expect watch_editor_extensions not_here
s_hidden() { fake "/usr/bin/find -? $H *" 0 "$H$NL$H/.agent"; fake "/usr/bin/codesign *" 1; fake "/usr/bin/shasum *" 0 "$1  x" }
changes watch_hidden_programs s_hidden .agent

# Her own settings: every kind is on the list, and losing one is as bad as gaining one
s_settings() { CFG=(timeout 20 brand "Any $RANDOM" ports.allowed "x@${1[1,10]}:7070"); SKIP=(watch_ssh "Not used"); ACCEPT=(open_ports "Alex${TAB}2026-12-01${TAB}2027-06-01${TAB}Needed") }
changes watch_settings s_settings ports.allowed
reset; s_settings $SHA_A; run_check watch_settings; approve_seen watch_settings
[[ $(<"$WORK/seen.watch_settings") == *"accept.open_ports${TAB}Alex | 2026-12-01 | 2027-06-01 | Needed"*"skip.watch_ssh${TAB}Not used"* ]] && ok || bad "a skip or an accepted risk isn't on the settings list"
reset; s_settings $SHA_A; CFG[brand]=Other; NOTE="another title on the report"; expect watch_settings pass "Nothing new"
reset; s_settings $SHA_A; SKIP=(); NOTE="a setting taken away"; expect watch_settings fail "Missing: skip.watch_ssh"
reset; NOTE="her file is gone, so she uses the built-in settings"; expect watch_settings fail "Missing: "
reset; s_settings $SHA_A; SKIP[web_proxy]="x"; NOTE="a check switched off"; expect watch_settings fail "New: skip.web_proxy"

# An upgrade that records more isn't a change to the Mac. It asks, and never passes by itself.
reset; missing_dirs; s_background $SHA_A; print -r -- "Helper (4.com.x)${TAB}aaaaaaaaaa" >"$STORE/approved/watch_background"
NOTE="approved by an older version"; expect watch_background waiting "records more about these"
print -r -- "#shape 3${NL}x${TAB}y" >"$STORE/approved/watch_helpers"; reset; missing_dirs; NOTE="approved by a newer version"; expect watch_helpers waiting "records more"

# ---------- Background items: the name and the maker are claims, the program is what counts ----------
s_item_() {  # TEAM EXTRA
  reset; missing_dirs; fake "/bin/ls -dL /opt/*" 0 x
  fake "/usr/bin/sfltool dumpbtm" 0 " Records for UID 501 : X$NL #1:$NL    UUID: X$NL    Name: Helper$NL    Team Identifier: $1$NL    Identifier: 4.com.x${2:+$NL$2}"
}
s_prog() { fake "/usr/bin/codesign *" 1; fake "/usr/bin/shasum *" 0 "$1  x" }
RUNS_="    URL: file:///Library/LaunchDaemons/x.plist$NL    Executable Path: /opt/tool"
s_item_ ABCDE12345 "$RUNS_"; s_prog $SHA_A; run_check watch_background; approve_seen watch_background
[[ $(<"$WORK/seen.watch_background") == "#shape 2${NL}Helper (4.com.x)${TAB}ABCDE12345 | at file:///Library/LaunchDaemons/x.plist | /opt/tool $SHA_A" ]] && ok || bad "a background item's program isn't recorded: $(<"$WORK/seen.watch_background")"
s_item_ ABCDE12345 "$RUNS_"; s_prog $SHA_A; expect watch_background pass "Nothing new"
s_item_ ABCDE12345 "$RUNS_"; s_prog $SHA_B; NOTE="the same name and maker, another program"; expect watch_background fail "Changed: Helper"
s_item_ ABCDE12345 "${RUNS_/tool/other}"; s_prog $SHA_A; NOTE="the same name and maker, another path"; expect watch_background fail "Changed: Helper"
s_item_ ABCDE12345 "    URL: (null)$NL    Executable Path: (null)"; run_check watch_background
[[ $(<"$WORK/seen.watch_background") == *"(4.com.x)${TAB}ABCDE12345" ]] && ok || bad "(null) was taken for a path"
s_item_ ABCDE12345 "    Executable Path: Contents/MacOS/x"; run_check watch_background
[[ $(<"$WORK/seen.watch_background") == *"| runs Contents/MacOS/x" ]] && ok || bad "a program inside another app was left out"

# ---------- Ways to slip past ----------
# Each of these worked against the first draft.
TRAP=$T/ran
trap_answer='path[$(touch '$TRAP')1]'
reset; CFG[macos.stay_on]=26; NOTE="a command hidden in an update's version"
fake "/usr/bin/defaults read *LastFullSuccessfulDate" 0 "2026-12-26 08:00:00 +0000"
fake "$E raw*" 0 1; fake "$E.0.Display Name*" 0 macOS; fake "$E.0.Display Version*" 0 "$trap_answer+27"
expect pending_updates fail macOS
reset; NOTE="a command hidden in a port"; fake "/usr/sbin/lsof *" 0 "p1${NL}cx${NL}PUDP${NL}n*:$trap_answer"; expect open_ports fail x
reset; NOTE="a command hidden in a file's permissions"; fake "/usr/bin/stat *" 0 "0|755|/"; fake "/usr/bin/find *" 0 "$KIDS${NL}0|$trap_answer|/f"; expect lucy_protected unknown "Couldn't read who"
[[ ! -e $TRAP ]] && ok || bad "a tool's answer ran as a command"

# A program that borrows an approved name by adding an invisible character
s_twins() {
  local p=/Library/PrivilegedHelperTools; fake "/bin/ls -d $p" 0 x; fake "/usr/bin/codesign *" 1
  fake "/usr/bin/find -? $p *" 0 "$p$NL$p/com.h$1"; fake "/usr/bin/shasum *" 0 "$SHA_B  x"; fake "/usr/bin/shasum *com.h" 0 "$SHA_A  x"
}
reset; s_twins; run_check watch_helpers; approve_seen watch_helpers
for c in $'\x01' $'\e[2K' $'\xe2\x80\xae' $'\xe2\x80\x8b'; do
  reset; s_twins "$NL/Library/PrivilegedHelperTools/com.h$c"; NOTE="a hidden character"; expect watch_helpers fail "New: com.h?"
done
SEEN=(); same() { SEEN=(); saw tool one; saw tool two; compare watch_helpers tools }
print -r -- "tool${TAB}one" >"$STORE/approved/watch_helpers"
check t_same Test minor everyone Test "Two things with one name" "Fix it"; t_same() { same }
reset; NOTE="two things with one name"; expect t_same fail "Changed: tool"
# A listed file that can't be opened still counts, and so does a folder she can only half read
P=/etc/sudoers.d
reset; missing_dirs; fake "/bin/ls -d $P" 0 x; fake "/usr/bin/find -? $P *" 0 "$P$NL$P/link"; run_check watch_system_files
[[ $(<"$WORK/seen.watch_system_files") == *"$P/link"* ]] && ok || bad "a link in sudoers.d was passed over"
reset; missing_dirs; fake "/bin/ls -d $P" 0 x; fake "/usr/bin/find -? $P *" 1 "$P$NL$P/a" "Permission denied"; NOTE="half a folder"; expect watch_system_files unknown "part of"
# Certificates without a name, and ones only this person trusts
reset; s_certs; fake "/usr/bin/security find-certificate *" 0 "SHA-256 hash: ${(U)SHA_B}$NL    \"labl\"<blob>=<NULL>${NL}SHA-256 hash: ${(U)SHA_A}$NL    \"labl\"<blob>=\"Proxy CA\""
NOTE="a certificate without a name"; expect watch_certificates fail "No name BBBB"
for whose d in everyone -d "this person" ""; do
  empty_list watch_certificates; reset; s_trust "$d" $P1; NOTE="trusted by hand"; expect watch_certificates fail "Trusted by hand for $whose: "
  [[ $whose == everyone || $VALUE == *"Snoop CA AAAAAAAAAAAA"* ]] && ok || bad "no name: $VALUE"
  approve_seen watch_certificates; reset; s_trust "$d" $P1; NOTE="approved, touched since"; expect watch_certificates pass "Nothing new"
  reset; s_trust "$d" $P2; NOTE="another certificate with the same name"; expect watch_certificates fail "New: Trusted by hand for $whose: "
  reset; s_trust "$d" $P1 "for websites"; NOTE="trusted for something else"; expect watch_certificates fail "Changed: Trusted by hand"
  reset; s_trust "$d" $P1; fake "/usr/bin/security dump-trust-settings${d:+ $d}" 0 "Number of trusted certs = 2"; NOTE="two lists that differ"; expect watch_certificates unknown "two different lists"
  reset; s_trust "$d" $P1; fake "/usr/bin/security trust-settings-export *" 1; NOTE="no export"; expect watch_certificates unknown
done

# ---------- Something that protects you disappears, or is switched off ----------
X="1 extension(s)$NL*	*	ABCDE12345	com.guard.filter (1/1)	Guard	[activated enabled]"
s_ext() { reset; missing_dirs; fake "/usr/bin/systemextensionsctl list" 0 "$1" }
s_ext "$X"; run_check watch_system_extensions; approve_seen watch_system_extensions
s_ext "${X/enabled\]/disabled]}"; NOTE="a filter switched off"; expect watch_system_extensions fail "com.guard.filter (was ABCDE12345 on, now ABCDE12345 activated disabled)"
s_ext "0 extension(s)"; NOTE="a filter removed"; expect watch_system_extensions fail "Missing: com.guard.filter"
s_ext "${X/activated enabled/terminated waiting to uninstall on reboot}"; NOTE="a filter being removed"; expect watch_system_extensions fail "Missing: com.guard.filter"
s_ext "$X$NL		ABCDE12345	com.guard.filter (0/0)	Guard	[terminated waiting to uninstall on reboot]"; NOTE="the old copy after an update"; expect watch_system_extensions pass "Nothing new"
s_ext "${X%\[*}"; NOTE="no state"; expect watch_system_extensions unknown "is on"
# A startup item that goes away is good news, unless it belongs to your security software
P=/Library/LaunchDaemons
s_item() {  # TEAM
  fake "/bin/ls -d $P" 0 x; fake "/usr/bin/find -? $P *" 0 "$P$NL$P/a.plist"; fake "/usr/bin/shasum *a.plist" 0 "$SHA_A  x"
  fake "/usr/bin/plutil -extract Program *" 0 /opt/tool; fake "/bin/ls -dL *" 0 x; fake "/usr/bin/codesign *" 0 "" "Identifier=com.a${NL}TeamIdentifier=$1"
}
for team state in ABCDE12345 fail EEEEE66666 pass; do
  reset; missing_dirs; s_item $team; run_check watch_startup; approve_seen watch_startup
  reset; missing_dirs; CFG[software.Guard]="/Applications/Guard.app | ABCDE12345 | Guard"; fake "/bin/ls -d $P" 0 x; fake "/usr/bin/find -? $P *" 0 "$P"
  NOTE="a startup item by $team removed"; expect watch_startup $state "$P/a.plist"
done
reset; missing_dirs; s_system $SHA_A; run_check watch_system_files; approve_seen watch_system_files
print -r -- "/Library/LaunchDaemons/looks.lucy.audit.plist$TAB$SHA_A" >"$STORE/approved/watch_startup"
reset; missing_dirs; NOTE="Lucy's own schedule removed"; expect watch_startup fail "Missing: /Library/LaunchDaemons/looks.lucy.audit.plist"
reset; missing_dirs; NOTE="a sign-in file removed"; expect watch_system_files fail "Missing: /etc/hosts"

# ---------- Everything a startup item uses, not just the first few parts ----------
s_args() {  # ARG…: a startup item with these arguments, where every file is SHA_A
  local n=0 a
  reset; missing_dirs; fake "/bin/ls -d $P" 0 x; fake "/usr/bin/find -? $P *" 0 "$P$NL$P/a.plist"
  fake "/usr/bin/plutil -extract Program *" 1 "" "No value"; fake "/usr/bin/plutil -extract ProgramArguments raw *" 0 $#
  for a in "$@"; do fake "/usr/bin/plutil -extract ProgramArguments.$((n++)) *" 0 "$a"; done
  fake "/usr/bin/codesign *" 1; fake "/usr/bin/shasum *" 0 "$SHA_A  x"; fake "/bin/ls -dL *" 1 "" "ls$GONE"
  for a in /usr/bin/env /bin/bash /bin/sh /usr/bin/tool /opt/run.sh "/opt/my tool" $H/run.sh /var/x.log; do fake "/bin/ls -dL $a" 0 x; done
}
swap_seen() {  # FILE STATE NOTE ARG…
  local file=$1 state=$2; NOTE=$3; shift 3
  s_args "$@"; run_check watch_startup; approve_seen watch_startup
  s_args "$@"; expect watch_startup pass "Nothing new"
  fake "/usr/bin/shasum *$file" 0 "$SHA_B  x"; expect watch_startup $state ""
}
swap_seen /opt/run.sh fail "the fourth argument" /usr/bin/env -i /bin/bash /opt/run.sh
swap_seen /opt/run.sh fail "inside sh -c" /bin/sh -c "sleep 5; /opt/run.sh >/dev/null"
swap_seen /opt/run.sh fail "inside --name=" /usr/bin/tool --run=/opt/run.sh
swap_seen "/opt/my tool" fail "a path with a space" "/opt/my tool"
swap_seen $H/run.sh fail "a path in the home folder" /bin/sh -c '$HOME/run.sh'
swap_seen /var/x.log pass "a log that always changes" /usr/bin/tool --log /var/x.log
swap_seen /var/x.log fail "a script called a log" /bin/bash /var/x.log
s_args $(for i in {1..60}; do print /opt/a-rather-long-name-$i; done) /opt/run.sh; run_check watch_startup; approve_seen watch_startup
fake "/usr/bin/shasum *run.sh" 0 "$SHA_B  x"; NOTE="past the end of a very long list"; expect watch_startup fail "Changed"
s_args {1..201}; NOTE="too many arguments"; expect watch_startup unknown "more than 200"

# ---------- Files that other shell files load ----------
RC=$H/.zshrc
s_rc() {  # TEXT [FILE TEXT]…: .zshrc says TEXT
  reset; missing_dirs; fake "/usr/bin/shasum *" 0 "$SHA_A  x"
  set -- $RC "$@"; while (( $# )); do fake "/usr/bin/head -c 1 $1" 0 x; fake "/bin/cat $1" 0 "$2"; shift 2; done
}
loads() {  # TEXT FILE: does that line lead Lucy to that file?
  NOTE="$1"
  s_rc "$1" "$2" "echo hi"; run_check watch_shell; approve_seen watch_shell
  expect watch_shell pass "2 files"
  fake "/usr/bin/shasum *$2" 0 "$SHA_B  x"; expect watch_shell fail "Changed: ${2/#$H/~}"
}
loads 'source ~/.aliases' $H/.aliases
loads '. "$HOME/.aliases"' $H/.aliases
loads '[[ -f ~/.a ]] && source ~/.a' $H/.a
loads "export NVM=\"\$HOME/.nvm\"${NL}[ -s \"\$NVM/nvm.sh\" ] && \\. \"\$NVM/nvm.sh\"" $H/.nvm/nvm.sh
loads 'if true; then source ${XDG:-$HOME/.config}/z.zsh; fi' $H/.config/z.zsh
loads "ZSH='$H/z'${NL}source \$ZSH/a.sh # not \$ZSH/b.sh" $H/z/a.sh
loads "source \\${NL}~/.split" $H/.split
follows() { s_rc "$1"; run_check watch_shell; REPLY=$(<"$WORK/seen.watch_shell") }
for text in 'source <(tool completion)' 'source "$(tool path)"' 'source $UNKNOWN/x' 'source x.zsh' 'for f in ~/z/*; do source $f; done' 'A=$A/x; . $A' '. /dev/stdin'; do
  follows "$text"; [[ $REPLY == *"can't follow"* ]] && ok || bad "didn't admit it can't follow: $text"
done
for text in 'echo source ~/.x' '# source ~/.x' 'resource ~/.x' 'print "source ~/.x"'; do
  follows "$text"; [[ $REPLY == *.x* ]] && bad "followed what isn't loaded: $text" || ok
done
follows 'source ~/.later'; [[ $REPLY == *"~/.later${TAB}missing"* ]] && ok || bad "a missing file that would be loaded isn't listed"
s_rc 'source ~/.zshrc'; NOTE="a file that loads itself"; run_check watch_shell; approve_seen watch_shell; expect watch_shell pass "1 files"
s_rc 'echo hi' $H/.zshenv 'export ZDOTDIR=$HOME/.config/zsh' $H/.config/zsh/.zshrc 'echo hidden'; run_check watch_shell
[[ $(<"$WORK/seen.watch_shell") == *"~/.config/zsh/.zshrc"* ]] && ok || bad "a moved .zshrc wasn't followed"
follows 'x=$(touch '$T'/ran); source `touch '$T'/ran`; source "${x[$(touch '$T'/ran)]}"'; [[ ! -e $T/ran ]] && ok || bad "a shell file ran while it was being read"

# ---------- Folders macOS keeps closed ----------
AS="$H/Library/Application Support"
s_closed() { reset; s_hidden $SHA_A; fake "/bin/ls -d *" 0 x; fake "/usr/bin/find -L $AS *" 1 "$AS$2" "find: $AS/com.apple.TCC: Operation not permitted${1:+$NL$1}" }
s_closed; NOTE="a folder closed by macOS"; expect closed_folders unknown "1 private folders closed to Lucy: com.apple.TCC"
run_check watch_hidden_programs; approve_seen watch_hidden_programs; expect watch_hidden_programs pass "Nothing new"
s_closed "" "$NL$AS/x/.evil"; NOTE="a program beside a closed folder"; expect watch_hidden_programs fail ".evil"
s_closed "find: $AS/x: Permission denied"; NOTE="another kind of gap"; expect watch_hidden_programs unknown "part of"
s_closed "find: something else"; expect watch_hidden_programs unknown "part of"
reset; fake "/bin/ls -d *" 0 x; fake "/usr/bin/find -L $AS *" 0 "$AS"; NOTE="nothing closed"; expect closed_folders pass ""
COVER[closed_folders:fail]=1  # it can only pass or be unknown

# The search itself, with a real folder: leaving a link behind doesn't hide what's in it
mkdir -p "$T/real"; print x >"$T/real/evil.plist"; ln -s "$T/real" "$T/agents"
have_tool() { [[ -x $1 ]] }; exec_tool() { "$@" }
check t_link Test minor everyone Test "A folder that is a link" "Fix it"
t_link() { find_ok "$T/agents" -name '*.plist'; [[ $OUT == *evil.plist* ]] && failed "seen"; passed "hidden" }
reset; ADMIN=0; expect t_link fail seen

for id in $CHECK_IDS; do
  [[ $CHECK_REF[$id] == (CIS*|Test) ]] && continue
  for s in pass fail; do (( ${+COVER[$id:$s]} )) && ok || bad "$id has no $s test"; done
done
finish
