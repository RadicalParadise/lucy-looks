# cis.zsh: the 97 CIS Level 1 rules for macOS 26.
#
# The rule names, and many of the commands, are adapted from the NIST macOS Security
# Compliance Project (Tahoe guidance, revision 3.0), CC BY 4.0. See NOTICE.
#
# The project's own checks mostly ask "does a company profile enforce this?".
# These ask "is this Mac protected?" and say so when nothing enforces it.
# Set require_profiles = yes to get the stricter reading.

# ---------- Audit log ----------

audit_dir() {  # sets VALUE, or ends the check
  can_open /etc/security/audit_control || not_here "macOS security logging isn't set up, so it has no logs to protect"
  run_ok /bin/cat /etc/security/audit_control
  [[ $NL$OUT$NL =~ "${NL}dir:([^$NL]+)$NL" ]] || unknown "The logging settings don't name a folder"
  VALUE=${match[1]}
}
control_stat() {  # sets U G M for the settings file
  can_open /etc/security/audit_control || not_here "macOS security logging isn't set up"
  run_ok /usr/bin/stat -f '%u|%g|%Lp' /etc/security/audit_control
  [[ $OUT =~ '^([0-9]+)[|]([0-9]+)[|]([0-7]+)$' ]] || unknown "stat gave an unexpected answer"
  U=${match[1]} G=${match[2]} M=${match[3]}
}
# mode_within MODE ALLOWED: no permission bits beyond the allowed ones
mode_within() { [[ $1 == [0-7]## ]] && (( (8#$1 & ~8#$2) == 0 )) }

# audit_items KIND FIELD WANT: every log file (or the folder) has the right owner, group or mode
audit_items() {
  local kind=$1 field=$2 want=$3 dir line n=0 bad=0
  local -a f
  audit_dir; dir=$VALUE
  run_ok /usr/bin/find "$dir" -exec /usr/bin/stat -f '%HT|%u|%g|%Lp|%N' '{}' +
  [[ $OUT == *"Directory|"* ]] || unknown "Couldn't list the log folder"
  for line in ${(f)OUT}; do
    f=("${(@s:|:)line}")
    [[ $f[1] == $kind ]] || continue
    (( n++ ))
    case $field in
      owner) [[ $f[2] == "$want" ]] || (( bad++ )) ;;
      group) [[ $f[3] == "$want" ]] || (( bad++ )) ;;
      mode)  mode_within "$f[4]" "$want" || (( bad++ )) ;;
    esac
  done
  (( n == 0 )) && not_here "There are no log files yet"
  (( bad == 0 )) && passed "Correct for all $n"
  failed "$bad of $n have the wrong $field"
}
no_acl() {  # PATH LS-FLAGS
  run_ok /bin/ls "$2" "$1"
  [[ $NL$OUT =~ "$NL[-d][-rwxsStT]{9}" ]] || unknown "Couldn't read the permissions of $1"
  [[ $NL$OUT =~ "$NL *[0-9]+: " ]] && failed "Extra access rules are set on $1"
  passed "No extra access rules"
}
LOGS="Security log"
LOGFIX="Ask whoever looks after this Mac to reset the permissions on the security log."

check audit_auditd_enabled "$LOGS" minor everyone "CIS 3.1" "macOS security logging is on" \
  "Ask whoever looks after this Mac to turn on the audit service. Apple has retired it, so weigh up whether it's worth having."
audit_auditd_enabled() {
  run /bin/launchctl print system/com.apple.auditd
  local loaded=$RC said=$OUT$ERR
  can_open /etc/security/audit_control || failed "Off. macOS no longer turns it on by itself"
  if (( loaded != 0 )); then
    [[ $said == *"Could not find service"* ]] && failed "Off"
    unknown "launchctl couldn't say whether logging is loaded"
  fi
  need_admin
  run_ok /usr/sbin/audit -c
  [[ $OUT == *AUC_AUDITING* ]] && passed "On"
  [[ $OUT == *AUC_* ]] && failed "Loaded, but not recording"
  unknown "audit gave an unexpected answer"
}
check audit_control_owner_configure "$LOGS" minor everyone "CIS 3.5" "Log settings belong to the system" "$LOGFIX"
audit_control_owner_configure() { control_stat; [[ $U == 0 ]] && passed "Owned by root"; failed "Owned by account number $U" }
check audit_control_group_configure "$LOGS" minor everyone "CIS 3.5" "Log settings belong to the system group" "$LOGFIX"
audit_control_group_configure() { control_stat; [[ $G == 0 ]] && passed "Group is wheel"; failed "Belongs to group number $G" }
check audit_control_mode_configure "$LOGS" minor everyone "CIS 3.5" "Log settings can't be changed by others" "$LOGFIX"
audit_control_mode_configure() { control_stat; mode_within "$M" 440 && passed "Permissions are $M"; failed "Permissions are $M, wider than 440" }
check audit_control_acls_configure "$LOGS" minor everyone "CIS 3.5" "Log settings have no extra access rules" "$LOGFIX"
audit_control_acls_configure() { can_open /etc/security/audit_control || not_here "macOS security logging isn't set up"; no_acl /etc/security/audit_control -le }
check audit_files_owner_configure "$LOGS" minor everyone "CIS 3.5" "Log files belong to the system" "$LOGFIX"
audit_files_owner_configure() { audit_items "Regular File" owner 0 }
check audit_files_group_configure "$LOGS" minor everyone "CIS 3.5" "Log files belong to the system group" "$LOGFIX"
audit_files_group_configure() { audit_items "Regular File" group 0 }
check audit_files_mode_configure "$LOGS" minor everyone "CIS 3.5" "Log files can't be read by others" "$LOGFIX"
audit_files_mode_configure() { audit_items "Regular File" mode 440 }
check audit_acls_files_configure "$LOGS" minor everyone "CIS 3.5" "Log files have no extra access rules" "$LOGFIX"
audit_acls_files_configure() { audit_dir; no_acl "$VALUE" -lae }
check audit_folder_owner_configure "$LOGS" minor everyone "CIS 3.5" "The log folder belongs to the system" "$LOGFIX"
audit_folder_owner_configure() { audit_items Directory owner 0 }
check audit_folder_group_configure "$LOGS" minor everyone "CIS 3.5" "The log folder belongs to the system group" "$LOGFIX"
audit_folder_group_configure() { audit_items Directory group 0 }
check audit_folders_mode_configure "$LOGS" minor everyone "CIS 3.5" "The log folder is closed to others" "$LOGFIX"
audit_folders_mode_configure() { audit_items Directory mode 700 }
check audit_acls_folders_configure "$LOGS" minor everyone "CIS 3.5" "The log folder has no extra access rules" "$LOGFIX"
audit_acls_folders_configure() { audit_dir; no_acl "$VALUE" -lde }
check audit_retention_configure "$LOGS" minor everyone "CIS 3.4" "Security logs are kept long enough" "$LOGFIX"
audit_retention_configure() {
  audit_dir
  local want=$(limit log_days 30)
  [[ $NL$OUT$NL =~ "${NL}expire-after:([0-9]+)([dy]?)[^$NL]*$NL" ]] || failed "No keep-for time in days is set"
  local days=${match[1]}
  [[ ${match[2]} == y ]] && (( days *= 365 ))
  [[ -z ${match[2]} ]] && failed "The keep-for time isn't in days"
  (( days >= want )) && passed "Kept for $days days"
  failed "Kept for $days days, less than $want"
}

