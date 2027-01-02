#!/bin/zsh -f
# Breaks a real Mac on purpose and checks that Lucy notices each time.
# Only for a throwaway machine. It changes settings and doesn't put them all back.
emulate -R zsh
setopt no_nomatch extended_glob
[[ ${1:-} == --yes-break-this-mac && $EUID == 0 ]] || { print -u2 "This changes system settings. Only run it on a throwaway Mac."; exit 64 }
if [[ ${GITHUB_ACTIONS:-} != true ]]; then
  [[ $(/usr/sbin/sysctl -n kern.hv_vmm_present) == 1 ]] || { print -u2 "This isn't a virtual machine, so I won't touch it."; exit 64 }
fi
SRC=${0:A:h:h} LT=/usr/local/lucy-test L=/usr/local/lucy-test S="/Library/Application Support/Lucy-test"
ME=$(/usr/bin/stat -f %Su /dev/console) HOME_=$(/usr/bin/dscl . -read /Users/$(/usr/bin/stat -f %Su /dev/console) NFSHomeDirectory)
HOME_=${HOME_#NFSHomeDirectory: }
typeset -gi OKS=0 BADS=0
# answer_yes [CHECK]: types "yes" at each question, like a person would
answer_yes() {
  /usr/bin/expect -c 'set timeout 60
    spawn '$L'/bin/lucy-audit approve --store "'$S'" '${1:-}'
    expect {
      "Type yes to approve:" { send "yes\r"; exp_continue }
      timeout { exit 1 }
      eof
    }' >>/tmp/approve.log 2>&1
}
typeset -F SECONDS=0
part() { print -r -- ""; print -r -- "== $1 (after ${SECONDS%.*} seconds)" }
# Something that hangs should say where, not run until the machine is taken away.
( /bin/sleep 1200; print "NOT OK  still not finished after 20 minutes"; /bin/ps -axo pid,ppid,etime,command | /usr/bin/grep -v grep | /usr/bin/grep -i lucy; kill -KILL $$ ) & WATCHDOG=$!
ok() { (( OKS++ )); print -r -- "ok      $1" }
bad() { (( BADS++ )); print -r -- "NOT OK  $1" }

# Install the way a real one would be: owned by root, closed to everyone else.
/bin/mkdir -p $L && /bin/cp -R $SRC/{bin,lib,checks,settings} $L/ && /usr/sbin/chown -R root:wheel $L && /bin/chmod -R go-w $L
# Checking every app's signature takes 20 to 30 seconds, and longer when three of her run at once.
print 'timeout = 240' >$L/settings/default.conf

# These machines carry several copies of Xcode, which take minutes each to verify.
/bin/mkdir -p /private/var/parked && /bin/mv /Applications/Xcode*.app /private/var/parked/ 2>/dev/null

typeset -A NOW WHY
SU=/Library/Preferences/com.apple.SoftwareUpdate CHECKED= LONG_AGO="2026-01-02 08:00:00 +0000"
look() {  # runs Lucy and reads the results. CHECKED is when macOS had last looked for updates
  local out
  CHECKED=$(/usr/bin/defaults read $SU LastFullSuccessfulDate)
  out=$($L/bin/lucy-audit --store "$S" "$@" 2>/tmp/lucy.err) || { print -r -- "$out"; /bin/cat /tmp/lucy.err; bad "Lucy stopped"; finish }
  read_run ${${out##*$'\n'}:h}
}
read_run() {  # FOLDER
  local line; LAST=$1 NOW=() WHY=()
  /usr/bin/plutil -convert xml1 -o /dev/null $LAST/results.json || bad "results.json isn't valid"
  while IFS= read -r line; do
    [[ $line =~ '^ *[{]"id": "([^"]+)", "result": "([^"]+)", "detail": "(.*)", "title"' ]] && NOW[$match[1]]=$match[2] WHY[$match[1]]=$match[3]
    [[ $line =~ '"id": "([^"]+)".*"seconds": ([0-9.]+)' ]] && (( match[2] > 3 )) && print -r -- "        slow: $match[1] took $match[2] seconds"
  done <$LAST/results.json
}
alone() {  # ID: runs one check by itself, for something macOS puts right within seconds
  local line=$(/bin/zsh -fc 'setopt no_nomatch extended_glob typeset_silent no_monitor; zmodload zsh/datetime zsh/zselect zsh/stat; id=$2 who=$3 home=$4
    for f in $1/lib/{core,settings,audit}.zsh $1/checks/{cis,more,watch}.zsh; do source $f; done
    LUCY_USER=$who LUCY_UID=$(/usr/bin/id -u $who) LUCY_HOME=$home WORK=$(/usr/bin/mktemp -d); run_check $id; print -r -- "$STATE $VALUE"; /bin/rm -rf -- "$WORK"' x $L $1 $ME $HOME_)
  NOW[$1]=${line%% *} WHY[$1]=${line#* }
}
newest() { local d=("$1"/runs/*(/NOn)); print -r -- "$d[1]" }
finish() { /usr/bin/pkill -P $WATCHDOG; kill $WATCHDOG; print -r -- "$OKS passed, $BADS failed"; (( BADS == 0 )); exit }
is() { [[ $NOW[$1] == $2 && $WHY[$1] == *"${3:-}"* ]] && ok "$1 is $2: $WHY[$1]" || bad "$1 should be $2 ${3:-}, got $NOW[$1]: $WHY[$1]" }

part "First look, nothing changed by the test"
began=$SECONDS; look; took=${$(( SECONDS - began ))%.*}; (( took < 240 )) && ok "it took $took seconds" || bad "it took $took seconds"
for id in ${(ok)NOW}; do print -r -- "   $NOW[$id]  $id: $WHY[$id]"; done
(( ${#NOW} > 97 )) && ok "${#NOW} checks answered" || bad "only ${#NOW} checks answered"
/usr/bin/grep -q '"locked": true, "lock": {"no_changes": true, "no_connections": true, "no_lookups": true}' $LAST/results.json && ok "macOS held every part of the lock" || bad "part of the lock wasn't on: $(/usr/bin/grep '"lock"' $LAST/results.json)"
# The same lookup, outside the lock and inside it. dscacheutil never says it failed, so its words count.
asks() { "$@" /usr/bin/dscacheutil -q host -a name github.com }
[[ $(asks) == *address* ]] && ok "this machine can look up a name" || bad "this machine can't look up names, so the next test proves nothing"
[[ $(asks /usr/bin/sandbox-exec -D STORE=/private/tmp/a -D SPARE=/private/tmp/b -f $L/lib/lock.sb) == *address* ]] && bad "a lookup got out of the lock" || ok "a lookup can't get out of the lock"
is watch_startup waiting; is watch_shell waiting; is watch_system_files waiting
part "What this machine arrives without"
is os_config_data_install_enforce fail; is os_sip_enable fail; is system_settings_filevault_enforce fail; is os_internal_apfs_volumes_encrypted fail; is os_anti_virus_installed fail
is system_settings_screensaver_ask_for_password_delay_enforce fail 300; is recent_backup fail; is pending_updates fail

# The same Mac, three other ways: without the lock, with admin rights for every tool, and without any.
part "The lock and the admin rights don't change any answer"
typeset -A FIRST FIRST_WHY
/bin/cp -R $L $L-admin; print 'as_who() { return 1 }' >>$L-admin/lib/core.zsh
same() {  # HOW STORE [STATE-THAT-IS-FINE-TOO…]
  local how=$1 store=$2 id n=0 base=$LAST; shift 2
  read_run "$(newest "$store")"; (( ${#NOW} == ${#FIRST} )) && ok "it ran $how" || bad "$how it gave ${#NOW} answers"
  for id in ${(ok)NOW}; do
    # macOS looks for updates when it likes. If it just did, these two answers are right to differ.
    if [[ $id == (pending_updates|system_settings_softwareupdate_current) && $CHECKED != "$(/usr/bin/defaults read $SU LastFullSuccessfulDate)" ]]; then
      (( n++ )); print -r -- "        $id isn't compared $how: macOS looked for updates meanwhile"
    elif [[ $NOW[$id] == "$FIRST[$id]" ]]; then (( n++ ))
      [[ $WHY[$id] == "$FIRST_WHY[$id]" ]] || { print -r -- "        $id says it differently $how: $FIRST_WHY[$id] / $WHY[$id]"; [[ -e $base/seen/$id ]] && /usr/bin/diff $base/seen/$id $LAST/seen/$id }
    elif (( ${@[(Ie)$NOW[$id]]} )); then (( n++ )); print -r -- "        $id is $NOW[$id] $how: $WHY[$id]"
    else bad "$id: $FIRST[$id] ($FIRST_WHY[$id]), but $NOW[$id] ($WHY[$id]) $how"; fi
  done
  print -r -- "        $n of ${#NOW} agree $how"
  LAST=$base
}
three_ways() {
  local three; local -A now=("${(@kv)NOW}") why=("${(@kv)WHY}")
  FIRST=("${(@kv)NOW}") FIRST_WHY=("${(@kv)WHY}")
  for part_ in nolock admin; do /bin/rm -rf "$S-$part_"; /bin/cp -Rp "$S" "$S-$part_"; done
  $L/bin/lucy-audit --store "$S-nolock" --inside-lock >/tmp/nolock.txt 2>&1 & three=($!)
  $L-admin/bin/lucy-audit --store "$S-admin" >/tmp/admin.txt 2>&1 & three+=($!)
  /usr/bin/sudo -u $ME $SRC/bin/lucy-audit --store $HOME_/lucy-plain >/tmp/plain.txt 2>&1 & three+=($!)
  wait $three
  same "without the lock" "$S-nolock"
  /usr/bin/grep -q '"locked": false' "$(newest "$S-nolock")/results.json" && ok "a run without the lock says so" || bad "a run without the lock claimed to have it"
  same "with admin rights for everything" "$S-admin"
  same "without admin rights" $HOME_/lucy-plain unknown waiting
  NOW=("${(@kv)now}") WHY=("${(@kv)why}")
}
three_ways
/usr/bin/tail -30 /tmp/plain.txt

SF=/usr/libexec/ApplicationFirewall/socketfilterfw
as_me() { /bin/launchctl asuser $(/usr/bin/id -u $ME) /usr/bin/sudo -u $ME "$@" }

part "Make it good"
{
  $SF --setglobalstate on; $SF --setstealthmode on
  for k in AutomaticDownload AutomaticallyInstallMacOSUpdates CriticalUpdateInstall ConfigDataInstall; do /usr/bin/defaults write $SU $k -bool true; done
  /usr/bin/defaults write $SU LastFullSuccessfulDate -date "$(/bin/date -u '+%Y-%m-%d %H:%M:%S +0000')"
  /bin/launchctl bootout system/com.openssh.sshd; /bin/launchctl disable system/com.openssh.sshd
  print 'Defaults timestamp_timeout=0, log_allowed' >/etc/sudoers.d/lucy-test; /bin/chmod 440 /etc/sudoers.d/lucy-test
  /usr/bin/defaults delete /Library/Preferences/com.apple.loginwindow autoLoginUser
  /usr/bin/defaults write /Library/Preferences/com.apple.loginwindow LoginwindowText "Found me? Call"
  /usr/bin/defaults write /Library/Preferences/com.apple.loginwindow SHOWFULLNAME -bool true
  as_me /usr/bin/defaults write com.apple.Terminal SecureKeyboardEntry -bool true
  as_me /usr/bin/defaults -currentHost write com.apple.screensaver idleTime -int 600
  as_me /usr/bin/defaults -currentHost write com.apple.controlcenter AirplayReceiverEnabled -bool false
  /usr/bin/pmset -a powernap 0 womp 0; /bin/launchctl disable system/com.apple.nfsd; /usr/sbin/systemsetup -setusingnetworktime on; /usr/sbin/systemsetup -setnetworktimeserver time.apple.com
  /bin/chmod 700 $HOME_
  /usr/sbin/sysadminctl -guestAccount off
  # A startup item whose real program is its fourth part, and a shell file that loads another one
  print '#!/bin/sh' >$HOME_/.lucy-run; print 'echo one' >$HOME_/.lucy-loaded; print 'source ~/.lucy-loaded' >>$HOME_/.zshrc
  /bin/mkdir -p $HOME_/Library/LaunchAgents
  /usr/bin/plutil -create xml1 $HOME_/Library/LaunchAgents/com.example.fourth.plist
  /usr/bin/plutil -insert Label -string com.example.fourth $HOME_/Library/LaunchAgents/com.example.fourth.plist
  /usr/bin/plutil -insert ProgramArguments -json '["/usr/bin/env","-i","/bin/bash","'$HOME_'/.lucy-run"]' $HOME_/Library/LaunchAgents/com.example.fourth.plist
  print '* file /var/log/install.log mode=0640 format=bsd rotate=utc compress file_max=5M ttl=365' >/etc/asl/com.apple.install
} >/tmp/good.log 2>&1
look
for id in system_settings_firewall_enable system_settings_firewall_stealth_mode_enable system_settings_software_update_download_enforce \
  system_settings_install_macos_updates_enforce system_settings_critical_update_install_enforce os_config_data_install_enforce system_settings_ssh_disable \
  os_sudo_timeout_configure os_sudo_log_enforce os_sudoers_timestamp_type_configure system_settings_automatic_login_disable \
  system_settings_loginwindow_loginwindowtext_enable system_settings_loginwindow_prompt_username_password_enforce os_terminal_secure_keyboard_enable \
  system_settings_screensaver_timeout_enforce system_settings_airplay_receiver_disable os_power_nap_disable os_nfsd_disable system_settings_time_server_enforce \
  system_settings_time_server_configure system_settings_guest_account_disable os_install_log_retention_configure os_root_disable os_authenticated_root_enable \
  system_settings_screen_sharing_disable system_settings_smbd_disable web_proxy lucy_protected os_home_folders_secure system_settings_softwareupdate_current \
  os_mobile_file_integrity_enable; do is $id pass; done
[[ $NOW[homebrew_updates] == (pass|fail) ]] && ok "Homebrew answers inside the lock: $WHY[homebrew_updates]" || bad "Homebrew: $WHY[homebrew_updates]"
print -r -- "   Still couldn't be checked:"; for id in ${(ok)NOW}; do [[ $NOW[$id] == unknown ]] && print -r -- "   $id: $WHY[$id]"; done

part "Approve what's there, the way a person would"
answer_yes
look
/usr/bin/grep -q "All done. There's nothing left to approve" /tmp/approve.log && ok "it says when it's done" || bad "it doesn't say when it's done"
$L/bin/lucy-audit verify --store "$S" && ok "the record matches" || bad "the record doesn't match"
for id in watch_startup watch_background watch_helpers watch_jobs watch_shell watch_system_files watch_ssh watch_profiles watch_certificates watch_system_extensions watch_browser_extensions watch_hidden_programs watch_settings watch_dns; do is $id pass "Nothing new"; done
/bin/cat </dev/null | $L/bin/lucy-audit approve --store "$S" >/dev/null 2>&1 && bad "a program could approve changes" || ok "a program can't approve changes"

part "Now break it"
REAL_DNS=$(/usr/sbin/scutil --dns | /usr/bin/awk '/nameserver/{print $3; exit}')
{
  $SF --setglobalstate off; $SF --setstealthmode off
  /usr/bin/defaults write $SU AutomaticallyInstallMacOSUpdates -bool false; /usr/bin/defaults write $SU CriticalUpdateInstall -bool false
  /bin/launchctl enable system/com.openssh.sshd; /bin/launchctl bootstrap system /System/Library/LaunchDaemons/ssh.plist
  /bin/launchctl enable system/com.apple.screensharing; /bin/launchctl enable system/org.apache.httpd
  print 'Defaults timestamp_timeout=60, !log_allowed, timestamp_type=global' >/etc/sudoers.d/lucy-test
  /usr/bin/defaults write /Library/Preferences/com.apple.loginwindow autoLoginUser $ME
  as_me /usr/bin/defaults write com.apple.Terminal SecureKeyboardEntry -bool false
  as_me /usr/bin/defaults -currentHost write com.apple.screensaver idleTime -int 0
  as_me /usr/bin/defaults write com.apple.dock wvous-tl-corner -int 6
  /usr/sbin/sysadminctl -guestAccount on
  /usr/sbin/systemsetup -setusingnetworktime off; /usr/sbin/systemsetup -setnetworktimeserver time.example.com
  /usr/bin/pmset -a powernap 1; /bin/chmod 755 $HOME_
  # An administrator the group's own list doesn't show, and a sudo rule that is only a link
  /usr/bin/dscl . -create /Users/sneaky; /usr/bin/dscl . -create /Users/sneaky UniqueID 599; /usr/bin/dscl . -create /Users/sneaky PrimaryGroupID 20
  /usr/bin/dscl . -append /Groups/admin GroupMembers $(/usr/bin/dscl . -read /Users/sneaky GeneratedUID | /usr/bin/awk '{print $2}')
  /usr/bin/dscl . -read /Groups/admin GroupMembership; /usr/bin/dsmemberutil flushcache
  print '# nothing' >/etc/lucy-elsewhere; /bin/ln -s /etc/lucy-elsewhere /etc/sudoers.d/lucy-link
  /usr/sbin/networksetup -setsocksfirewallproxy Ethernet 127.0.0.1 9
  /bin/mkdir -p "/Applications/Fake.app/Contents/MacOS"; print '#!/bin/sh' >"/Applications/Fake.app/Contents/MacOS/Fake"; /bin/chmod -R 777 /Applications/Fake.app
  print x >$HOME_/Downloads/client_secret.json
  # What malware does to stay
  print '#!/bin/sh' >$HOME_/.agent; /bin/chmod 755 $HOME_/.agent
  /bin/mkdir -p $HOME_/Library/LaunchAgents
  /usr/bin/defaults write $HOME_/Library/LaunchAgents/com.google.keystone.agent.plist Label com.google.keystone.agent
  /usr/bin/defaults write $HOME_/Library/LaunchAgents/com.google.keystone.agent.plist Program $HOME_/.agent
  /usr/sbin/chown -R $ME $HOME_/Library/LaunchAgents $HOME_/.agent
  print '10.0.0.1 bank.example' >>/etc/hosts
  print 'echo two' >>$HOME_/.lucy-run; print 'echo two' >>$HOME_/.lucy-loaded
  print 'echo hi' >>$HOME_/.zshrc
  print '* * * * * true' | /usr/bin/crontab -u $ME -
  print 'x' >/Library/PrivilegedHelperTools/com.example.helper || { /bin/mkdir -p /Library/PrivilegedHelperTools; print x >/Library/PrivilegedHelperTools/com.example.helper }
  /bin/mkdir -p $HOME_/.ssh; print 'ssh-ed25519 AAAA someone' >>$HOME_/.ssh/authorized_keys
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout /dev/null -out /tmp/ca.pem -days 9 -subj "/CN=Lucy Test CA"
  /usr/bin/security add-certificates -k /Library/Keychains/System.keychain /tmp/ca.pem
  /usr/bin/security authorizationdb write com.apple.trust-settings.admin allow
  /usr/bin/security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain /tmp/ca.pem
  # Another name server. The real one stays first, or GitHub loses this machine.
  /usr/sbin/networksetup -setdnsservers Ethernet $REAL_DNS 1.1.1.1
  # The deepest protections: the root account, the check on signed programs, and news of updates
  /usr/bin/dscl . -passwd /Users/root "Lucy-$RANDOM-$RANDOM"; /usr/sbin/nvram boot-args="amfi_get_out_of_my_way=1"
  /usr/bin/defaults write $SU LastFullSuccessfulDate -date "$LONG_AGO"
  /System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart -activate -configure -access -on -privs -all -restart -agent
  /usr/bin/python3 -c 'import socket,time;s=socket.socket();s.bind(("0.0.0.0",7070));s.listen();time.sleep(1200)' &
  /bin/sleep 2
} >/tmp/bad.log 2>&1
look
is system_settings_firewall_enable fail
is system_settings_firewall_stealth_mode_enable fail
is system_settings_install_macos_updates_enforce fail
is system_settings_critical_update_install_enforce fail
is system_settings_ssh_disable fail
is system_settings_screen_sharing_disable fail
is os_httpd_disable fail "set to start"
is os_sudo_timeout_configure fail 60
is os_sudo_log_enforce fail
is os_sudoers_timestamp_type_configure fail global
is system_settings_automatic_login_disable fail
is os_terminal_secure_keyboard_enable fail
is system_settings_screensaver_timeout_enforce fail never
is system_settings_hot_corners_secure fail
is system_settings_guest_account_disable fail
is system_settings_time_server_enforce fail
is system_settings_time_server_configure fail time.example.com
is os_power_nap_disable fail
is os_home_folders_secure fail $ME
is web_proxy fail SOCKS
is os_system_wide_applications_configure fail Fake
is app_signatures fail Fake
is loose_secrets fail Downloads
is open_ports fail 7070
is watch_hidden_programs fail .agent
is watch_startup fail com.google.keystone.agent
is watch_system_files fail /etc/hosts
is watch_system_files fail lucy-link
is admin_accounts unknown sneaky
is watch_shell fail .zshrc
is watch_shell fail .lucy-loaded
is watch_startup fail com.example.fourth
is watch_jobs fail $ME
is watch_helpers fail com.example.helper
is watch_ssh fail authorized_keys
is watch_certificates fail "Lucy Test CA"
is watch_certificates fail "Trusted by hand for everyone: Lucy Test CA"
is watch_dns fail "Ethernet: 1.1.1.1"
is watch_background fail com.google.keystone.agent
is os_root_disable fail
is os_mobile_file_integrity_enable fail
# macOS can look for updates at any moment after the old date is written, also before Lucy starts
for again in 1 2 3; do
  [[ "$(/usr/bin/defaults read $SU LastFullSuccessfulDate)" == "$LONG_AGO" ]] && break
  print "        macOS looked for updates meanwhile, so this one is asked again by itself"
  /usr/bin/defaults write $SU LastFullSuccessfulDate -date "$LONG_AGO"; alone system_settings_softwareupdate_current; CHECKED=changed
done
is system_settings_softwareupdate_current fail
is system_settings_remote_management_disable fail
# Somebody without admin rights must never hear "pass" about something that's broken.
three_ways
/usr/sbin/nvram -d boot-args

part "A port is allowed by who made the program, not by its name"
PROG=
[[ $WHY[open_ports] =~ '([^:,]+) [(]TCP 7070[)]' ]] && PROG=${match[1]## #}
print "timeout = 240\nports.allowed = $PROG:7070\nsoftware.Firefox = /Applications/Firefox.app | 43AQ936H96 | firefox" >$L/settings/default.conf
answer_yes
as_me /bin/mkdir -p /tmp/firefox
as_me /Applications/Firefox.app/Contents/MacOS/firefox --headless --no-remote --profile /tmp/firefox about:blank >/dev/null 2>&1 &
# The network settings are back to normal, but a program changes the name server behind them.
/usr/sbin/networksetup -setdnsservers Ethernet empty; /bin/sleep 2
SVC=$(print 'show State:/Network/Global/IPv4' | /usr/sbin/scutil | /usr/bin/awk '/PrimaryService/{print $3}')
print "open\nd.init\nd.add ServerAddresses * $REAL_DNS 9.9.9.9\nset State:/Network/Service/$SVC/DNS\nquit" | /usr/sbin/scutil
look; is watch_dns fail "New: 9.9.9.9"
is security_software pass Firefox
is watch_settings fail "New: ports.allowed, software.Firefox"
/usr/bin/pkill -f 'profile /tmp/firefox'
print "open\nd.init\nd.add ServerAddresses * $REAL_DNS\nset State:/Network/Service/$SVC/DNS\nquit" | /usr/sbin/scutil
is open_ports fail "$PROG (TCP 7070), allowed by name only. Its maker is "
MAKER=${${WHY[open_ports]#*Its maker is }%%[, ]*}
is watch_startup pass

part "The same startup file, but the program behind it is swapped, and a sign-in file disappears"
print "timeout = 240\nports.allowed = $PROG@$MAKER:7070\nsoftware.Firefox = /Applications/Firefox.app | 43AQ936H96 | firefox\nsoftware.Edge = /Applications/Microsoft Edge.app | ABCDE12345 | Microsoft Edge" >$L/settings/default.conf
print 'echo swapped' >>$HOME_/.agent; /bin/rm /etc/sudoers.d/lucy-link
look; is watch_startup fail "Changed: "
is watch_system_files fail "Missing: /etc/sudoers.d/lucy-link"
is security_software fail "Firefox isn't running"
is security_software fail "Edge isn't signed by its real maker"
[[ $WHY[open_ports] == *"Only what you allow"*"$PROG (TCP 7070)"* || $NOW[open_ports] == fail && $WHY[open_ports] != *7070* ]] && ok "the port is allowed once its maker is named: $WHY[open_ports]" || bad "open_ports with a maker: $WHY[open_ports]"

part "By herself"
# Notes what macOS's list of updates says while it's looking for new ones.
( was=; for (( i = 0; i < 90; i++ )); do
    is="$(/usr/bin/plutil -extract LastFullSuccessfulDate raw -o - $SU.plist 2>&1) session ok: $(/usr/bin/plutil -extract LastSessionSuccessful raw -o - $SU.plist 2>&1) listed: $(/usr/bin/plutil -extract RecommendedUpdates raw -o - $SU.plist 2>&1)"
    [[ $is == "$was" ]] || print -r -- "$(/bin/date +%T) $is"; was=$is; /bin/sleep 1
  done ) >/tmp/updates.log 2>&1 &
( /bin/sleep 5; /usr/bin/perl -e 'alarm 70; exec @ARGV' /usr/sbin/softwareupdate -l ) >>/tmp/bad.log 2>&1 &
[[ $(/usr/bin/osascript -e 'on run a' -e 'return (item 1 of a) & "|" & (item 2 of a)' -e 'end run' -- 'say "hi"' '-x') == 'say "hi"|-x' ]] && ok "a notification's words stay words" || bad "osascript reads its words differently"
D="/Library/Application Support/Lucy" T_="$HOME_/Library/Application Support/Lucy-tell"
FIRST=("${(@kv)NOW}") FIRST_WHY=("${(@kv)WHY}")
print 'tiemout = 5' >/tmp/bad.conf; $SRC/bin/lucy-install /tmp/bad.conf 2>/tmp/inst.err; [[ $? == 1 && ! -e /Library/Lucy ]] && /usr/bin/grep -q tiemout /tmp/inst.err && ok "the installer refuses bad settings, and leaves nothing behind" || bad "the installer with bad settings: $(/bin/cat /tmp/inst.err)"
$SRC/bin/lucy-install $L/settings/default.conf && $SRC/bin/lucy-install $L/settings/default.conf && [[ -n $(/bin/ls -d $HOME_/.Trash/Lucy-before-*) && $(/usr/bin/stat -f '%u:%g:%Lp' "$D/settings.conf") == 0:80:640 ]] && ok "she's installed, and an older copy goes to the Trash" || bad "the installer"
L=/Library/Lucy
$L/bin/lucy-audit schedule on && ok "the schedule is on" || bad "the schedule didn't start"
/usr/bin/plutil -lint -s /Library/LaunchDaemons/looks.lucy.audit.plist /Library/LaunchAgents/looks.lucy.tell.plist && ok "both startup files are valid" || bad "a startup file isn't valid"
/bin/launchctl print gui/$(/usr/bin/id -u $ME)/looks.lucy.tell >/dev/null && ok "the part that tells you is loaded" || bad "the part that tells you isn't loaded"
for i in {1..300}; do [[ -n $(newest "$D") ]] && break; /bin/sleep 1; done
/bin/sleep 1
if [[ -n $(newest "$D") ]]; then
  read_run "$(newest "$D")"; ok "she ran by herself after about $i seconds"
  /usr/bin/grep -q '"admin": true,' $LAST/results.json && /usr/bin/grep -q '"locked": true' $LAST/results.json && ok "with admin rights, inside the lock" || bad "not with admin rights or not inside the lock"
  for id in ${(ok)NOW}; do
    # Nothing is approved in this folder yet, so those answers have to differ.
    # GitHub's machine also looks for updates now and then, which puts those two answers right.
    [[ $id == (watch_*|pending_updates|system_settings_softwareupdate_current) || $NOW[$id] == "$FIRST[$id]" ]] || bad "$id: $FIRST[$id] ($FIRST_WHY[$id]) by hand, $NOW[$id] ($WHY[$id]) by herself"
  done
  as_me /usr/bin/env HOME=$HOME_ $L/bin/lucy-tell && [[ "$(<"$T_/told")" == ${LAST:t} ]] && ok "she told the person about it" || bad "she didn't tell the person about it"
  is_quick=$SECONDS; $L/bin/lucy-audit scheduled && (( SECONDS - is_quick < 15 )) && [[ $(newest "$D") == $LAST ]] && ok "she doesn't run again until it's due" || bad "she ran again although it isn't due"
else bad "she didn't run by herself: $(/bin/cat "$D/stopped")"; fi
# What Lucy's app does: look as the person, then approve and change a setting with admin rights and no Terminal.
as_me $L/bin/lucy-audit changes --store "$D" >/tmp/changes.json && /usr/bin/plutil -convert json -o /dev/null /tmp/changes.json && ok "the person can read what's waiting" || bad "what's waiting: $(/usr/bin/head -c 600 /tmp/changes.json)"
PICK=$(/usr/bin/plutil -extract lists.0.id raw -o - /tmp/changes.json):$(/usr/bin/plutil -extract lists.0.fingerprint raw -o - /tmp/changes.json)
PICK+=:$(( $(/usr/bin/plutil -extract lists.0.changes raw -o - /tmp/changes.json) > 0 ))
$L/bin/lucy-audit approve --exactly "$PICK" </dev/null >/tmp/exactly.log 2>&1 && [[ -e $D/approved/${PICK%%:*} ]] && $L/bin/lucy-audit verify >/dev/null && ok "an exact approval is saved" || bad "an exact approval: $PICK $(/bin/cat /tmp/exactly.log)"
$L/bin/lucy-audit approve --exactly "$PICK" </dev/null >/dev/null 2>&1 && bad "the same answer counted twice" || ok "the same answer doesn't count twice"
$L/bin/lucy-audit set every_days 9 && [[ $(/usr/bin/stat -f '%u:%g:%Lp' "$D/settings.conf") == 0:80:640 ]] && as_me /usr/bin/grep -q '^every_days = 9$' "$D/settings.conf" && ok "a changed setting is saved, and the person can read it" || bad "changing a setting"
$L/bin/lucy-audit exempt os_airdrop_disable "- I use it" && as_me /usr/bin/grep -q '^skip.os_airdrop_disable = - I use it$' "$D/settings.conf" && ok "a check is left out" || bad "leaving a check out"
$L/bin/lucy-audit exempt watch_settings x 2>/dev/null && bad "she let herself be switched off" || ok "her own checks can't be left out"
$L/bin/lucy-audit unexempt os_airdrop_disable && ! /usr/bin/grep -q os_airdrop "$D/settings.conf" && $L/bin/lucy-audit verify >/dev/null && ok "and brought back" || bad "bringing a check back"
[[ "$(source $L/lib/tell.zsh; program_of $$)" == */zsh* ]] && ok "she can tell which program has a number" || bad "a program's name: $(source $L/lib/tell.zsh; program_of $$)"
print 'tiemout = 60' >"$D/settings.conf"
$L/bin/lucy-audit scheduled; [[ $? == 78 && "$(/bin/cat "$D/stopped")" == *"doesn't exist: tiemout"* ]] && ok "a setting she doesn't know stops her, and she says why: $(/bin/cat "$D/stopped")" || bad "an unknown setting: $(/bin/cat "$D/stopped")"
as_me /usr/bin/env HOME=$HOME_ $L/bin/lucy-tell; [[ "$(<"$T_/stopped")" == *tiemout* ]] && ok "the person hears about it" || bad "the person doesn't hear about it"
/bin/cp $LT/settings/default.conf "$D/settings.conf"
# Stopped with force halfway through
$L/bin/lucy-audit >/dev/null 2>&1 & /bin/sleep 8; /usr/bin/pkill -KILL -f "$L/bin/lucy-audit"; /bin/sleep 1
$L/bin/lucy-audit verify && [[ -z "$(/bin/ls -A "$D/pending")" && -z "$(/bin/ls -d "$D"/.work.* 2>/dev/null)" ]] && ok "stopped halfway, the record still matches" || bad "stopped halfway, the record doesn't match"
$L/bin/lucy-audit schedule off && [[ ! -e /Library/LaunchDaemons/looks.lucy.audit.plist && ! -e /Library/LaunchAgents/looks.lucy.tell.plist ]] && ! /bin/launchctl print system/looks.lucy.audit >/dev/null 2>&1 && ok "the schedule is off" || bad "the schedule is still there"

L=$LT

part "Lucy herself"
refuses() { $L/bin/lucy-audit --store "$S" >/dev/null 2>/tmp/refused && bad "she ran although $1" || { /usr/bin/grep -q "${2:-isn't safe}" /tmp/refused && ok "she refuses to run when $1" || bad "$1: $(</tmp/refused)" } }
/usr/bin/touch $L/lib/extra; /usr/sbin/chown $ME $L/lib/extra; refuses "another account owns part of her"; /bin/rm -f $L/lib/extra
/bin/chmod +a "$ME allow write" $L/lib/core.zsh; refuses "an access rule lets somebody change her"; /bin/chmod -N $L/lib/core.zsh
/bin/ln -s /etc/hosts $L/lib/link; refuses "there's a link in her folder"; /bin/rm $L/lib/link
$SRC/bin/lucy-audit >/dev/null 2>&1 && bad "she ran with admin rights from a person's own folder" || ok "she won't run with admin rights from a person's own folder"
/bin/mkdir $HOME_/theirs $HOME_/theirs/store; /usr/sbin/chown $ME $HOME_/theirs
$L/bin/lucy-audit --store $HOME_/theirs/store >/dev/null 2>&1 && bad "she kept reports in a folder somebody could swap" || ok "she won't keep reports in a folder somebody could swap"
# Programs run for the person must lose every admin right, groups included.
for part in core; do source $SRC/lib/$part.zsh; done
groups=" $(/bin/zsh -fc "$AS_USER" lucy $ME $(/usr/bin/id -u $ME) $HOME_ /usr/bin/id -G) "
[[ -n ${groups// /} && $groups != *" 0 "* ]] && ok "programs run for the person have no root group:$groups" || bad "root's groups were kept:$groups"
# Anybody who can open her lock file can hold it, and then she'd never run again.
as_me /bin/zsh -fc 'zmodload zsh/system; zsystem flock -t 0 -r "$1"' x "$S/.lock" 2>/dev/null && bad "a program without admin rights can stop her" || ok "a program without admin rights can't hold her lock"
said=$(as_me $SRC/bin/lucy-audit verify --store "$S" 2>&1); [[ $said == *"Put sudo in front"* ]] && ok "without admin rights she says to use sudo" || bad "without admin rights she said: $said"
$L/bin/lucy-audit verify --store "$S" && ok "the record is clean" || bad "the record doesn't match"
print x >>"$(newest "$S")/report.html"
$L/bin/lucy-audit verify --store "$S" && bad "an edited report wasn't noticed" || ok "an edited report is noticed"
/bin/chmod 666 $L/settings/default.conf
$L/bin/lucy-audit --store "$S" >/dev/null 2>&1 && bad "it trusted settings that anyone can change" || ok "it refuses settings that anyone can change"
print "\n== Notes from the setup steps"; /usr/bin/tail -n 25 /tmp/good.log /tmp/bad.log /tmp/approve.log /tmp/updates.log
finish
