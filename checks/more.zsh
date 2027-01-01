# more.zsh: what the CIS list leaves out. Software, open ports, secrets, and backups.

# Tools from Homebrew can be changed by the person's own account, so they only
# ever run as that person, never with admin rights.
brew_tool() {  # NAME: sets VALUE to its path
  local dir
  for dir in /opt/homebrew/bin /usr/local/bin; do have_tool "$dir/$1" && { VALUE=$dir/$1; return 0 }; done
  return 1
}

check pending_updates "$UPD" critical everyone "Lucy" "No macOS update is waiting" \
  "Open System Settings → General → Software Update and install it. It needs a restart."
pending_updates() {
  # Reads the list macOS already keeps, so nothing goes over the network.
  local file=/Library/Preferences/com.apple.SoftwareUpdate.plist hold=${CFG[macos.stay_on]:-} n i name version when
  local -a due later
  system_pref com.apple.SoftwareUpdate LastFullSuccessfulDate || unknown "macOS hasn't checked for updates"
  local seen=${VALUE%% *}
  run /usr/bin/plutil -extract RecommendedUpdates raw -o - $file
  if [[ $OUT$ERR == *"No value at that key path"* ]]; then n=0
  else (( RC == 0 )) && [[ $OUT == <-> ]] || unknown "Couldn't read the list of updates"; n=$OUT; fi
  # An empty list only means something when macOS looked lately.
  if (( n == 0 )); then
    [[ $seen == [0-9](#c4)-[0-9](#c2)-[0-9](#c2) ]] && strftime -r -s when '%Y-%m-%d' $seen || unknown "The last check has no readable date"
    (( EPOCHSECONDS - when > $(limit update_days 30) * 86400 )) && unknown "None listed, but macOS last looked on $seen"
  fi
  for (( i = 0; i < n; i++ )); do
    run_ok /usr/bin/plutil -extract "RecommendedUpdates.$i.Display Name" raw -o - $file; name=$OUT
    run /usr/bin/plutil -extract "RecommendedUpdates.$i.Display Version" raw -o - $file; version=${OUT:-}
    # Only plain digits may reach the sum: zsh would run a command hidden in anything else.
    if [[ -n $hold && $name == *macOS* && ${version:-${name##* }} =~ '^([0-9]+)([.][0-9]+)*$' ]] && (( match[1] > hold )); then later+=("$name")
    else due+=("$name"); fi
  done
  (( ${#due} )) && failed "Waiting: ${(j:, :)due}"
  (( ${#later} )) && passed "None. ${(j:, :)later} is on hold, because your settings stay on macOS $hold"
  passed "None, as of $seen"
}

check admin_accounts "$ADM" important everyone "Lucy" "Only the right people are administrators" \
  "Open System Settings → Users & Groups and turn administrator rights on or off for the accounts named here. If they're right as they are, update the list in your settings."
admin_accounts() {
  # admins = signed-in, NAME, …   "signed-in" is whoever uses this Mac, so one file suits every Mac.
  local who; local -a extra all missing named=(${=${CFG[admins]:-}//,/ })
  run_ok /usr/bin/dscl . -read /Groups/admin GroupMembership
  [[ $OUT == GroupMembership:* ]] || unknown "Couldn't list the administrators"
  all=(${=OUT#GroupMembership:}); all=(${all:#root})
  # The group's list can leave people out, so ask about every account. Number 0 is root by another name.
  local uid list; local -a twins
  run_ok /usr/bin/dscl . -list /Users UniqueID
  [[ $NL$OUT$NL =~ "${NL}root +0$NL" ]] || unknown "Couldn't list the accounts"
  list=$OUT
  for who in ${(f)list}; do
    uid=${who##* } who=${who%% *}
    [[ $who == root ]] && continue
    [[ $uid == 0 ]] && twins+=("$who")
    (( ${all[(Ie)$who]} )) && continue
    run /usr/bin/dsmemberutil checkmembership -U "$who" -G admin
    case $OUT in
      *"is not a member"*) ;;
      *"is a member"*) all+=("$who") ;;
      *) unknown "macOS didn't say whether $who is an administrator" ;;
    esac
  done
  (( ${#twins} )) && failed "Has the same rights as root: ${(j:, :)twins}"
  (( ${#named} )) || unknown "Administrators are ${(j:, :)all}. Add the right ones to your settings so Lucy can compare"
  local -a ok=(${named:#signed-in})
  for who in $ok; do (( ${all[(Ie)$who]} )) || missing+=("$who"); done
  if (( ${named[(Ie)signed-in]} )); then
    [[ -n $LUCY_USER ]] || unknown "Nobody is signed in, so Lucy can't tell whose Mac this is"
    ok+=("$LUCY_USER")
  fi
  for who in $all; do (( ${ok[(Ie)$who]} )) || extra+=("$who"); done
  (( ${#extra} )) && failed "Not on your list: ${(j:, :)extra}${missing:+. Missing: ${(j:, :)missing}}"
  (( ${#missing} )) && failed "On your list, but not an administrator: ${(j:, :)missing}"
  passed "${(j:, :)all}"
}

SOFT="Security software and apps"
check security_software "$SOFT" critical everyone "Lucy" "Your security software is genuine and running" \
  "Open the app that's named here. If it won't start, tell whoever looks after security straight away."
security_software() {
  # software.NAME = /path/to/App.app | developer team ID | process name | launchd label (optional) | system extension (optional)
  local key name app team proc label ext line on; local -a f bad good
  for key in ${(ok)CFG[(I)software.*]}; do
    name=${key#software.}; name=${name//_/ }
    f=("${(@s:|:)CFG[$key]}"); f=("${(@)f## #}"); f=("${(@)f%% #}")
    app=${f[1]:-} team=${f[2]:-} proc=${f[3]:-} label=${f[4]:-} ext=${f[5]:-}
    [[ $app == /* && $team =~ '^[A-Z0-9]{10}$' && -n $proc ]] || unknown "The settings for $name aren't complete"
    run /bin/ls -d "$app"
    if (( RC )); then
      [[ $ERR == *"No such file"* ]] && { bad+=("$name isn't installed"); continue }
      unknown "Couldn't look for $name"
    fi
    # The requirement checks the seal and that this developer signed it, under Apple's authority.
    run /usr/bin/codesign --verify --strict=symlinks -R="anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$app"
    (( RC )) && { bad+=("$name isn't signed by its real maker"); continue }
    # Only a program inside the verified app counts, not anything that mentions the name.
    run /usr/sbin/lsof -nP -a -c "$proc" -d txt -Fn
    if [[ $NL$OUT != *"${NL}n$app/"* ]]; then
      (( RC == 0 )) || [[ -z $OUT$ERR ]] || unknown "Couldn't list running programs"
      is_admin || unknown "Without admin rights, Lucy can't tell whether $name is running"
      bad+=("$name isn't running"); continue
    fi
    if [[ -n $label ]]; then
      run /bin/launchctl print "system/$label"
      (( RC )) && { bad+=("$name's background service isn't loaded"); continue }
    fi
    # A program can be running while the part that filters or watches is switched off.
    if [[ -n $ext ]]; then
      run_ok /usr/bin/systemextensionsctl list
      [[ $OUT == *"extension(s)"* ]] || unknown "macOS gave no list of extensions"
      on=; for line in ${(f)OUT}; do [[ $line == *[[:space:]]"$team"[[:space:]]##"$ext ("*"[activated enabled]"* ]] && on=1; done
      [[ -n $on ]] || { bad+=("$name's system extension is off"); continue }
    fi
    good+=("$name")
  done
  (( ${#bad} )) && failed "${(j:, :)bad}"
  # Saying nothing isn't the same as having none.
  (( ${#good} )) || unknown "Your settings don't name any security software. Add yours, or skip this check with a reason"
  passed "${(j:, :)good}"
}
check app_signatures "$SOFT" important everyone "Lucy" "Your apps are genuine" \
  "Move the app to the Trash and download it again from its maker's website or the App Store."
app_signatures() {
  local app; local -a apps bad blind; local ok=",${${CFG[apps.allowed]:-}//, /,},"
  find_ok /Applications -maxdepth 2 -name '*.app' -prune
  local part=$RC
  apps=(${(f)OUT})
  (( ${#apps} )) || unknown "No apps were found in Applications"
  local -F began rested=0
  for app in $apps; do
    (( began = EPOCHREALTIME ))
    run /usr/sbin/spctl --assess --type execute "$app"
    # macOS does this work in a program of its own, at full speed whatever priority Lucy has.
    breathe $(( EPOCHREALTIME - began ))
    (( RC == 0 )) && continue
    # 3 is macOS's own "rejected". Anything else has to say what is wrong with the app.
    if (( RC != 3 )) && [[ $ERR != *(rejected|sealed\ resource|not\ signed|signature|bundle\ format|been\ modified)* ]]; then
      blind+=("${app:t:r} (${${ERR%%$NL*}##*: })"); continue
    fi
    [[ $ok == *",${app:t:r},"* ]] || bad+=("${app:t:r}")
  done
  (( ${#bad} )) && failed "Not approved by Apple, or changed since: ${(j:, :)bad}"
  (( ${#blind} )) && unknown "Couldn't check: ${(j:, :)blind}"
  (( part )) && unknown "Could only search part of Applications"
  passed "All ${#apps} are signed and approved by Apple"
}
check stray_apps "$SOFT" minor everyone "Lucy" "Apps live in the Applications folder" \
  "Move the app into Applications, or to the Trash if you don't need it."
stray_apps() {
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  local d; local -a bad
  for d in Desktop Downloads Documents; do
    find_ok "$LUCY_HOME/$d" -name '*.app' -type d -prune
    [[ -n $OUT ]] && bad+=(${(f)OUT})
  done
  (( ${#bad} )) && failed "Outside Applications: ${(j:, :)${(@)${(@)bad[1,5]}#$LUCY_HOME/}}"
  passed "None on the Desktop or in Downloads or Documents"
}
check homebrew_updates "$SOFT" minor installed "Lucy" "Homebrew tools are up to date" "In Terminal, run: brew upgrade"
homebrew_updates() {
  brew_tool brew || not_here "Homebrew isn't installed"
  local spare=/private/tmp; [[ -r $WORK/spare ]] && spare=$(<"$WORK/spare")
  # It starts in that folder, because its scripts also use the current one for scratch files.
  local -a brew=(/usr/bin/env HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 TMPDIR="$spare" HOMEBREW_TEMP="$spare" PATH=/usr/bin:/bin:/usr/sbin:/sbin
    /bin/sh -c 'cd "$1" && shift && exec "$@"' brew "$spare" "$VALUE")
  run_user_ok "$brew[@]" --version
  [[ $OUT == Homebrew* ]] || unknown "Homebrew gave an unexpected answer"
  run_user_ok "$brew[@]" outdated --quiet
  local -a old=(${(f)OUT})
  (( ${#old} )) && failed "${#old} out of date: ${(j:, :)${(@)old[1,8]}}"
  passed "Nothing out of date, as of Homebrew's last update"
}

NET="Network"
check open_ports "$NET" important everyone "Lucy" "No unexpected program accepts connections" \
  "If you don't use the program, quit it or turn off its remote access. If you do, add it to ports.allowed in your settings, with its maker."
open_ports() {
  # ports.allowed = program@maker:port, …   Both TCP and UDP. "*" allows any port for a program.
  # The maker is an Apple team ID, "apple", or the file's own fingerprint if nobody signed it.
  local line pid proc addr port; local -a bad allowed brief nearby; local -A MAKER
  run /usr/sbin/lsof -nP +c 0 -iTCP -sTCP:LISTEN -FcPn
  _ports_read || { is_admin && unknown "macOS listed no open ports at all" }
  run /usr/sbin/lsof -nP +c 0 -iUDP -FcPn
  _ports_read || { is_admin && unknown "macOS listed no UDP ports at all" }
  bad=(${(u)bad}) allowed=(${(u)allowed}) brief=(${(u)brief}) nearby=(${(u)nearby})
  (( ${#bad} )) && failed "Open to the network: ${(j:, :)bad}"
  is_admin || unknown "Without admin rights, only your own programs can be seen. None of those are open"
  local said="Nothing is open"
  (( ${#allowed} )) && said="Only what you allow: ${(j:, :)allowed}"
  (( ${#brief} )) && said+=". Also on short-lived ports: ${(j:, :)brief}"
  (( ${#nearby} )) && said+=". Also looking for devices nearby: ${(j:, :)nearby}"
  passed "$said"
}
_code_hash() {  # WHAT…: sets VALUE to the fingerprint inside its signature
  run /usr/bin/codesign -dv --verbose=3 "$@"
  [[ $NL$ERR$NL =~ "${NL}CDHash=([0-9a-f]+)$NL" ]] || return 1
  VALUE=${match[1]}
}
# maker_of PID: who made the program that is really running, in the same words as signer.
# A name is only a claim. codesign can't check the maker of a running program, so its file is
# checked, and the two have to carry the same fingerprint in case the file was swapped.
maker_of() {
  local pid=$1 file made hash arch
  (( ${+MAKER[$pid]} )) && { VALUE=$MAKER[$pid]; return 0 }
  MAKER[$pid]="" VALUE=
  run /usr/sbin/lsof -nP -a -p "$pid" -d txt -Fn
  file=${${(M)${(f)OUT}:#n/*}[1]:-}; file=${file#n}
  [[ -n $file ]] && signer "$file" || { VALUE=; return 0 }
  made=$VALUE
  if [[ $made == (signed|apple):* ]]; then
    run /usr/bin/codesign --verify "+$pid"
    (( RC == 0 )) && _code_hash "+$pid" || { MAKER[$pid]=swapped VALUE=swapped; return 0 }
    hash=$VALUE; made=swapped:$made
    for arch in "" arm64 x86_64; do
      _code_hash ${arch:+-a} $arch "$file" && [[ $VALUE == "$hash" ]] && { made=${made#swapped:}; break }
    done
  fi
  MAKER[$pid]=$made VALUE=$made
}
_port_allowed() {  # PROGRAM PORT MAKER: 0 when allowed. Otherwise WHY says what is wrong.
  local entry name maker port; WHY=
  for entry in ${(s:,:)${CFG[ports.allowed]:-}}; do
    entry=${${entry## #}%% #}; port=${entry##*:}; entry=${entry%:*}
    name=${entry%@*} maker=; [[ $entry == *@* ]] && maker=${entry##*@}
    [[ $name == "$1" && $port == ("$2"|\*) ]] || continue
    if [[ $3 == swapped* ]]; then WHY="its file was changed while it ran, so restart it"
    elif [[ -z $3 ]]; then WHY="its maker couldn't be read"
    elif [[ -z $maker ]]; then WHY="allowed by name only. Its maker is ${${3#signed:}%%:*}"
    elif [[ $3 == (signed:$maker:*|$maker:*|$maker) ]]; then return 0
    else WHY="not made by $maker"; fi
  done
  return 1
}
_ports_read() {
  local n=0 proc= proto= WHY=
  for line in ${(f)OUT}; do
    case $line in
      p*) pid=${line#p} ;;
      c*) proc=${line#c}; proc=${proc//\\x20/ } ;;
      P*) proto=${line#P} ;;
      n*) (( n++ ))
          addr=${line#n}
          [[ $addr == *"->"* ]] && continue
          [[ $addr == (127.*|\[::1\]*|localhost*|\[fe80:*%lo0\]*) ]] && continue
          port=${addr##*:}
          [[ $port == "*" ]] && continue
          [[ $port == <-> ]] || { bad+=("$proc ($proto)"); continue }
          # Short-lived UDP ports are how ordinary lookups work, not services.
          # They're listed, but don't fail, unless they belong to macOS itself.
          maker_of "$pid"
          if [[ $proto == UDP ]] && (( port >= 49152 )); then [[ $VALUE == apple:* ]] || brief+=("$proc (UDP $port)"); continue; fi
          # macOS's own name, time and address services. Handoff and AirDrop use a different port each time.
          # It has to be Apple's own copy.
          [[ $VALUE == apple:* && ( $proc == rapportd || $proto == UDP && $proc:$port == (mDNSResponder:5353|timed:123|configd:546|configd:68|launchd:137|launchd:138|netbiosd:137|netbiosd:138) ) ]] && continue
          # Browsers and developer tools find devices on the same network here. They're listed, but don't fail. One
          # that borrows macOS's own name does, and so does one whose file was swapped or can't be read.
          if [[ $proto:$port == UDP:5353 && $proc != mDNSResponder* && $VALUE != (|swapped*) ]]; then nearby+=("$proc (UDP 5353)"); continue; fi
          if _port_allowed "$proc" "$port" "$VALUE"; then allowed+=("$proc ($proto $port)")
          else bad+=("$proc ($proto $port)${WHY:+, $WHY}"); fi ;;
    esac
  done
  (( n > 0 ))
}
check web_proxy "$NET" critical everyone "Lucy" "Nothing is rerouting your web traffic" \
  "Open System Settings → Network → your connection → Details → Proxies. Turn off anything you didn't set up, and tell whoever looks after security."
web_proxy() {
  run_ok /usr/sbin/scutil --proxy
  [[ $OUT == *"<dictionary>"* ]] || unknown "Couldn't read the proxy settings"
  local line; local -a on
  for line in ${(f)OUT}; do [[ $line =~ '^ *(HTTP|HTTPS|SOCKS|ProxyAutoConfig)Enable : 1' ]] && on+=("${match[1]}"); done
  (( ${#on} == 0 )) && passed "No proxy is set"
  [[ ${CFG[proxy.expected]:-no} == yes ]] && passed "A proxy is set, as your settings expect"
  failed "A proxy is set (${(j:, :)on})"
}

SEC="Keys and secrets"
check loose_secrets "$SEC" important everyone "Lucy" "No passwords or keys are lying around in your folders" \
  "Move them into your password manager, then put the file in the Trash."
# code_folders: sets CODE to the folders that hold code, without the home folder in front
code_folders() {
  CODE=("${(@s:,:)${CFG[code_folders]:-~/Projects, ~/src, ~/code, ~/Developer, ~/repos}}")
  CODE=("${(@)CODE## #}"); CODE=("${(@)CODE%% #}"); CODE=("${(@)CODE#\~/}")
}
loose_secrets() {
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  local d; local -a hits looked CODE; code_folders
  for d in Desktop Downloads Documents "$CODE[@]"; do
    run /bin/ls -d "$LUCY_HOME/$d"
    (( RC )) && { [[ $ERR == *"No such file"* ]] && continue; unknown "Couldn't look in $d" }
    find_ok "$LUCY_HOME/$d" \( -name node_modules -o -name .venv -o -name .git -o -name '*.photoslibrary' \) -prune -false -o -type f \( \
      -iname '*client_secret*' -o -iname '*credential*' -o -iname '*backup*code*' -o -iname '*recovery*key*' -o -iname '*.pem' -o -iname '*.p12' \
      -o -iname '*.pfx' -o -iname '*.p8' -o -iname 'id_rsa*' -o -iname 'id_ed25519*' -o -iname .env -o -iname '.env.*' -o -iname '*secret*.json' \
      -o -iname 'oauth2*.txt' -o -iname '*service*account*.json' \)
    (( RC )) && [[ -z $OUT ]] && unknown "Could only search part of $d"
    [[ -n $OUT ]] && hits+=(${(f)OUT})
    looked+=("$d")
  done
  hits=(${(u)hits})
  # Names can be sensitive, so the report says how many and in which folder.
  (( ${#hits} )) && failed "${#hits} file(s) look like secrets, in: ${(j:, :)${(@u)${(@)hits#$LUCY_HOME/}%%/*}}"
  (( ${#looked} )) || unknown "None of your usual folders could be found"
  passed "None found by name in ${(j:, :)looked}"
}
check git_secrets "$SEC" important role:developer "Lucy" "No secrets are saved in your code's history" \
  "In Terminal, run gitleaks git on the project, then change any password or key it finds."
git_secrets() {
  local d repo part=0; local -a bad repos looked CODE; code_folders
  brew_tool gitleaks || unknown "gitleaks isn't installed, so the history can't be searched"
  local tool=$VALUE
  for d in "$CODE[@]"; do
    run /bin/ls -d "$LUCY_HOME/$d"
    (( RC )) && { [[ $ERR == *"No such file"* ]] && continue; unknown "Couldn't look in $d" }
    find_ok "$LUCY_HOME/$d" -maxdepth 3 -name .git -prune
    (( RC )) && part=1
    looked+=("$d") repos+=(${(f)OUT})
  done
  (( ${#looked} )) || not_here "None of these folders is there: ${(j:, :)CODE}. The setting code_folders names others"
  repos=(${(u)repos})
  for repo in $repos; do
    repo=${repo:h}
    run_user "$tool" git "$repo" --no-banner --redact --exit-code 3
    case $RC in 0) ;; 3) bad+=("${repo:t}") ;; *) unknown "The search stopped on ${repo:t}" ;; esac
  done
  (( ${#bad} )) && failed "Found in: ${(j:, :)bad}"
  (( part )) && unknown "Could only search part of ${(j:, :)looked}"
  (( ${#repos} )) || not_here "There are no code projects in ${(j:, :)looked}"
  passed "None in ${#repos} projects, in ${(j:, :)looked}"
}
check git_hook "$SEC" minor role:developer "Lucy" "New code is checked for secrets before it's saved" \
  "Set up the gitleaks pre-commit hook for all projects."
git_hook() {
  run_user /usr/bin/git config --global core.hooksPath
  (( RC == 1 )) && [[ -z $OUT ]] && failed "No hook is set for all projects"
  (( RC == 0 )) || unknown "Couldn't read git's settings"
  local dir=${OUT/#\~/$LUCY_HOME}
  [[ $dir == /* ]] || unknown "The hook folder isn't a full path"
  can_open "$dir/pre-commit" || failed "The hook file is missing"
  # The person chooses this path, so read it as them, and never without end.
  run_user_ok /usr/bin/head -c 200000 "$dir/pre-commit"
  [[ $OUT == *gitleaks* ]] || failed "The hook doesn't run gitleaks"
  run_ok /usr/bin/stat -f '%Lp' "$dir/pre-commit"
  [[ $OUT =~ '^[0-7]+$' ]] || unknown "Couldn't read the hook's permissions"
  (( 8#$OUT & 8#100 )) && passed "Yes"
  failed "The hook isn't allowed to run"
}
check private_folders "$SEC" important installed "Lucy" "Folders that hold keys are closed to others" \
  "In Terminal, run: chmod -R go-rwx on the folder named here."
private_folders() {
  # private_folders = ~/.ssh, ~/.aws
  local d n=0; local -a bad
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  for d in "${(@s:, :)${CFG[private_folders]:-~/.ssh, ~/.aws, ~/.gnupg, ~/.config/gcloud}}"; do
    d=${d/#\~/$LUCY_HOME}
    run /bin/ls -d "$d"
    (( RC )) && { [[ $ERR == *"No such file"* ]] && continue; unknown "Couldn't look at ${d:t}" }
    (( n++ ))
    # A public key is meant to be shared, and nobody can reach into a folder that is itself closed.
    run_ok /usr/bin/stat -f '%Lp' "$d"
    [[ $OUT =~ '^[0-7]+$' ]] || unknown "Couldn't read who can open ${d:t}"
    (( (8#$OUT & 8#077) == 0 )) && continue
    find_ok "$d" -type f ! -name '*.pub' ! -name 'known_hosts*' -perm +077
    [[ -n $OUT ]] && bad+=("${d:t}")
  done
  (( n )) || not_here "None of these folders are on this Mac"
  (( ${#bad} )) && failed "Others can read files in: ${(j:, :)bad}"
  passed "All $n are closed"
}

check recent_backup "$UPK" critical everyone "Lucy" "You have a recent backup" \
  "Plug in your backup disk, or open System Settings → General → Time Machine and set one up. If you back up another way, say so in your settings."
recent_backup() {
  local max=$(limit backup_days 14) file=/Library/Preferences/com.apple.TimeMachine.plist last=0 days when stamp
  [[ -n ${CFG[backup.other]:-} ]] && not_here "Your settings say you back up with ${CFG[backup.other]}. Lucy can't check that"
  can_open $file || failed "Time Machine has never been set up"
  run_ok /usr/bin/plutil -p $file
  [[ $OUT == *'"DestinationID"'* ]] || failed "Time Machine has no backup disk"
  local rest=${OUT#*SnapshotDates}
  [[ $rest == $OUT ]] && failed "No backup has finished yet"
  while [[ $rest =~ '([0-9]{4}-[0-9]{2}-[0-9]{2}) [0-9:]{8}' ]]; do
    strftime -r -s stamp '%Y-%m-%d' "${match[1]}" && (( stamp > last )) && { last=$stamp when=${match[1]} }
    rest=${rest[MEND+1,-1]}
  done
  (( last )) || unknown "Couldn't read when the last backup finished"
  days=$(( (EPOCHSECONDS - last) / 86400 ))
  (( days < -1 )) && unknown "The last backup is dated in the future"
  (( days <= max )) && passed "Last one on $when"
  failed "The last one was $days days ago"
}

check lucy_protected "$CORE" critical everyone "Lucy" "Lucy herself can't be changed by other programs" \
  "Install Lucy in a folder that only an administrator can change."
lucy_protected() {
  need_admin
  local d=$LUCY_DIR line n=0
  run_ok /usr/bin/find "$d" -exec /usr/bin/stat -f '%u|%Lp|%N' '{}' +
  while [[ $d != / ]]; do
    d=${d:h}; local all=$OUT
    run_ok /usr/bin/stat -f '%u|%Lp|%N' "$d"; OUT=$all$NL$OUT
  done
  for line in ${(f)OUT}; do
    (( n++ ))
    [[ $line == 0\|* ]] || failed "Another account owns ${${line##*/}:-part of her folder}"
    [[ $line =~ '^0[|]([0-7]+)[|]' ]] || unknown "Couldn't read who can change ${line##*/}"
    (( 8#${match[1]} & 8#022 )) && failed "Others can change ${${line##*/}:-the disk}"
  done
  (( n > 5 )) || unknown "Couldn't look at her own files"
  passed "Only an administrator can change her"
}
