#!/bin/zsh -f
# One good answer and one bad answer for every CIS check.
source "${0:A:h}/harness.zsh"

# try ID STATE TEXT [PATTERN CODE OUT ERR]… : fresh fakes, then the check
try() {
  local id=$1 state=$2 text=$3; shift 3
  reset; NOTE="$*"
  while (( $# )); do fake "$1" "${2:-0}" "${3:-}" "${4:-}"; shift $(( $# < 4 ? $# : 4 )); done
  expect "$id" "$state" "$text"
}
profile() { print -r -- "/usr/bin/osascript * $1 $2" }  # DOMAIN KEY

AC='#comment
dir:/var/audit
flags:lo,aa
expire-after:60d
'
SVC='	disabled services = {
		"com.apple.ftpd" => disabled
	}'
NOSVC='Could not find service "x" in domain for system'

# Audit log
A=(/bin/cat\ /etc/security/audit_control 0 "$AC" "")
NOAC=("/usr/bin/head -c 1 /etc/security/audit_control" 1 "" "head: /etc/security/audit_control: No such file or directory")
try audit_auditd_enabled pass On "/bin/launchctl print *" 0 loaded "" "/usr/sbin/audit -c" 0 AUC_AUDITING ""
try audit_auditd_enabled fail Off "/bin/launchctl print *" 113 "" "$NOSVC" "$NOAC[@]"
try audit_auditd_enabled fail recording "/bin/launchctl print *" 0 loaded "" "/usr/sbin/audit -c" 0 AUC_NOAUDIT ""
try audit_auditd_enabled unknown "" "/bin/launchctl print *" 1 "" oops
for id in ${(M)CHECK_IDS:#audit_*}; do [[ $id == audit_auditd_enabled ]] || try $id not_here "" "$NOAC[@]"; done
for id in ${(M)CHECK_IDS:#audit_*}; do [[ $id == audit_auditd_enabled ]] || try $id unknown "Not allowed" "/usr/bin/head -c 1 *" 1 "" "head: Operation not permitted"; done
for id good poor in owner '0|0|440' '501|0|440' group '0|0|440' '0|20|440' mode '0|0|400' '0|0|644'; do
  try audit_control_${id}_configure pass "" "/usr/bin/stat *" 0 "$good" ""
  try audit_control_${id}_configure fail "" "/usr/bin/stat *" 0 "$poor" ""
done
ACLBAD=$'-r--------+ 1 root wheel 5 Jan 1 1:00 x\n 0: user:alex allow read'
for id in audit_control_acls_configure audit_acls_files_configure audit_acls_folders_configure; do
  try $id pass "" "$A[@]" "/bin/ls *" 0 "drwx------ 2 root wheel 5 Jan 1 1:00 x" ""
  try $id fail "" "$A[@]" "/bin/ls *" 0 "$ACLBAD" ""
done
F=/usr/bin/find*; D='Directory|0|0|700|/var/audit'
for id good poor in \
  audit_files_owner_configure 'Regular File|0|0|440|/a' 'Regular File|501|0|440|/a' \
  audit_files_group_configure 'Regular File|0|0|440|/a' 'Regular File|0|20|440|/a' \
  audit_files_mode_configure 'Regular File|0|0|440|/a' 'Regular File|0|0|444|/a' ; do
  try $id pass "all 1" "$A[@]" "$F" 0 "$D$NL$good" ""
  try $id fail "1 of 2" "$A[@]" "$F" 0 "$D$NL$good$NL$poor" ""
done
for id poor in audit_folder_owner_configure '501|0|700' audit_folder_group_configure '0|20|700' audit_folders_mode_configure '0|0|755'; do
  try $id pass "" "$A[@]" "$F" 0 "$D" ""
  try $id fail "" "$A[@]" "$F" 0 "Directory|$poor|/var/audit" ""
done
try audit_retention_configure pass 60 "$A[@]"
try audit_retention_configure fail 7 "/bin/cat *" 0 "dir:/var/audit${NL}expire-after:7d" ""
try audit_retention_configure fail "in days" "/bin/cat *" 0 "dir:/var/audit${NL}expire-after:10M" ""

# Core protections
try system_settings_filevault_enforce pass On "/usr/bin/fdesetup status" 0 "FileVault is On." ""
try system_settings_filevault_enforce fail off "/usr/bin/fdesetup status" 0 "FileVault is Off." ""
try system_settings_filevault_enforce fail "isn't fully" "/usr/bin/fdesetup status" 0 "FileVault is On.${NL}Encryption in progress: Percent completed = 40" ""
try os_sip_enable pass "" "/usr/bin/csrutil status" 0 "System Integrity Protection status: enabled." ""
try os_sip_enable fail "" "/usr/bin/csrutil status" 0 "System Integrity Protection status: disabled." ""
# The old audit passed this one, because one line says "enabled".
try os_sip_enable fail "" "/usr/bin/csrutil status" 0 "System Integrity Protection status: unknown (Custom Configuration).${NL}${NL}Configuration:${NL}	Apple Internal: disabled${NL}	Kext Signing: enabled${NL}	Filesystem Protections: disabled" ""
try os_sip_enable fail "" "/usr/bin/csrutil status" 0 "System Integrity Protection status: enabled (Custom Configuration)." ""
try os_authenticated_root_enable pass "" /sbin/mount 0 "/dev/disk3s1s1 on / (apfs, sealed, local, read-only, journaled)" ""
try os_authenticated_root_enable fail "" /sbin/mount 0 "/dev/disk3s1s1 on / (apfs, local, journaled)${NL}/dev/x on /Volumes/sealed (apfs, sealed)" ""
try os_mobile_file_integrity_enable pass "" "/usr/sbin/nvram -p" 0 "boot-volume${TAB}x" ""
for v in 0x1 01 2 true "0 amfi=0x80" "0 cs_enforcement_disable=1"; do try os_mobile_file_integrity_enable fail "" "/usr/sbin/nvram -p" 0 "boot-args${TAB}amfi_get_out_of_my_way=$v" ""; done
for v in 0 "0 -v"; do try os_mobile_file_integrity_enable pass "" "/usr/sbin/nvram -p" 0 "boot-args${TAB}amfi_get_out_of_my_way=$v" ""; done
try os_mobile_file_integrity_enable fail "" "/usr/sbin/nvram -p" 0 "boot-args${TAB}-v amfi_get_out_of_my_way=1" ""
try os_gatekeeper_enable pass "" "/usr/sbin/spctl --status" 0 "assessments enabled" ""
try os_gatekeeper_enable fail "" "/usr/sbin/spctl --status" 1 "assessments disabled" ""
try os_anti_virus_installed pass "" "/bin/cat */xprotect-status" 0 "XProtect launch scans: enabled${NL}XProtect background scans: enabled" ""
try os_anti_virus_installed fail "" "/bin/cat */xprotect-status" 0 "XProtect launch scans: enabled${NL}XProtect background scans: disabled" ""
try system_settings_firewall_enable pass "" "$FW --getglobalstate" 0 "Firewall is enabled. (State = 1)" ""
try system_settings_firewall_enable fail "" "$FW --getglobalstate" 0 "Firewall is disabled. (State = 0)" ""
try system_settings_firewall_stealth_mode_enable pass "" "$FW --getstealthmode" 0 "Firewall stealth mode is on" ""
try system_settings_firewall_stealth_mode_enable fail "" "$FW --getstealthmode" 0 "Firewall stealth mode is off" ""
DL='/dev/disk3 (synthesized):
   #:                       TYPE NAME                    SIZE       IDENTIFIER
   1:                APFS Volume Macintosh HD            12.1 GB    disk3s1
   2:                APFS Volume Preboot                 6 GB       disk3s2'
VI() { print -r -- "   Device Identifier:         x${NL}   Volume Name:               $1${NL}   FileVault:                 $2" }
for id which in os_internal_apfs_volumes_encrypted internal os_external_apfs_hfs_volumes_encrypted external; do
  L=("/usr/sbin/diskutil list*" 0 "$DL" "" "/usr/sbin/diskutil info disk3s2" 0 "$(VI Preboot No)" "")
  try $id pass "" "$L[@]" "/usr/sbin/diskutil info disk3s1" 0 "$(VI "Macintosh HD" Yes)" ""
  try $id fail "Macintosh HD" "$L[@]" "/usr/sbin/diskutil info disk3s1" 0 "$(VI "Macintosh HD" No)" ""
  try $id unknown "" "$L[@]" "/usr/sbin/diskutil info disk3s1" 0 "   Volume Name:               Macintosh HD" ""
done
try os_external_apfs_hfs_volumes_encrypted not_here "" "/usr/sbin/diskutil list" 0 "$DL" "" "/usr/sbin/diskutil list external" 0 "" ""
S=/System/Volumes/Data/System
try os_world_writable_system_folder_configure pass "" "$F" 0 "$S" ""
try os_world_writable_system_folder_configure pass "" "$F" 0 "$S$NL$S/x/locks" ""
try os_world_writable_system_folder_configure fail "/x" "$F" 0 "$S$NL$S/x" ""
try os_system_wide_applications_configure pass "" "$F" 0 /Applications ""
try os_system_wide_applications_configure fail "Bad.app" "$F" 0 "/Applications$NL/Applications/Bad.app" ""

# Updates
SU=/Library/Preferences/com.apple.SoftwareUpdate
strftime -s NOW '%Y-%m-%d 08:00:00 +0000' $(( EPOCHSECONDS - 86400 ))
try system_settings_softwareupdate_current pass "" "/usr/bin/defaults read $SU LastFullSuccessfulDate" 0 "$NOW" ""
try system_settings_softwareupdate_current fail "days ago" "/usr/bin/defaults read $SU LastFullSuccessfulDate" 0 "2025-01-01 08:00:00 +0000" ""
try system_settings_softwareupdate_current unknown future "/usr/bin/defaults read $SU LastFullSuccessfulDate" 0 "2099-01-01 08:00:00 +0000" ""

# switches ID GOOD POOR PATTERN: on, off, and enforced or relaxed by a profile
switches() {
  local id=$1 good=$2 poor=$3 pattern=$4 domain=$5
  try $id pass "" "$pattern" 0 "$good" ""
  try $id fail "" "$pattern" 0 "$poor" ""
  try $id pass "enforced by a profile" "/usr/bin/osascript *$domain" 0 "managed:$6" ""
  try $id fail "" "$pattern" 0 "$poor" "" "/usr/bin/osascript *$domain" 0 "managed:$7" ""
  # Set by hand, but the settings ask for a profile.
  reset; fake "$pattern" 0 "$good"; CFG[require_profiles]=yes; NOTE="$id needs a profile"; expect $id fail "no company profile"
}
R="/usr/bin/defaults read"
switches system_settings_software_update_download_enforce 1 0 "$R $SU AutomaticDownload" AutomaticDownload true false
switches system_settings_install_macos_updates_enforce 1 0 "$R $SU AutomaticallyInstallMacOSUpdates" AutomaticallyInstallMacOSUpdates true false
switches os_software_update_app_update_enforce 1 0 "$R /Library/Preferences/com.apple.commerce AutoUpdate" AutomaticallyInstallAppUpdates true false
switches system_settings_critical_update_install_enforce 1 0 "$R $SU CriticalUpdateInstall" CriticalUpdateInstall true false
switches os_config_data_install_enforce 1 0 "$R $SU ConfigDataInstall" ConfigDataInstall true false
try os_software_update_deferral pass "" 
try os_software_update_deferral pass "7 days" "/usr/bin/osascript *enforcedSoftwareUpdateDelay" 0 managed:7 ""
try os_software_update_deferral fail "90 days" "/usr/bin/osascript *enforcedSoftwareUpdateDelay" 0 managed:90 ""

# Signing in and locking
LW=/Library/Preferences/com.apple.loginwindow
try system_settings_automatic_login_disable pass ""
try system_settings_automatic_login_disable fail "" "$R $LW autoLoginUser" 0 alex ""
# macOS 27 says it in other words when nobody ever set something. Any other trouble is still "couldn't check".
for said in "Error: Could not find key 'x' in domain 'y'." "Error: Domain 'y' not found."; do
  D=("/usr/bin/defaults *" 1 "" "$said")
  for id in system_settings_automatic_login_disable system_settings_hot_corners_secure system_settings_password_hints_disable \
    system_settings_bluetooth_sharing_disable os_airdrop_disable; do
    reset; run_check $id; was="$STATE $VALUE"
    reset; fake "$D[@]"; run_check $id; [[ "$STATE $VALUE" == "$was" && $STATE != unknown ]] && ok || bad "$id on macOS 27: $STATE $VALUE, not $was"
  done
done
for said in "" "Error: Could not read domain 'y'." "x not found" "Could not find key"; do
  try system_settings_automatic_login_disable unknown "Couldn't read" "/usr/bin/defaults *" 1 "" "$said"
done
SL="/usr/sbin/sysadminctl -screenLock status"
for id in system_settings_screensaver_password_enforce system_settings_screensaver_ask_for_password_delay_enforce; do
  try $id pass "" "$SL" 0 "" "sysadminctl[1:2] screenLock delay is immediate"
  try $id fail "" "$SL" 0 "" "sysadminctl[1:2] screenLock is off"
done
try system_settings_screensaver_ask_for_password_delay_enforce pass "" "$SL" 0 "" "screenLock delay is 5 seconds"
try system_settings_screensaver_ask_for_password_delay_enforce fail 300 "$SL" 0 "" "screenLock delay is 300 seconds"
I="/usr/bin/defaults -currentHost read com.apple.screensaver idleTime"
try system_settings_screensaver_timeout_enforce pass 10 "$I" 0 600 ""
try system_settings_screensaver_timeout_enforce fail 20 "$I" 0 1200 ""
try system_settings_screensaver_timeout_enforce fail never "$I" 0 0 ""
try system_settings_screensaver_timeout_enforce fail "Never set"
try system_settings_screensaver_timeout_enforce pass 5 "/usr/bin/osascript *idleTime" 0 managed:300 ""
try system_settings_hot_corners_secure pass "" "$R com.apple.dock wvous-bl-corner" 0 13 ""
try system_settings_hot_corners_secure fail "" "$R com.apple.dock wvous-br-corner" 0 6 ""
RU() { print -r -- "<?xml version=\"1.0\"?>$NL<plist version=\"1.0\">$NL<dict>$NL<key>class</key>$NL<string>rule</string>$NL<key>rule</key>$NL<array>$NL<string>$1</string>$NL</array>$NL</dict>$NL</plist>" }
Q="/usr/bin/security -q authorizationdb read"
try os_unlock_active_user_session_disable pass "" "$Q system.login.screensaver" 0 "$(RU authenticate-session-owner)" ""
try os_unlock_active_user_session_disable fail "" "$Q system.login.screensaver" 0 "$(RU use-login-window-ui)" "" "$Q use-login-window-ui" 0 "$(RU authenticate-session-owner-or-admin)" ""
try os_unlock_active_user_session_disable pass "" "$Q system.login.screensaver" 0 "$(RU psso)" "" "$Q psso" 0 "$(RU authenticate-session-owner)" ""
G="/usr/sbin/sysadminctl -guestAccount status"
try system_settings_guest_account_disable pass "" "$G" 0 "" "sysadminctl[1:2] Guest account disabled."
try system_settings_guest_account_disable fail "" "$G" 0 "" "sysadminctl[1:2] Guest account enabled."
try os_guest_folder_removed pass "" "/bin/ls /Users/" 0 "Shared${NL}Guesthouse" ""
try os_guest_folder_removed fail "" "/bin/ls /Users/" 0 "Guest${NL}Shared" ""
DR="/usr/bin/dscl /Local/Default read /Users/root *"
try os_root_disable pass "" "$DR" 0 "No such key: AuthenticationAuthority" ""
try os_root_disable pass "" "$DR" 0 "AuthenticationAuthority: ;DisabledUser;;ShadowHash;" ""
try os_root_disable fail "" "$DR" 0 "AuthenticationAuthority: ;ShadowHash;HASHLIST:<SALTED>" ""
DU=("/usr/bin/dscl . -list /Users" 0 "alex${NL}root" "")
try os_password_hint_remove pass "" "$DU[@]" "/usr/bin/dscl . -list /Users hint" 0 "" ""
try os_password_hint_remove fail 1 "$DU[@]" "/usr/bin/dscl . -list /Users hint" 0 "alex     my cat" ""
switches system_settings_password_hints_disable 0 3 "$R $LW RetriesUntilHint" RetriesUntilHint 0 3
switches system_settings_loginwindow_prompt_username_password_enforce 1 0 "$R $LW SHOWFULLNAME" SHOWFULLNAME true false
try system_settings_loginwindow_loginwindowtext_enable pass "" "$R $LW LoginwindowText" 0 "Call me" ""
try system_settings_loginwindow_loginwindowtext_enable fail ""
U=/System/Volumes/Data/Users
try os_home_folders_secure pass "All 1" "$F" 0 "755|$U${NL}1777|$U/Shared${NL}700|$U/alex" ""
try os_home_folders_secure fail alex "$F" 0 "755|$U${NL}755|$U/alex" ""

# Password rules
PO=/usr/bin/pwpolicy*
pol() { print -r -- "Getting global account policies$NL<?xml version=\"1.0\"?><plist><dict><key>policyParameters</key><dict>$NL<key>$1</key>$NL<integer>$2</integer></dict></dict></plist>" }
for id key good poor in \
  pwpolicy_account_lockout_enforce policyAttributeMaximumFailedAuthentications 5 10 \
  pwpolicy_account_lockout_timeout_enforce autoEnableInSeconds 900 60 \
  pwpolicy_history_enforce policyAttributePasswordHistoryDepth 24 3 \
  pwpolicy_max_lifetime_enforce policyAttributeExpiresEveryNDays 365 900; do
  try $id pass "" "$PO" 0 "$(pol $key $good)" ""
  try $id fail "" "$PO" 0 "$(pol $key $poor)" ""
  try $id fail "No rule" "$PO" 0 "Getting global account policies" ""
done
try pwpolicy_minimum_length_enforce pass 16 "$PO" 0 "<plist>policyAttributePassword matches '.{4,}+'${NL}policyAttributePassword matches '.{16,}+'</plist>" ""
# This is what macOS ships with.
try pwpolicy_minimum_length_enforce fail "Only 4" "$PO" 0 "<plist>policyAttributePassword matches '^\$|.{4,}+'</plist>" ""

# Administrator rights
sv() { print -r -- "Sudo version 1.9.17p2${NL}$3${NL}Authentication timestamp timeout: $1 minutes${NL}Type of authentication timestamp record: $2" }
V="/bin/cat $WORK/sudo-settings"; LOGYES="Log when a command is allowed by sudoers"
try os_sudo_timeout_configure pass "" "$V" 0 "$(sv 0.0 tty)" ""
try os_sudo_timeout_configure fail 5 "$V" 0 "$(sv 5.0 tty)" ""
try os_sudo_timeout_configure fail 0 "$V" 0 "$(sv 0.5 tty)" ""
try os_sudo_timeout_configure fail never "$V" 0 "$(sv -1.0 tty)" ""
try os_sudoers_timestamp_type_configure pass "" "$V" 0 "$(sv 0.0 tty)" ""
try os_sudoers_timestamp_type_configure fail global "$V" 0 "$(sv 0.0 global)" ""
try os_sudo_log_enforce pass "" "$V" 0 "$(sv 0.0 tty "$LOGYES")" ""
try os_sudo_log_enforce fail "" "$V" 0 "$(sv 0.0 tty)" ""
adb() { print -r -- "<plist><dict><key>authenticate-user</key><true/><key>group</key><string>$2</string><key>session-owner</key><false/><key>shared</key><$1/></dict></plist>" }
try system_settings_system_wide_preferences_configure pass "8" "$Q *" 0 "$(adb false admin)" ""
try system_settings_system_wide_preferences_configure fail network "$Q *" 0 "$(adb false admin)" "" "$Q system.preferences.network" 0 "$(adb true admin)" ""
try system_settings_system_wide_preferences_configure fail general "$Q *" 0 "$(adb false admin)" "" "$Q system.preferences" 0 "$(adb false staff)" ""

# Sharing
PD="/bin/launchctl print-disabled system"
for id label in system_settings_ssh_disable com.openssh.sshd system_settings_screen_sharing_disable com.apple.screensharing \
  system_settings_smbd_disable com.apple.smbd system_settings_rae_disable com.apple.AEServer os_httpd_disable org.apache.httpd; do
  try $id pass "" "$PD" 0 "$SVC" "" "/bin/launchctl print system/$label" 113 "" "$NOSVC"
  try $id fail "is on" "$PD" 0 "$SVC" "" "/bin/launchctl print system/$label" 0 "$label = {" ""
  try $id fail "set to start" "$PD" 0 "$SVC$NL\"$label\" => enabled" "" "/bin/launchctl print system/$label" 113 "" "$NOSVC"
  try $id unknown "" "$PD" 0 "$SVC" "" "/bin/launchctl print system/$label" 1 "" "timed out"
done
try os_nfsd_disable pass "" "/sbin/nfsd status" 1 "nfsd service is disabled${NL}nfsd is not running" ""
try os_nfsd_disable fail "" "/sbin/nfsd status" 0 "nfsd service is enabled${NL}nfsd is running (pid 9)" ""
MD="/usr/libexec/mdmclient QuerySecurityInfo"
try system_settings_remote_management_disable pass "" "$MD" 0 "RemoteDesktopEnabled = 0;" ""
try system_settings_remote_management_disable fail "" "$MD" 0 "RemoteDesktopEnabled = 1;" ""
try system_settings_printer_sharing_disable pass "" /usr/sbin/cupsctl 0 "_share_printers=0" ""
try system_settings_printer_sharing_disable fail "" /usr/sbin/cupsctl 0 "_share_printers=1" ""
NT="/usr/bin/plutil -extract NAT.Enabled *"
try system_settings_internet_sharing_disable pass "" "$NT" 0 0 ""
try system_settings_internet_sharing_disable fail "" "$NT" 0 1 ""
try system_settings_internet_sharing_disable pass Never "/usr/bin/head *" 1 "" "head: No such file or directory"
H="/usr/bin/defaults -currentHost read"
switches system_settings_bluetooth_sharing_disable 0 1 "$H com.apple.Bluetooth PrefKeyServicesEnabled" PrefKeyServicesEnabled false true
GS="/usr/sbin/sysadminctl -smbGuestAccess status"
try system_settings_guest_access_smb_disable pass "" "$GS" 0 "" "SMB guest access disabled."
try system_settings_guest_access_smb_disable fail "" "$GS" 0 "" "SMB guest access enabled."
try os_airdrop_disable pass profile "/usr/bin/osascript *allowAirDrop" 0 managed:false ""
try os_airdrop_disable pass "" "$R com.apple.NetworkBrowser DisableAirDrop" 0 1 ""
try os_airdrop_disable fail Everyone "$R com.apple.sharingd DiscoverableMode" 0 Everyone ""
try system_settings_airplay_receiver_disable pass "" "$H com.apple.controlcenter AirplayReceiverEnabled" 0 0 ""
try system_settings_airplay_receiver_disable fail "" "$H com.apple.controlcenter AirplayReceiverEnabled" 0 1 ""
try system_settings_airplay_receiver_disable fail ""

# Safari
X="/usr/bin/plutil -extract"
NOKEY="Could not extract value, error: No value at that key path or invalid key path: x"
for id key good poor unset in \
  os_safari_open_safe_downloads_disable AutoOpenSafeDownloads false true fail \
  os_safari_warn_fraudulent_website_enable WarnAboutFraudulentWebsites true false pass \
  os_safari_prevent_cross-site_tracking_enable storageBlockingPolicy 1 0 pass \
  os_safari_advertising_privacy_protection_enable privateClickMeasurementEnabled true false pass \
  os_safari_show_full_website_address_enable ShowFullURLInSmartSearchField true false fail \
  os_safari_show_status_bar_enabled ShowOverlayStatusBar true false fail; do
  try $id pass "" "$X *$key raw*" 0 $good ""
  try $id fail "" "$X *$key raw*" 0 $poor ""
  try $id $unset "" "$X *$key raw*" 1 "$NOKEY" ""
  try $id unknown "Not allowed" "/usr/bin/head *" 1 "" "head: Operation not permitted"
  try $id not_here "" "/usr/bin/head *" 1 "" "head: No such file or directory"
done

# Privacy
for id key in os_writing_tools_disable allowWritingTools os_mail_summary_disable allowMailSummary os_notes_transcription_disable allowNotesTranscription \
  os_notes_transcription_summary_disable allowNotesTranscriptionSummary system_settings_external_intelligence_disable allowExternalIntelligenceIntegrations \
  system_settings_external_intelligence_sign_in_disable allowExternalIntelligenceIntegrationsSignIn; do
  try $id pass Blocked "/usr/bin/osascript *$key" 0 managed:false ""
  try $id fail "Allowed by" "/usr/bin/osascript *$key" 0 managed:true ""
  try $id fail "Nothing on this Mac"
done
try os_on_device_dictation_enforce pass "" "/usr/bin/osascript *" 0 managed:true ""
try os_on_device_dictation_enforce fail ""
AS=com.apple.assistant.support
try system_settings_siri_disable pass profile "/usr/bin/osascript *allowAssistant" 0 managed:false ""
try system_settings_siri_disable pass ""
try system_settings_siri_disable fail "" "$R $AS Assistant Enabled" 0 1 ""
CR="/Library/Application Support/CrashReporter/DiagnosticMessagesHistory"
switches system_settings_diagnostics_reports_disable 0 1 "$R $CR AutoSubmit" "AutoSubmit" false true
switches system_settings_improve_siri_dictation_disable 2 1 "$R $AS Siri Data Sharing Opt-In Status" "Opt-In Status" 2 1
switches system_settings_improve_assistive_voice_disable 0 1 "$R com.apple.Accessibility AXSAudioDonationSiriImprovementEnabled" ImprovementEnabled false true
switches system_settings_improve_search_disable 2 1 "$R $AS Search Queries Data Sharing Status" "Sharing Status" 2 1
switches system_settings_personalized_advertising_disable 0 1 "$R com.apple.AdLib allowApplePersonalizedAdvertising" allowApplePersonalizedAdvertising false true
switches system_settings_location_services_menu_enforce 1 0 "$R /Library/Preferences/com.apple.locationmenu ShowSystemServices" ShowSystemServices true false
switches os_terminal_secure_keyboard_enable 1 0 "$R com.apple.Terminal SecureKeyboardEntry" SecureKeyboardEntry true false

# Clock, sleep and backups
try os_time_server_enabled pass "" "/bin/launchctl print system/com.apple.timed" 0 "com.apple.timed = {" ""
try os_time_server_enabled fail "" "/bin/launchctl print system/com.apple.timed" 113 "" "$NOSVC"
SS=/usr/sbin/systemsetup
try system_settings_time_server_enforce pass "" "$SS *" 0 "Network Time: On" ""
try system_settings_time_server_enforce fail "" "$SS *" 0 "Network Time: Off" ""
try system_settings_time_server_configure pass "" "$SS *" 0 "Network Time Server: time.apple.com" ""
try system_settings_time_server_configure fail evil "$SS *" 0 "Network Time Server: time.evil.example" ""
PM="/usr/bin/pmset -g custom"
for id key in os_power_nap_disable powernap system_settings_wake_network_access_disable womp; do
  try $id pass "" "$PM" 0 "Battery Power:$NL $key   0${NL}AC Power:$NL $key   0" ""
  try $id fail "" "$PM" 0 "Battery Power:$NL $key   0${NL}AC Power:$NL $key   1" ""
  try $id not_here "" "$PM" 0 "AC Power:$NL sleep  1" ""
done
IL="* file /var/log/install.log mode=0640 format=bsd rotate=utc compress"
try os_install_log_retention_configure pass "" "/usr/bin/grep *" 0 "$IL file_max=5M ttl=365" ""
try os_install_log_retention_configure fail only "/usr/bin/grep *" 0 "$IL ttl=30" ""
try os_install_log_retention_configure fail "No keep" "/usr/bin/grep *" 0 "$IL file_max=50M size_only" ""
try os_install_log_retention_configure fail size "/usr/bin/grep *" 0 "$IL ttl=365 all_max=100M" ""
try os_install_log_retention_configure fail "More than one" "/usr/bin/grep *" 0 "$IL ttl=365$NL$IL ttl=365" ""
TM=$'{\n  "Destinations" => [\n    0 => {\n      "DestinationID" => "X"\n'
try system_settings_time_machine_encrypted_configure pass "" "/usr/bin/plutil -p *" 0 "$TM\"LastKnownEncryptionState\" => \"Encrypted\"" ""
try system_settings_time_machine_encrypted_configure fail "" "/usr/bin/plutil -p *" 0 "$TM\"LastKnownEncryptionState\" => \"NotEncrypted\"" ""
try system_settings_time_machine_encrypted_configure not_here "" "/usr/bin/plutil -p *" 0 $'{\n  "AutoBackup" => 1\n}' ""

# Nothing ships without a proven pass and a proven failure.
LIST=(${${(f)"$(grep -v '^#' $LUCY_DIR/tests/cis-level-1.txt)"}%%$TAB*})
(( ${#LIST} == 97 )) && ok || bad "the CIS list has ${#LIST} rules, not 97"
# ---------- Enforced by a profile, and other answers a Mac rarely gives ----------
# locked ID DOMAIN KEY VALUE: a profile that sets the safe value is enough by itself
locked() {  # … [PATTERN CODE OUT ERR]: what the Mac itself says, where the check asks that first
  reset; MISSING=(); fake '/usr/bin/*' 0 ''; fake '/usr/sbin/*' 0 ''; fake '/usr/bin/osascript *' 0 'not managed'
  (( $# > 4 )) && fake "$5" "$6" "${7:-}" "${8:-}"
  fake "/usr/bin/osascript * $2 $3" 0 "managed:$4"; NOTE="a profile sets $3"; expect $1 pass "enforced by a profile"
}
locked system_settings_filevault_enforce com.apple.MCX dontAllowFDEDisable 1 "/usr/bin/fdesetup status" 0 "FileVault is On."
locked os_gatekeeper_enable com.apple.systempolicy.control EnableAssessment 1 "/usr/sbin/spctl --status" 0 "assessments enabled"
locked system_settings_firewall_enable com.apple.security.firewall EnableFirewall 1 "$FW --getglobalstate" 0 "Firewall is enabled. (State = 1)"
locked system_settings_firewall_stealth_mode_enable com.apple.security.firewall EnableStealthMode 1 "$FW --getstealthmode" 0 "Firewall stealth mode is on"
locked system_settings_automatic_login_disable com.apple.loginwindow com.apple.login.mcx.DisableAutoLoginClient 1
locked system_settings_screensaver_password_enforce com.apple.screensaver askForPassword 1 "$SL" 0 "" "screenLock delay is immediate"
locked system_settings_screensaver_ask_for_password_delay_enforce com.apple.screensaver askForPasswordDelay 5 "$SL" 0 "" "screenLock delay is 5 seconds"
locked system_settings_guest_account_disable com.apple.MCX DisableGuestAccount 1
locked system_settings_internet_sharing_disable com.apple.MCX forceInternetSharingOff 1
locked system_settings_airplay_receiver_disable com.apple.applicationaccess allowAirPlayIncomingRequests 0
locked system_settings_diagnostics_reports_disable com.apple.applicationaccess allowDiagnosticSubmission 0
locked os_safari_open_safe_downloads_disable com.apple.Safari AutoOpenSafeDownloads 0
locked system_settings_time_server_enforce com.apple.timed TMAutomaticTimeOnlyEnabled 1
try audit_auditd_enabled fail Off "/bin/launchctl print *" 113 "" "$NOSVC"
try audit_retention_configure fail "No keep-for time" "/bin/cat *" 0 "dir:/var/audit" ""
try system_settings_loginwindow_loginwindowtext_enable fail "empty" "/usr/bin/defaults read *LoginwindowText" 0 "  " ""
try pwpolicy_minimum_length_enforce fail "No rule" "/usr/bin/pwpolicy *" 0 "Getting global account policies" ""
try os_nfsd_disable fail "set to start" "/sbin/nfsd status" 1 "nfsd service is enabled${NL}nfsd is not running" ""
try system_settings_internet_sharing_disable pass "Never" "/usr/bin/plutil *" 1 "Could not extract value, error: No value at that key path or invalid key path: NAT.Enabled" ""
try os_airdrop_disable fail Available

for id in $LIST; do
  (( ${+CHECK_TITLE[$id]} )) && ok || bad "$id has no check"
  for s in pass fail; do (( ${+COVER[$id:$s]} )) && ok || bad "$id has no $s test"; done
done
finish