# ---------- Core protections ----------
CORE="Core protections"

check system_settings_filevault_enforce "$CORE" critical everyone "CIS 2.6.6" "Your disk is encrypted" \
  "Open System Settings → Privacy & Security → FileVault and turn it on. Keep the recovery key somewhere safe."
system_settings_filevault_enforce() {
  run /usr/bin/fdesetup status
  case ${OUT%%$NL*} in
    "FileVault is On.") ;;
    "FileVault is Off."*) failed "FileVault is off" ;;
    *) unknown "FileVault gave an unexpected answer" ;;
  esac
  [[ $OUT == *"progress"* ]] && failed "FileVault is on, but the disk isn't fully encrypted yet"
  managed com.apple.MCX dontAllowFDEDisable && [[ $VALUE == 1 ]] && passed "On, enforced by a profile"
  passed_here "On"
}
check os_sip_enable "$CORE" critical everyone "CIS 5.1.2" "macOS protects its own files" \
  "Restart into Recovery, open Terminal and run: csrutil enable. Ask for help if you didn't switch this off yourself."
os_sip_enable() {
  run /usr/bin/csrutil status
  case ${OUT%%$NL*} in
    "System Integrity Protection status: enabled.") [[ $OUT == *"Custom Configuration"* ]] || passed "Fully on" ;;
    "System Integrity Protection status:"*) ;;
    *) unknown "csrutil gave an unexpected answer" ;;
  esac
  failed "System Integrity Protection is off or only partly on"
}
check os_authenticated_root_enable "$CORE" critical everyone "CIS 5.1.4" "The macOS system disk is sealed" \
  "Restart into Recovery, open Terminal and run: csrutil authenticated-root enable. Then reinstall macOS over the top."
os_authenticated_root_enable() {
  run_ok /sbin/mount
  [[ $NL$OUT$NL =~ "$NL([^$NL]* on / [(][^$NL]*)$NL" ]] || unknown "Couldn't find the system disk"
  [[ ${match[1]} == *sealed* ]] && passed "Sealed"
  failed "The seal is broken or off"
}
check os_mobile_file_integrity_enable "$CORE" critical everyone "CIS 5.1.3" "macOS checks that programs are signed" \
  "Ask for help. A startup setting is switching off a core macOS protection."
os_mobile_file_integrity_enable() {
  run_ok /usr/sbin/nvram -p
  [[ $OUT == *$TAB* ]] || unknown "The startup settings came back empty"
  # Anything but a plain 0 counts, and so do the two other settings with the same effect.
  [[ $OUT =~ 'amfi_get_out_of_my_way=(0x)?0*[^0[:space:]]|[[:space:]]amfi=|cs_enforcement_disable=(0x)?0*[^0[:space:]]' ]] && failed "Switched off by a startup setting"
  passed "On"
}
check os_gatekeeper_enable "$CORE" critical everyone "CIS 2.6.5" "New apps are checked before they open" \
  "Open System Settings → Privacy & Security and only allow apps from the App Store and known developers."
os_gatekeeper_enable() {
  run /usr/sbin/spctl --status
  case $OUT$ERR in
    *"assessments enabled"*) ;;
    *"assessments disabled"*) failed "Gatekeeper is off" ;;
    *) unknown "Gatekeeper gave an unexpected answer" ;;
  esac
  managed com.apple.systempolicy.control EnableAssessment && [[ $VALUE == 1 ]] && passed "On, enforced by a profile"
  passed_here "On"
}
check os_anti_virus_installed "$CORE" critical everyone "CIS 5.10" "Apple's malware protection is on" \
  "Ask for help. XProtect is part of macOS and should never be off."
os_anti_virus_installed() {
  # Asked just before the lock went on, because XProtect says "disabled" to any program in a sandbox.
  run /bin/cat "$WORK/xprotect-status"
  local said=$OUT$ERR
  [[ $said == *"launch scans: enabled"* && $said == *"background scans: enabled"* ]] && passed "Launch and background scans are on"
  [[ $said == *"scans: disabled"* ]] && failed "XProtect scans are off"
  unknown "XProtect gave an unexpected answer"
}
FW=/usr/libexec/ApplicationFirewall/socketfilterfw
check system_settings_firewall_enable "$CORE" critical everyone "CIS 2.2.1" "The firewall is on" \
  "Open System Settings → Network → Firewall and turn it on."
system_settings_firewall_enable() {
  run $FW --getglobalstate
  case $OUT in
    *"Firewall is enabled"*) ;;
    *"Firewall is disabled"*) failed "The firewall is off" ;;
    *) unknown "The firewall gave an unexpected answer" ;;
  esac
  managed com.apple.security.firewall EnableFirewall && [[ $VALUE == 1 ]] && passed "On, enforced by a profile"
  passed_here "On"
}
check system_settings_firewall_stealth_mode_enable "$CORE" minor everyone "CIS 2.2.2" "This Mac stays quiet on networks" \
  "Open System Settings → Network → Firewall → Options and turn on stealth mode."
system_settings_firewall_stealth_mode_enable() {
  run $FW --getstealthmode
  case $OUT in
    *"stealth mode is on"*|*"tealth mode enabled"*) ;;
    *"stealth mode is off"*|*"tealth mode disabled"*) failed "Stealth mode is off" ;;
    *) unknown "The firewall gave an unexpected answer" ;;
  esac
  managed com.apple.security.firewall EnableStealthMode && [[ $VALUE == 1 ]] && passed "On, enforced by a profile"
  passed_here "On"
}

