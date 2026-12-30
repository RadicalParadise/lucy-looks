#!/bin/zsh -f
# made-up-reports: writes a few invented reports, for the app's tests and screenshots.
#   zsh -f app/tools/made-up-reports.zsh FOLDER
# It uses Lucy's real code to add up the score and write the files, so the app is tested against
# what she really writes. It never looks at the Mac it runs on.
emulate -R zsh
setopt no_nomatch extended_glob typeset_silent
zmodload zsh/datetime || exit 70
LUCY_DIR=${${(%):-%x}:A:h:h:h}
TO=${1:?Which folder?}
[[ ! -e $TO ]] || { print -u2 "$TO is already there"; exit 1 }
for part in core settings audit report; do source "$LUCY_DIR/lib/$part.zsh" || exit 70; done
for part in cis more watch; do source "$LUCY_DIR/checks/$part.zsh" || exit 70; done
is_admin() { true }
MACOS="macOS 26.4 (made up)" CODE_SHA=${(l:64::a:)} SETTINGS_SHA=${(l:64::b:)} SETTINGS=settings.conf
LOCKED=1 LOCK_FILES=1 LOCK_NET=1 LOCK_NAMES=1
mkdir -p "$TO/runs"

now=${LUCY_MADE_UP_NOW:-$EPOCHSECONDS}
report() {  # DAYS-AGO, then ID STATE DETAIL for everything that didn't pass
  local id at=$(( now - $1 * 86400 - 7200 )) name dir; shift
  strftime -s STARTED '%Y-%m-%dT%H:%M:%S%z' $at
  strftime -s FINISHED '%Y-%m-%dT%H:%M:%S%z' $(( at + 70 ))
  strftime -s name '%Y-%m-%d-%H%M%S' $(( at + 70 ))
  for id in $CHECK_IDS; do R_STATE[$id]=pass R_DETAIL[$id]="As it should be" R_TIME[$id]=0.2; done
  for id in ${(M)CHECK_IDS:#(pwpolicy_*|system_settings_time_machine_*|git_*|security_software)}; do R_STATE[$id]=not_here R_DETAIL[$id]="It isn't on this Mac"; done
  while (( $# )); do
    (( ${+CHECK_TITLE[$1]} )) || { print -u2 "There's no check called $1"; exit 1 }
    R_STATE[$1]=$2 R_DETAIL[$1]=$3; shift 3
  done
  add_up
  dir=$TO/runs/$name; mkdir "$dir"
  write_json >"$dir/results.json" && write_text >"$dir/summary.txt" && write_html >"$dir/report.html" || exit 1
}
usual=(
  homebrew_updates fail "3 tools have updates: git, jq and wget"
  system_settings_wake_network_access_disable fail "The network can wake this Mac"
  os_airdrop_disable accepted "AirDrop is on. Accepted by Alex on 2026-11-02 until 2027-05-01: I use it every day"
  os_safari_show_status_bar_enabled unknown "Not allowed to read Safari's settings"
)
report 21 $usual system_settings_firewall_enable fail "The firewall is off" \
  recent_backup fail "The last backup is 41 days old" os_password_hint_remove fail "Alex's account shows a hint" \
  system_settings_guest_account_disable fail "The guest account is on" system_settings_smbd_disable fail "File sharing is on"
report 14 $usual recent_backup fail "The last backup is 48 days old" \
  system_settings_guest_account_disable fail "The guest account is on" system_settings_smbd_disable fail "File sharing is on"
report 7 $usual system_settings_smbd_disable fail "File sharing is on" os_password_hint_remove fail "Alex's account shows a hint"
report 0 $usual open_ports fail "Example Remote accepts connections on port 7070" \
  system_settings_screensaver_timeout_enforce fail "It starts after 30 minutes" \
  watch_browser_extensions waiting "New: Example Tabs in Safari"
print -r -- "every_days = 7" >"$TO/settings.conf"