# volumes WHICH: sets VALUE to the unencrypted ones
volumes() {
  local id name line skip=0 n=0
  local -a ids open
  run_ok /usr/sbin/diskutil list
  [[ $OUT == */dev/disk* ]] || unknown "diskutil listed no disks"
  run_ok /usr/sbin/diskutil list "$1"
  for line in ${(f)OUT}; do
    [[ $line == /dev/disk* ]] && { skip=0; [[ $line == *"disk image"* ]] && skip=1; continue }
    (( skip )) && continue
    [[ $line =~ '(APFS Volume|Apple_HFS|Logical Volume) .* (disk[0-9]+(s[0-9]+)*)$' ]] && ids+=("${match[2]}")
  done
  for id in $ids; do
    run_ok /usr/sbin/diskutil info "$id"
    [[ $NL$OUT$NL =~ "Volume Name: +([^$NL]*)$NL" ]] && name=${match[1]} || name=$id
    [[ $name == (Preboot|Recovery|VM|Update|xART|iSCPreboot|Hardware) ]] && continue
    (( n++ ))
    [[ $OUT =~ 'FileVault: +(Yes|No)' ]] || unknown "Couldn't tell whether the disk \"$name\" is encrypted"
    [[ ${match[1]} == No ]] && open+=("$name")
  done
  COUNT=$n VALUE=${(j:, :)open}
}
check os_internal_apfs_volumes_encrypted "$CORE" critical everyone "CIS 5.3.1" "Every built-in disk is encrypted" \
  "Turn on FileVault for the main disk. For other disks, erase them as APFS (Encrypted) after copying off what you need."
os_internal_apfs_volumes_encrypted() {
  volumes internal
  [[ -n $VALUE ]] && failed "Not encrypted: $VALUE"
  (( COUNT )) || unknown "diskutil showed no built-in disks"
  passed "All $COUNT are encrypted"
}
check os_external_apfs_hfs_volumes_encrypted "$CORE" important everyone "CIS 5.3.2" "Plugged-in disks are encrypted" \
  "In Finder, right-click the disk and choose Encrypt."
os_external_apfs_hfs_volumes_encrypted() {
  volumes external
  [[ -n $VALUE ]] && failed "Not encrypted: $VALUE"
  (( COUNT )) || not_here "No Mac-formatted disk is plugged in right now"
  passed "All $COUNT are encrypted"
}
check os_world_writable_system_folder_configure "$CORE" important everyone "CIS 5.1.6" "System folders can't be changed by anyone" \
  "Ask for help. Some system folders let any program write to them."
os_world_writable_system_folder_configure() {
  find_ok /System/Volumes/Data/System -type d -perm -2
  local part=$RC
  local -a bad=(${${(f)OUT}:#*(downloadDir|locks)*})
  (( ${#bad} || part == 0 )) || unknown "Could only search part of the system folders"
  (( ${#bad} == 0 )) && passed "None found"
  failed "${#bad} open to anyone, such as ${bad[1]}"
}
check os_system_wide_applications_configure "$CORE" important everyone "CIS 5.1.5" "Your apps can't be changed by anyone" \
  "Move the app to the Trash and install it again."
os_system_wide_applications_configure() {
  find_ok /Applications -iname '*.app' -type d -perm -2
  local -a bad=(${(f)OUT})
  (( ${#bad} == 0 )) && passed "None found"
  failed "Open to changes by anyone: ${(j:, :)${(@)bad[1,5]}}"
}

# ---------- Updates ----------
UPD="Updates"
UPDFIX="Open System Settings → General → Software Update, click the ⓘ next to Automatic Updates and turn everything on."

check system_settings_softwareupdate_current "$UPD" critical everyone "CIS 1.1" "This Mac has checked for updates lately" \
  "Open System Settings → General → Software Update and let it finish checking."
system_settings_softwareupdate_current() {
  local max=$(limit update_days 30) then days
  system_pref com.apple.SoftwareUpdate LastFullSuccessfulDate || unknown "macOS hasn't recorded a successful check"
  [[ $VALUE =~ '^([0-9]{4}-[0-9]{2}-[0-9]{2}) ' ]] || unknown "The last check has no readable date"
  strftime -r -s then '%Y-%m-%d' "${match[1]}" || unknown "The last check has no readable date"
  days=$(( (EPOCHSECONDS - then) / 86400 ))
  (( days < -1 )) && unknown "The last check is dated in the future"
  (( days <= max )) && passed "Last checked ${match[1]}"
  failed "Last checked $days days ago"
}
check system_settings_software_update_download_enforce "$UPD" important everyone "CIS 1.2" "Updates download by themselves" "$UPDFIX"
system_settings_software_update_download_enforce() { want system com.apple.SoftwareUpdate AutomaticDownload 1 unknown "On" "Off" }
check system_settings_install_macos_updates_enforce "$UPD" important everyone "CIS 1.3" "macOS updates install by themselves" "$UPDFIX"
system_settings_install_macos_updates_enforce() { want system com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates 1 unknown "On" "Off" }
check os_software_update_app_update_enforce "$UPD" important everyone "CIS 1.4" "App Store apps update by themselves" \
  "Open the App Store, then Settings, and turn on Automatic Updates."
os_software_update_app_update_enforce() {
  managed com.apple.SoftwareUpdate AutomaticallyInstallAppUpdates && {
    [[ $VALUE == 1 ]] && passed "On, enforced by a profile"; failed "Off, set by a profile" }
  want system com.apple.commerce AutoUpdate 1 unknown "On" "Off"
}
check system_settings_critical_update_install_enforce "$UPD" critical everyone "CIS 1.5" "Urgent security fixes install by themselves" "$UPDFIX"
system_settings_critical_update_install_enforce() { want system com.apple.SoftwareUpdate CriticalUpdateInstall 1 unknown "On" "Off" }
check os_config_data_install_enforce "$UPD" critical everyone "CIS 1.5" "Apple's malware definitions update by themselves" "$UPDFIX"
os_config_data_install_enforce() { want system com.apple.SoftwareUpdate ConfigDataInstall 1 unknown "On" "Off" }
check os_software_update_deferral "$UPD" important everyone "CIS 1.6" "No profile is holding updates back for long" \
  "Ask whoever manages this Mac to shorten the update delay."
os_software_update_deferral() {
  local max=$(limit defer_days 30)
  managed com.apple.applicationaccess enforcedSoftwareUpdateDelay || passed "Nothing is delaying updates"
  [[ $VALUE == <-> ]] || unknown "The delay isn't a number"
  (( VALUE <= max )) && passed "Delayed by $VALUE days, within the limit"
  failed "Updates are delayed by $VALUE days"
}

# ---------- Signing in and locking ----------
LOCK="Signing in and locking"

check system_settings_automatic_login_disable "$LOCK" critical everyone "CIS 2.13.3" "The Mac asks for a password when it starts" \
  "Open System Settings → Users & Groups and turn off automatic login."
system_settings_automatic_login_disable() {
  managed com.apple.loginwindow com.apple.login.mcx.DisableAutoLoginClient && [[ $VALUE == 1 ]] && passed "Yes, enforced by a profile"
  system_pref com.apple.loginwindow autoLoginUser && failed "Automatic login is on"
  passed_here "Automatic login is off"
}
# screen_lock: sets VALUE to off, or a number of seconds
screen_lock() {
  run_user /usr/sbin/sysadminctl -screenLock status
  local said="$OUT $ERR"
  if [[ $said == *"screenLock delay is immediate"* ]]; then VALUE=0
  elif [[ $said =~ 'screenLock delay is ([0-9]+) second' ]]; then VALUE=${match[1]}
  elif [[ $said == *"screenLock is off"* ]]; then VALUE=off
  else unknown "macOS didn't say how the screen locks"; fi
}
LOCKFIX="Open System Settings → Lock Screen and set \"Require password after screen saver begins or display is turned off\" to Immediately."
check system_settings_screensaver_password_enforce "$LOCK" critical everyone "CIS 2.11.2" "Unlocking the screen needs a password" "$LOCKFIX"
system_settings_screensaver_password_enforce() {
  screen_lock
  [[ $VALUE == off ]] && failed "No password is asked for"
  managed com.apple.screensaver askForPassword && [[ $VALUE == 1 ]] && passed "Yes, enforced by a profile"
  passed_here "Yes"
}
check system_settings_screensaver_ask_for_password_delay_enforce "$LOCK" critical everyone "CIS 2.11.2" "The screen locks straight away" "$LOCKFIX"
system_settings_screensaver_ask_for_password_delay_enforce() {
  local max=$(limit lock_seconds 5) delay
  screen_lock; delay=$VALUE
  [[ $delay == off ]] && failed "It never locks"
  (( delay <= max )) || failed "It waits $delay seconds"
  managed com.apple.screensaver askForPasswordDelay && passed "After $delay seconds, enforced by a profile"
  passed_here "After $delay seconds"
}
check system_settings_screensaver_timeout_enforce "$LOCK" important everyone "CIS 2.11.1" "The screen saver starts when you step away" \
  "Open System Settings → Lock Screen and set \"Start Screen Saver when inactive\" to 15 minutes or less."
system_settings_screensaver_timeout_enforce() {
  local max=$(limit idle_seconds 900) by="passed_here"
  if managed com.apple.screensaver idleTime; then by="passed"
  else host_pref com.apple.screensaver idleTime || failed "Never set, so macOS's longer default applies"; fi
  [[ $VALUE == <-> ]] || unknown "The time isn't a number"
  (( VALUE == 0 )) && failed "It never starts"
  (( VALUE <= max )) && $by "After $(( VALUE / 60 )) minutes"
  failed "It waits $(( VALUE / 60 )) minutes"
}
check system_settings_hot_corners_secure "$LOCK" important everyone "CIS 2.7.1" "No screen corner stops the screen from locking" \
  "Open System Settings → Desktop & Dock → Hot Corners and remove \"Disable Screen Saver\"."
system_settings_hot_corners_secure() {
  local c
  for c in tl tr bl br; do
    managed com.apple.dock wvous-$c-corner || user_pref com.apple.dock wvous-$c-corner || continue
    [[ $VALUE == 6 ]] && failed "One corner is set to Disable Screen Saver"
  done
  passed "None"
}
check os_unlock_active_user_session_disable "$LOCK" important everyone "CIS 5.7" "Only you can unlock your screen" \
  "Ask whoever looks after this Mac to require the session owner to unlock the screen. Administrators can unlock it today."
os_unlock_active_user_session_disable() {
  local rule
  run /usr/bin/security -q authorizationdb read system.login.screensaver
  plist_after rule string "$OUT" || unknown "Couldn't read the unlock rule"
  rule=$VALUE
  [[ $rule == authenticate-session-owner ]] && passed "Yes"
  run /usr/bin/security -q authorizationdb read "$rule"
  [[ $OUT == *"<plist"* ]] || unknown "Couldn't read the unlock rule $rule"
  plist_after rule string "$OUT" && [[ $VALUE == authenticate-session-owner ]] && passed "Yes"
  failed "An administrator can unlock it too"
}
check system_settings_guest_account_disable "$LOCK" important everyone "CIS 2.13.1" "The guest account is off" \
  "Open System Settings → Users & Groups → Guest User and turn it off."
system_settings_guest_account_disable() {
  managed com.apple.MCX DisableGuestAccount && [[ $VALUE == 1 ]] && passed "Off, enforced by a profile"
  run /usr/sbin/sysadminctl -guestAccount status
  case ${(L)OUT}${(L)ERR} in
    *"guest account disabled"*) passed_here "Off" ;;
    *"guest account enabled"*) failed "Guests can sign in" ;;
    *) unknown "macOS didn't say whether guests can sign in" ;;
  esac
}
check os_guest_folder_removed "$LOCK" minor everyone "CIS 5.9" "No guest folder is left behind" \
  "Ask whoever looks after this Mac to remove the folder /Users/Guest."
os_guest_folder_removed() {
  run_ok /bin/ls /Users/
  [[ $NL$OUT$NL == *"${NL}Shared$NL"* ]] || unknown "Couldn't list the home folders"
  [[ $NL$OUT$NL == *"${NL}Guest$NL"* ]] && failed "There is one"
  passed "None"
}
check os_root_disable "$LOCK" critical everyone "CIS 5.6" "Nobody can sign in as root" \
  "Open Directory Utility, choose Edit, then Disable Root User."
os_root_disable() {
  need_admin  # macOS tells anybody else that root has no password, even when it has one
  run /usr/bin/dscl /Local/Default read /Users/root AuthenticationAuthority
  [[ $OUT$ERR == *"No such key: AuthenticationAuthority"* ]] && passed "Root has no password"
  [[ $OUT == *DisabledUser* ]] && passed "Root is disabled"
  [[ $OUT == *"AuthenticationAuthority:"* ]] && failed "The root account can sign in"
  unknown "Couldn't read the root account"
}
check os_password_hint_remove "$LOCK" minor everyone "CIS 2.12.1" "No account shows a password hint" \
  "Change your password in System Settings → Users & Groups and leave the hint empty."
os_password_hint_remove() {
  run_ok /usr/bin/dscl . -list /Users
  [[ $NL$OUT$NL == *"${NL}root$NL"* ]] || unknown "Couldn't list the accounts"
  run_ok /usr/bin/dscl . -list /Users hint
  local line n=0
  for line in ${(f)OUT}; do [[ $line =~ '^[^ ]+ +[^ ]' ]] && (( n++ )); done
  (( n )) && failed "$n account(s) have a hint"
  passed "None"
}
check system_settings_password_hints_disable "$LOCK" minor everyone "CIS 2.11.5" "The sign-in window never shows hints" \
  "Open System Settings → Lock Screen and turn off \"Show password hints\"."
system_settings_password_hints_disable() { want system com.apple.loginwindow RetriesUntilHint 0 fail "Hints are off" "Hints aren't switched off" }
check system_settings_loginwindow_prompt_username_password_enforce "$LOCK" minor everyone "CIS 2.11.4" "The sign-in window doesn't list accounts" \
  "Open System Settings → Lock Screen and set \"Login window shows\" to Name and password."
system_settings_loginwindow_prompt_username_password_enforce() { want system com.apple.loginwindow SHOWFULLNAME 1 fail "It asks for a name and password" "It shows a list of accounts" }
check system_settings_loginwindow_loginwindowtext_enable "$LOCK" minor everyone "CIS 2.11.3" "The lock screen shows a message" \
  "Open System Settings → Lock Screen and turn on \"Show message when locked\". A phone number helps a lost Mac get home."
system_settings_loginwindow_loginwindowtext_enable() {
  managed com.apple.loginwindow LoginwindowText || system_pref com.apple.loginwindow LoginwindowText || failed "No message is set"
  [[ -n ${VALUE// /} ]] && passed "A message is set"
  failed "The message is empty"
}
check os_home_folders_secure "$LOCK" minor everyone "CIS 5.1.1" "Other accounts can't look in your home folder" \
  "In Terminal, run: chmod 700 ~"
os_home_folders_secure() {
  local line n=0; local -a bad
  run_ok /usr/bin/find /System/Volumes/Data/Users -maxdepth 1 -type d -exec /usr/bin/stat -f '%Lp|%N' '{}' +
  for line in ${(f)OUT}; do
    [[ ${line##*/} == (Users|Shared|Guest) ]] && continue
    (( n++ ))
    [[ ${line%%|*} == (700|711) ]] || bad+=("${line##*/}")
  done
  (( n )) || unknown "No home folders were listed"
  (( ${#bad} == 0 )) && passed "All $n are closed"
  failed "Others can list: ${(j:, :)bad}"
}

# ---------- Password rules ----------
PASS="Password rules"
PASSFIX="These rules come from a company profile. Ask whoever manages this Mac."

# policy KEY: sets VALUE to a number, or ends the check
policy() {
  run_ok /usr/bin/pwpolicy -getaccountpolicies
  [[ $OUT == *"account policies"* || $OUT == *"<plist"* ]] || unknown "pwpolicy gave an unexpected answer"
  plist_after "$1" integer "$OUT" || failed "No rule is set"
  [[ $VALUE == <-> ]] || unknown "The rule isn't a number"
}
check pwpolicy_account_lockout_enforce "$PASS" important everyone "CIS 5.2.1" "Wrong passwords lock the account" "$PASSFIX"
pwpolicy_account_lockout_enforce() {
  local max=$(limit wrong_passwords 5)
  policy policyAttributeMaximumFailedAuthentications
  (( VALUE > 0 && VALUE <= max )) && passed "After $VALUE tries"
  failed "Only after $VALUE tries"
}
check pwpolicy_account_lockout_timeout_enforce "$PASS" minor everyone "CIS 5.2.1" "A locked account stays locked for a while" "$PASSFIX"
pwpolicy_account_lockout_timeout_enforce() {
  local min=$(limit lockout_minutes 15)
  policy autoEnableInSeconds
  (( VALUE >= min * 60 )) && passed "For $(( VALUE / 60 )) minutes"
  failed "Only for $VALUE seconds"
}
check pwpolicy_history_enforce "$PASS" minor everyone "CIS 5.2.8" "Old passwords can't be used again" "$PASSFIX"
pwpolicy_history_enforce() {
  local min=$(limit password_history 24)
  policy policyAttributePasswordHistoryDepth
  (( VALUE >= min )) && passed "The last $VALUE are blocked"
  failed "Only the last $VALUE are blocked"
}
check pwpolicy_max_lifetime_enforce "$PASS" minor everyone "CIS 5.2.7" "Passwords are changed now and then" "$PASSFIX"
pwpolicy_max_lifetime_enforce() {
  local max=$(limit password_days 365)
  policy policyAttributeExpiresEveryNDays
  (( VALUE > 0 && VALUE <= max )) && passed "Every $VALUE days"
  failed "Set to every $VALUE days"
}
check pwpolicy_minimum_length_enforce "$PASS" important everyone "CIS 5.2.2" "Short passwords aren't accepted" "$PASSFIX"
pwpolicy_minimum_length_enforce() {
  local min=$(limit password_length 15) best=0 rest
  run_ok /usr/bin/pwpolicy -getaccountpolicies
  [[ $OUT == *"account policies"* || $OUT == *"<plist"* ]] || unknown "pwpolicy gave an unexpected answer"
  rest=$OUT
  while [[ $rest =~ "policyAttributePassword matches '(\^[$][|])?[.][{]([0-9]+),"  ]]; do
    (( match[2] > best )) && best=${match[2]}
    rest=${rest[MEND+1,-1]}
  done
  (( best >= min )) && passed "At least $best characters"
  (( best )) && failed "Only $best characters are needed"
  failed "No rule is set"
}

# ---------- Administrator rights ----------
ADM="Administrator rights"
SUDOFIX="Ask whoever looks after this Mac to add this to the sudo settings with visudo."
sudo_settings() {
  need_admin
  # sudo can't start inside the lock, so its settings were saved just before.
  run_ok /bin/cat "$WORK/sudo-settings"
  [[ $OUT == *"Authentication timestamp timeout"* ]] || unknown "sudo didn't show its settings"
}
check os_sudo_timeout_configure "$ADM" important everyone "CIS 5.4" "Admin rights end after each command" "$SUDOFIX"
os_sudo_timeout_configure() {
  sudo_settings
  local max=$(limit sudo_minutes 0)
  [[ $OUT =~ 'Authentication timestamp timeout: (-?[0-9]+)([.][0-9]+)? minutes' ]] || unknown "sudo didn't show the time"
  local m=${match[1]} part=${match[2]:-.0}
  (( m < 0 )) && failed "They never end"
  (( m + 0$part <= max )) && passed "After $m minutes"
  failed "They last $m minutes"
}
check os_sudoers_timestamp_type_configure "$ADM" important everyone "CIS 5.5" "Admin rights stay in one Terminal window" "$SUDOFIX"
os_sudoers_timestamp_type_configure() {
  sudo_settings
  [[ $OUT =~ "Type of authentication timestamp record: ([a-z]+)" ]] || unknown "sudo didn't show the setting"
  [[ ${match[1]} == tty ]] && passed "Yes"
  failed "Shared more widely (${match[1]})"
}
check os_sudo_log_enforce "$ADM" minor everyone "CIS 5.11" "Admin commands are logged" "$SUDOFIX"
os_sudo_log_enforce() {
  sudo_settings
  [[ $OUT == *"Log when a command is allowed by sudoers"* ]] && passed "Yes"
  failed "They aren't logged"
}
check system_settings_system_wide_preferences_configure "$ADM" important everyone "CIS 2.6.8" "Changing system settings needs an administrator" \
  "Open System Settings → Privacy & Security → Advanced and require an administrator password for system-wide settings."
system_settings_system_wide_preferences_configure() {
  local db key value; local -a bad
  for db in "" .energysaver .network .printing .sharing .softwareupdate .startupdisk .timemachine; do
    run_ok /usr/bin/security -q authorizationdb read "system.preferences$db"
    [[ $OUT == *"<dict>"* ]] || unknown "Couldn't read the rule for system.preferences$db"
    for key value in shared false authenticate-user true session-owner false; do
      plist_bool $key "$OUT" && [[ $VALUE == $value ]] || bad+=("${db:-general}")
    done
    plist_after group string "$OUT" && [[ $VALUE == admin ]] || bad+=("${db:-general}")
  done
  bad=(${(u)bad#.})
  (( ${#bad} == 0 )) && passed "Yes, for all 8 areas"
  failed "Not every time, for: ${(j:, :)bad}"
}

# ---------- Sharing ----------
SHARE="Sharing"
SHAREFIX="Open System Settings → General → Sharing and turn it off."

check system_settings_ssh_disable "$SHARE" critical everyone "CIS 2.3.3.4" "Remote login (SSH) is off" "$SHAREFIX"
system_settings_ssh_disable() { service_off com.openssh.sshd "Remote login" }
check system_settings_screen_sharing_disable "$SHARE" critical everyone "CIS 2.3.3.1" "Screen sharing is off" "$SHAREFIX"
system_settings_screen_sharing_disable() { service_off com.apple.screensharing "Screen sharing" }
check system_settings_smbd_disable "$SHARE" important everyone "CIS 2.3.3.2" "File sharing is off" "$SHAREFIX"
system_settings_smbd_disable() { service_off com.apple.smbd "File sharing" }
check system_settings_rae_disable "$SHARE" important everyone "CIS 2.3.3.6" "Remote control by other apps is off" "$SHAREFIX"
system_settings_rae_disable() { service_off com.apple.AEServer "Remote application scripting" }
check os_httpd_disable "$SHARE" important everyone "CIS 4.2" "The built-in web server is off" \
  "In Terminal, run: sudo launchctl disable system/org.apache.httpd"
os_httpd_disable() { service_off org.apache.httpd "The web server" }
check os_nfsd_disable "$SHARE" important everyone "CIS 4.3" "The built-in network file server is off" \
  "In Terminal, run: sudo launchctl disable system/com.apple.nfsd"
os_nfsd_disable() {
  run /sbin/nfsd status
  local said="$OUT $ERR"
  [[ $said == *"nfsd is running"* ]] && failed "It is on"
  [[ $said == *"service is enabled"* ]] && failed "It isn't running, but it's set to start"
  [[ $said == *"service is disabled"* ]] && passed "Off"
  unknown "nfsd gave an unexpected answer"
}
check system_settings_remote_management_disable "$SHARE" critical everyone "CIS 2.3.3.5" "Remote management is off" "$SHAREFIX"
system_settings_remote_management_disable() {
  run /usr/libexec/mdmclient QuerySecurityInfo
  [[ $OUT =~ 'RemoteDesktopEnabled = ([01])' ]] || unknown "macOS didn't say whether remote management is on"
  [[ ${match[1]} == 0 ]] && passed "Off"
  failed "It is on"
}
check system_settings_printer_sharing_disable "$SHARE" minor everyone "CIS 2.3.3.3" "Printer sharing is off" "$SHAREFIX"
system_settings_printer_sharing_disable() {
  run_ok /usr/sbin/cupsctl
  [[ $OUT =~ '_share_printers=([01])' ]] || unknown "The print system didn't say"
  [[ ${match[1]} == 0 ]] && passed "Off"
  failed "It is on"
}
check system_settings_internet_sharing_disable "$SHARE" important everyone "CIS 2.3.3.7" "Internet sharing is off" "$SHAREFIX"
system_settings_internet_sharing_disable() {
  local file=/Library/Preferences/SystemConfiguration/com.apple.nat.plist
  managed com.apple.MCX forceInternetSharingOff && [[ $VALUE == 1 ]] && passed "Off, enforced by a profile"
  can_open $file || passed_here "Never switched on"
  run /usr/bin/plutil -extract NAT.Enabled raw -o - $file
  case $OUT in
    0|false) passed_here "Off" ;;
    1|true) failed "It is on" ;;
  esac
  [[ $OUT$ERR == *"No value at that key path"* ]] && passed_here "Never switched on"
  unknown "Couldn't read the setting"
}
check system_settings_bluetooth_sharing_disable "$SHARE" minor everyone "CIS 2.3.3.10" "Bluetooth sharing is off" "$SHAREFIX"
system_settings_bluetooth_sharing_disable() { want host com.apple.Bluetooth PrefKeyServicesEnabled 0 pass "Off" "It is on" }
check system_settings_guest_access_smb_disable "$SHARE" important everyone "CIS 2.13.2" "Guests can't open shared folders" \
  "Open System Settings → Users & Groups → Guest User and turn off access to shared folders."
system_settings_guest_access_smb_disable() {
  run /usr/sbin/sysadminctl -smbGuestAccess status
  case ${(L)OUT}${(L)ERR} in
    *"smb guest access disabled"*) passed "Off" ;;
    *"smb guest access enabled"*) failed "Guests can open shared folders" ;;
    *) unknown "macOS didn't say whether guests have access" ;;
  esac
}
check os_airdrop_disable "$SHARE" minor everyone "CIS 2.3.1.1" "AirDrop is off when you don't need it" \
  "Set AirDrop to No One in Control Centre when you're not using it. A company profile can turn it off fully."
os_airdrop_disable() {
  managed com.apple.applicationaccess allowAirDrop && [[ $VALUE == 0 ]] && passed "Off, enforced by a profile"
  user_pref com.apple.NetworkBrowser DisableAirDrop && [[ $VALUE == 1 ]] && passed_here "Off"
  user_pref com.apple.sharingd DiscoverableMode && failed "Available. Who can send to you: $VALUE"
  failed "Available"
}
check system_settings_airplay_receiver_disable "$SHARE" important everyone "CIS 2.3.1.2" "Others can't play to this Mac" \
  "Open System Settings → General → AirDrop & Handoff and turn off AirPlay Receiver."
system_settings_airplay_receiver_disable() {
  managed com.apple.applicationaccess allowAirPlayIncomingRequests && [[ $VALUE == 0 ]] && passed "Off, enforced by a profile"
  want host com.apple.controlcenter AirplayReceiverEnabled 0 fail "AirPlay Receiver is off" "AirPlay Receiver is on"
}

# ---------- Safari ----------
SAFARI="Safari"
# Safari keeps its settings in a protected folder, so a blocked read must not look like "never set".
safari() {  # KEY VALUE UNSET GOOD BAD
  managed com.apple.Safari "$1" && { [[ $VALUE == "$2" ]] && passed "$4, enforced by a profile"; failed "$5, set by a profile" }
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in, so personal settings can't be read"
  local file=$LUCY_HOME/Library/Containers/com.apple.Safari/Data/Library/Preferences/com.apple.Safari.plist
  can_open "$file" || not_here "Safari hasn't been used on this account"
  run /usr/bin/plutil -extract "${1//./\\.}" raw -o - "$file"
  if (( RC == 0 )); then
    [[ $(norm "$OUT") == "$2" ]] && passed_here "$4"
    failed "$5"
  fi
  [[ $OUT$ERR == *"No value at that key path"* ]] || unknown "Couldn't read Safari's settings"
  [[ $3 == pass ]] && passed_here "$4 (Safari's default)"
  failed "$5"
}
check os_safari_open_safe_downloads_disable "$SAFARI" important everyone "CIS 6.3.1" "Downloads don't open by themselves" \
  "In Safari → Settings → General, untick \"Open 'safe' files after downloading\"."
os_safari_open_safe_downloads_disable() { safari AutoOpenSafeDownloads 0 fail "Off" "They do" }
check os_safari_warn_fraudulent_website_enable "$SAFARI" important everyone "CIS 6.3.3" "Safari warns about fake websites" \
  "In Safari → Settings → Security, tick \"Warn when visiting a fraudulent website\"."
os_safari_warn_fraudulent_website_enable() { safari WarnAboutFraudulentWebsites 1 pass "On" "Off" }
check os_safari_prevent_cross-site_tracking_enable "$SAFARI" minor everyone "CIS 6.3.4" "Safari blocks tracking between sites" \
  "In Safari → Settings → Privacy, tick \"Prevent cross-site tracking\"."
os_safari_prevent_cross-site_tracking_enable() { safari WebKitPreferences.storageBlockingPolicy 1 pass "On" "Off" }
check os_safari_advertising_privacy_protection_enable "$SAFARI" minor everyone "CIS 6.3.6" "Safari limits what adverts learn" \
  "In Safari → Settings → Advanced, tick the option for privacy-preserving ad measurement."
os_safari_advertising_privacy_protection_enable() { safari WebKitPreferences.privateClickMeasurementEnabled 1 pass "On" "Off" }
check os_safari_show_full_website_address_enable "$SAFARI" minor everyone "CIS 6.3.7" "Safari shows the full web address" \
  "In Safari → Settings → Advanced, tick \"Show full website address\"."
os_safari_show_full_website_address_enable() { safari ShowFullURLInSmartSearchField 1 fail "On" "Off" }
check os_safari_show_status_bar_enabled "$SAFARI" minor everyone "CIS 6.3.10" "Safari shows where links lead" \
  "In Safari, choose View → Show Status Bar."
os_safari_show_status_bar_enabled() { safari ShowOverlayStatusBar 1 fail "On" "Off" }

# ---------- Privacy ----------
PRIV="Privacy"
AIFIX="Open System Settings → Apple Intelligence & Siri to turn it off yourself. Only a company profile can block it for good."

restricted() {  # KEY: only a profile can block this
  managed com.apple.applicationaccess "$1" || failed "Allowed. Nothing on this Mac blocks it"
  [[ $VALUE == 0 ]] && passed "Blocked by a profile"
  failed "Allowed by a profile"
}
check os_writing_tools_disable "$PRIV" minor everyone "CIS 2.5.1.2" "Apple's AI writing tools are blocked" "$AIFIX"
os_writing_tools_disable() { restricted allowWritingTools }
check os_mail_summary_disable "$PRIV" minor everyone "CIS 2.5.1.3" "Apple's AI mail summaries are blocked" "$AIFIX"
os_mail_summary_disable() { restricted allowMailSummary }
check os_notes_transcription_disable "$PRIV" minor everyone "CIS 2.5.1.4" "Apple's AI note transcripts are blocked" "$AIFIX"
os_notes_transcription_disable() { restricted allowNotesTranscription }
check os_notes_transcription_summary_disable "$PRIV" minor everyone "CIS 2.5.1.4" "Apple's AI transcript summaries are blocked" "$AIFIX"
os_notes_transcription_summary_disable() { restricted allowNotesTranscriptionSummary }
check system_settings_external_intelligence_disable "$PRIV" minor everyone "CIS 2.5.1.1" "Siri can't pass questions to ChatGPT" "$AIFIX"
system_settings_external_intelligence_disable() { restricted allowExternalIntelligenceIntegrations }
check system_settings_external_intelligence_sign_in_disable "$PRIV" minor everyone "CIS 2.5.1.1" "Nobody can sign in to ChatGPT through Siri" "$AIFIX"
system_settings_external_intelligence_sign_in_disable() { restricted allowExternalIntelligenceIntegrationsSignIn }
check os_on_device_dictation_enforce "$PRIV" minor everyone "CIS 2.18.1" "Dictation stays on this Mac" \
  "Turn dictation off in System Settings → Keyboard if you don't use it. Only a company profile can force it to stay on the Mac."
os_on_device_dictation_enforce() { want managed com.apple.applicationaccess forceOnDeviceOnlyDictation 1 fail "Yes" "Nothing enforces it" }
check system_settings_siri_disable "$PRIV" minor everyone "CIS 2.5.2.1" "Siri is off" \
  "Open System Settings → Apple Intelligence & Siri and turn Siri off."
system_settings_siri_disable() {
  managed com.apple.applicationaccess allowAssistant && [[ $VALUE == 0 ]] && passed "Blocked by a profile"
  want user com.apple.assistant.support "Assistant Enabled" 0 pass "Off" "Siri is on"
}
SENDFIX="Open System Settings → Privacy & Security → Analytics & Improvements and turn everything off."
check system_settings_diagnostics_reports_disable "$PRIV" minor everyone "CIS 2.6.3.1, 2.6.3.4" "Usage reports aren't sent to Apple" "$SENDFIX"
system_settings_diagnostics_reports_disable() {
  managed com.apple.applicationaccess allowDiagnosticSubmission && [[ $VALUE == 0 ]] && passed "Off, enforced by a profile"
  want system "/Library/Application Support/CrashReporter/DiagnosticMessagesHistory" AutoSubmit 0 unknown "Off" "They are sent"
}
check system_settings_improve_siri_dictation_disable "$PRIV" minor everyone "CIS 2.6.3.2" "Siri recordings aren't sent to Apple" "$SENDFIX"
system_settings_improve_siri_dictation_disable() { want user com.apple.assistant.support "Siri Data Sharing Opt-In Status" 2 unknown "Off" "They may be sent" }
check system_settings_improve_assistive_voice_disable "$PRIV" minor everyone "CIS 2.6.3.3" "Voice feature recordings aren't sent to Apple" "$SENDFIX"
system_settings_improve_assistive_voice_disable() { want user com.apple.Accessibility AXSAudioDonationSiriImprovementEnabled 0 unknown "Off" "They are sent" }
check system_settings_improve_search_disable "$PRIV" minor everyone "CIS 2.9.1" "Searches aren't sent to Apple to improve Search" \
  "Open System Settings → Spotlight and turn off \"Help Apple Improve Search\"."
system_settings_improve_search_disable() { want user com.apple.assistant.support "Search Queries Data Sharing Status" 2 unknown "Off" "They may be sent" }
check system_settings_personalized_advertising_disable "$PRIV" minor everyone "CIS 2.6.4" "Apple adverts aren't personalised" \
  "Open System Settings → Privacy & Security → Apple Advertising and turn it off."
system_settings_personalized_advertising_disable() {
  managed com.apple.applicationaccess allowApplePersonalizedAdvertising && [[ $VALUE == 0 ]] && passed "Off, enforced by a profile"
  want user com.apple.AdLib allowApplePersonalizedAdvertising 0 unknown "Off" "They are"
}
check system_settings_location_services_menu_enforce "$PRIV" minor everyone "CIS 2.6.1.2" "You can see when your location is used" \
  "Open System Settings → Privacy & Security → Location Services → System Services → Details and show the icon in the menu bar."
system_settings_location_services_menu_enforce() { want system com.apple.locationmenu ShowSystemServices 1 fail "The menu bar shows it" "The menu bar doesn't show it" }
check os_terminal_secure_keyboard_enable "$PRIV" minor everyone "CIS 6.4.1" "Other apps can't read what you type in Terminal" \
  "In Terminal, open the Terminal menu and tick Secure Keyboard Entry."
os_terminal_secure_keyboard_enable() { want user com.apple.Terminal SecureKeyboardEntry 1 fail "On" "Off" }

# ---------- Upkeep ----------
UPK="Clock, sleep and backups"

check os_time_server_enabled "$UPK" important everyone "CIS 2.3.2.2" "The clock service is running" "Restart the Mac. If this comes back, ask for help."
os_time_server_enabled() {
  run /bin/launchctl print system/com.apple.timed
  (( RC == 0 )) && [[ $OUT == *"com.apple.timed = {"* ]] && passed "Yes"
  [[ $OUT$ERR == *"Could not find service"* ]] && failed "It isn't running"
  unknown "launchctl couldn't say"
}
CLOCKFIX="Open System Settings → General → Date & Time and turn on \"Set time and date automatically\"."
check system_settings_time_server_enforce "$UPK" important everyone "CIS 2.3.2.1" "The clock sets itself" "$CLOCKFIX"
system_settings_time_server_enforce() {
  managed com.apple.timed TMAutomaticTimeOnlyEnabled && [[ $VALUE == 1 ]] && passed "Yes, enforced by a profile"
  need_admin
  run /usr/sbin/systemsetup -getusingnetworktime
  case $OUT in
    *"Network Time: On"*) passed_here "Yes" ;;
    *"Network Time: Off"*) failed "No" ;;
    *) unknown "macOS didn't say" ;;
  esac
}
check system_settings_time_server_configure "$UPK" minor everyone "CIS 2.3.2.1" "The clock uses a trusted source" "$CLOCKFIX"
system_settings_time_server_configure() {
  local ok=" $(limit time_servers "time.apple.com time.euro.apple.com time.asia.apple.com") "
  if ! managed com.apple.MCX timeServer; then
    need_admin
    run /usr/sbin/systemsetup -getnetworktimeserver
    [[ $OUT =~ 'Network Time Server: *([A-Za-z0-9.-]+)' ]] || unknown "macOS didn't name a time server"
    VALUE=${match[1]}
  fi
  [[ $ok == *" $VALUE "* ]] && passed "$VALUE"
  failed "It uses $VALUE"
}
pm_setting() {  # KEY NAME
  run_ok /usr/bin/pmset -g custom
  [[ $OUT == *"Power:"* ]] || unknown "pmset gave an unexpected answer"
  local line n=0 on=0
  for line in ${(f)OUT}; do
    [[ $line =~ "^ *$1 +([0-9]+)" ]] || continue
    (( n++ )); (( match[1] )) && (( on++ ))
  done
  (( n )) || not_here "This Mac has no $2 setting"
  (( on )) && failed "It is on"
  passed "Off"
}
check os_power_nap_disable "$UPK" minor everyone "CIS 2.10.2" "The Mac stays asleep when it sleeps" "In Terminal, run: sudo pmset -a powernap 0"
os_power_nap_disable() { pm_setting powernap "Power Nap" }
check system_settings_wake_network_access_disable "$UPK" minor everyone "CIS 2.10.3" "The network can't wake this Mac" \
  "Open System Settings → Battery → Options (or Energy) and set \"Wake for network access\" to Never."
system_settings_wake_network_access_disable() { pm_setting womp "wake for network" }
check os_install_log_retention_configure "$UPK" minor everyone "CIS 3.3" "Install records are kept for a year" \
  "Ask whoever looks after this Mac to add ttl=365 to /etc/asl/com.apple.install and remove all_max."
os_install_log_retention_configure() {
  local days=$(limit install_log_days 365) line; local -a rules
  run /usr/bin/grep -rh /var/log/install.log /etc/asl /etc/asl.conf
  for line in ${(f)OUT}; do [[ $line =~ '^[*>] *(file )? */var/log/install.log' ]] && rules+=("$line"); done
  (( ${#rules} )) || unknown "Couldn't find the install log's settings"
  (( ${#rules} > 1 )) && failed "More than one rule sets this"
  [[ $rules[1] == *all_max* ]] && failed "A size limit can delete records early"
  [[ $rules[1] =~ 'ttl=([0-9]+)' ]] || failed "No keep-for time is set"
  (( match[1] >= days )) && passed "Kept for ${match[1]} days"
  failed "Kept for only ${match[1]} days"
}
check system_settings_time_machine_encrypted_configure "$UPK" important everyone "CIS 2.3.4.2" "Your backups are encrypted" \
  "Open System Settings → General → Time Machine, remove the disk and add it again with encryption."
system_settings_time_machine_encrypted_configure() {
  local file=/Library/Preferences/com.apple.TimeMachine.plist
  can_open $file || not_here "Time Machine has never been set up"
  run_ok /usr/bin/plutil -p $file
  [[ $OUT == "{"* ]] || unknown "Couldn't read Time Machine's settings"
  [[ $OUT == *'"Destinations"'* && $OUT == *'"DestinationID"'* ]] || not_here "Time Machine has no backup disk"
  [[ $OUT == *NotEncrypted* ]] && failed "A backup disk isn't encrypted"
  passed "Yes"
}
