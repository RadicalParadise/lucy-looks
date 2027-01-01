# watch.zsh: places malware uses to stay on a Mac.
#
# Each check fingerprints one kind of thing and compares it with what a person
# approved. New or altered things stay flagged until somebody approves them.
# Contents are never stored, only a name and a fingerprint.

typeset -ga SEEN
WATCH="Changes since you last approved"
WATCHFIX="If you recognise the change, run: lucy-audit approve. If you don't, or something that protects you is missing, leave it alone and ask for help."

saw() {  # NAME FINGERPRINT
  local print_=$2 all
  # Long ones would be cut short, and a change past the cut would go unseen.
  if (( ${#print_} > 800 )); then
    all=$(print -rn -- "$print_" | /usr/bin/shasum -a 256) && [[ $all == [0-9a-f](#c64)\ * ]] || unknown "Couldn't fingerprint $1"
    print_="${print_[1,700]}… | all of it ${all%% *}"
  fi
  SEEN+=("$(clean "${1//[$'\n\r\t']/?}")$TAB$(clean "$print_")")
}

sha() {  # FILE: sets VALUE
  run /usr/bin/shasum -a 256 "$1"
  (( RC == 0 )) && [[ $OUT =~ '^\\?([0-9a-f]{64}) ' ]] || return 1
  VALUE=${match[1]}
}
no_print() {  # NAME: ends the check after sha or signer couldn't read it
  [[ $ERR == *"ermission denied"* ]] && ! is_admin && unknown "Needs admin rights to read $1"
  unknown "Couldn't fingerprint $1"
}
# signer PROGRAM: who made it. A signed program keeps its fingerprint when it
# updates itself. Anything unsigned is fingerprinted by its contents.
signer() {
  local id= team=
  run /usr/bin/codesign --verify -R="anchor apple generic" "$1"
  if (( RC == 0 )); then
    run /usr/bin/codesign -dv --verbose=2 "$1"
    [[ $NL$ERR$NL =~ "${NL}Identifier=([^$NL]+)$NL" ]] && id=${match[1]}
    [[ $NL$ERR$NL =~ "${NL}TeamIdentifier=([A-Z0-9]{10})$NL" ]] && team=${match[1]}
    [[ -n $id && -n $team ]] && { VALUE="signed:$team:$id"; return 0 }
    run /usr/bin/codesign --verify -R="anchor apple" "$1"
    [[ -n $id && $RC == 0 ]] && { VALUE="apple:$id"; return 0 }
  fi
  sha "$1"
}
saw_file() {  # LABEL FILE: a missing file is nothing to report, an unreadable one ends the check
  can_open "$2" || return 0
  sha "$2" || no_print "$1"
  saw "$1" "$VALUE"
}
saw_listed() {  # FILE: it was in a listing, so it counts even when it can't be opened
  run /usr/bin/head -c 1 "$1"
  if (( RC == 0 )); then sha "$1" || no_print "$1"; saw "$1" "$VALUE"
  elif [[ $ERR == *("No such file"|"Is a directory")* ]]; then saw "$1" "not a file"
  else unknown "Not allowed to read $1"; fi
}
list_dir() {  # [-L] DIR FIND-ARGS…: sets OUT, 1 when the folder doesn't exist
  local how=; [[ $1 == -L ]] && { how=-L; shift }
  run /bin/ls -d "$1"
  (( RC )) && { [[ $ERR == *"No such file"* ]] && return 1; unknown "Couldn't look in $1" }
  find_ok ${how:+-L} "$@"
  (( RC )) && unknown "Could only search part of $1"
  return 0
}
here() { print -r -- "${1/#$LUCY_HOME/~}" }

# from_guard FINGERPRINT: was it made by a maker of the security software in the settings?
from_guard() {
  local key team
  for key in ${(k)CFG[(I)software.*]}; do
    team=${${${"${(@s:|:)CFG[$key]}"}[2]:-}// /}
    [[ $team =~ '^[A-Z0-9]{10}$' && " ${1//[:|]/ } " == *" $team "* ]] && return 0
  done
  return 1
}

# When Lucy starts to record more about something, its number here goes up. She then asks you to look
# again, so an upgrade isn't reported as a change to your Mac.
typeset -gA SHAPE=(watch_background 2 watch_certificates 2)
# shape_of FILE: the number its first line carries. A list without one is from before there were numbers.
shape_of() { local first=; IFS= read -r first <"$1"; [[ $first == '#shape '<-> ]] && VALUE=${first#\#shape } || VALUE=1 }

# compare ID NOUN [all]: ends the check by comparing SEEN with the approved list.
# Something that disappears is usually good news here. It isn't when it protected you, so
# security software and Lucy's own schedule always have to stay, and with "all" everything does.
compare() {
  local id=$1 noun=$2 keep=${3:-} line name was is file=$STORE/approved/$1
  local -A old now; local -a new changed gone lost
  # The runner keeps this so a person can approve exactly what this report showed.
  { (( ${SHAPE[$id]:-1} > 1 )) && print -r -- "#shape $SHAPE[$id]"
    (( ${#SEEN} )) && print -rl -- ${(ou)SEEN} } >"$WORK/seen.$id"
  # Two things with one name are kept together, so a newcomer can't borrow an approved name.
  for line in ${(ou)SEEN}; do name=${line%%$TAB*}; now[$name]+=" ${line#*$TAB}"; done
  [[ -e $file ]] || (( ${#now} )) || passed "There are none"
  [[ -e $file ]] || waiting "Nothing is approved yet. ${#now} $noun to look through"
  [[ -r $file ]] || unknown "Couldn't read the approved list"
  shape_of "$file"; (( VALUE == ${SHAPE[$id]:-1} )) || waiting "Lucy records more about these than when you approved them. ${#now} $noun to look through again"
  for line in ${(f)"$(<$file)"}; do [[ $line == *$TAB* ]] || continue; name=${line%%$TAB*}; old[$name]+=" ${line#*$TAB}"; done
  for name in ${(ok)now}; do
    if (( ! ${+old[$name]} )); then new+=("$name")
    elif [[ $old[$name] != $now[$name] ]]; then 
      # A state such as "on" says more than "changed". A row of numbers doesn't.
      was=${old[$name]# } is=${now[$name]# }
      if [[ "$was$is" == *[0-9a-f](#c64)* ]]; then changed+=("$name"); else changed+=("$name (was $was, now $is)"); fi
    fi
  done
  for name in ${(ok)old}; do
    (( ${+now[$name]} )) && continue
    if [[ $keep == all || $name == */looks.lucy.(audit|tell).plist ]] || from_guard "$old[$name]"; then lost+=("$name"); else gone+=("$name"); fi
  done
  local -a say
  (( ${#lost} )) && say+=("Missing: ${(j:, :)lost}")
  (( ${#new} )) && say+=("New: ${(j:, :)new}")
  (( ${#changed} )) && say+=("Changed: ${(j:, :)changed}")
  (( ${#gone} )) && say+=("Gone: ${(j:, :)gone}")
  (( ${#new} + ${#changed} + ${#lost} )) && failed "${(j:. :)say}"
  (( ${#gone} )) && passed "Nothing new. ${say[1]}"
  passed "Nothing new. ${#now} $noun, all approved"
}

# Programs that run whatever file or text they're given, so the maker of the program says little.
typeset -g RUNNER='(*sh|env|python*|perl*|ruby*|node|deno|bun|osascript|php)'

# paths_in TEXT: sets reply to every full path in one argument, such as sh -c "/opt/a; /opt/b"
paths_in() {
  local text=$1 word
  text=${text//(\$HOME|\$\{HOME\})/$LUCY_HOME}
  [[ $text == \~/* ]] && text=$LUCY_HOME${text#\~}
  reply=()
  if [[ $text == /* ]]; then
    run /bin/ls -dL "$text"
    (( RC == 0 )) && { reply=("$text"); return 0 }  # it can have spaces in it and still be one path
  fi
  for word in ${=text//[\"\'\`;&|<>()=,]/ }; do
    [[ $word == \~/* ]] && word=$LUCY_HOME${word#\~}
    [[ $word == /* ]] && reply+=("$word")
  done
  return 0
}
# program_print PATH…: adds each file a startup item uses to print_, with who made it
program_print() {
  local p
  for p in "$@"; do
    [[ $print_ == *" | $p "* || $p == /dev/* ]] && continue
    # A log changes all the time, unless it's what a script language was told to run.
    [[ $p == *.(log|pid|sock) && $first != ${~RUNNER} ]] && continue
    run /bin/ls -dL "$p"
    if (( RC )); then print_+=" | $p missing"
    elif signer "$p"; then print_+=" | $p $VALUE"
    else print_+=" | $p unreadable"; fi
  done
}

check watch_settings "$WATCH" critical everyone "Lucy" "Lucy's own settings are the ones you approved" \
  "If you changed the settings, run: lucy-audit approve. If you didn't, somebody with admin rights did. Approve nothing, disconnect this Mac from the internet and ask for help."
watch_settings() {
  # A setting can switch a check off or allow a program, so a changed one is news. So is a missing one:
  # without her file, Lucy would fall back to settings that ask for less. How the report looks doesn't count.
  local key; SEEN=()
  for key in ${(k)CFG}; do [[ $key == (brand|accent) ]] || saw "$key" "$CFG[$key]"; done
  for key in ${(k)SKIP}; do saw "skip.$key" "$SKIP[$key]"; done
  for key in ${(k)ACCEPT}; do saw "accept.$key" "${ACCEPT[$key]//$TAB/ | }"; done
  compare watch_settings "settings" all
}
check watch_startup "$WATCH" critical everyone "Lucy" "No unapproved program starts by itself" "$WATCHFIX"
watch_startup() {
  local dir f print_ first n i; local -a reply; SEEN=()
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  for dir in "$LUCY_HOME/Library/LaunchAgents" /Library/LaunchAgents /Library/LaunchDaemons; do
    list_dir "$dir" -name '*.plist' || continue
    for f in ${(f)OUT}; do
      sha "$f" || no_print "$(here "$f")"
      print_=$VALUE
      # The file can stay the same while a program it uses is swapped, so follow every argument.
      first=
      run /usr/bin/plutil -extract Program raw -o - "$f"
      (( RC == 0 )) && { first=${OUT:t}; program_print "$OUT" }
      run /usr/bin/plutil -extract ProgramArguments raw -o - "$f"
      n=0; (( RC == 0 )) && [[ $OUT == <1-> ]] && n=$OUT
      (( n > 200 )) && unknown "$(here "$f") has more than 200 arguments"
      for (( i = 0; i < n; i++ )); do
        run_ok /usr/bin/plutil -extract ProgramArguments.$i raw -o - "$f"
        (( i == 0 )) && first=${first:-${OUT:t}}
        paths_in "$OUT"; program_print $reply
      done
      saw "$(here "$f")" "$print_"
    done
  done
  compare watch_startup "startup items"
}
check watch_background "$WATCH" important everyone "Lucy" "No unapproved app runs in the background" "$WATCHFIX"
watch_background() {
  SEEN=()
  need_admin
  run_ok /usr/bin/sfltool dumpbtm
  [[ $OUT == *"UUID:"* ]] || unknown "macOS gave no list"
  local line name team id url exe print_ first= list=$OUT; local -a reply
  for line in ${(f)list} "#0:"; do
    if [[ $line =~ '^ *#[0-9]+:' ]]; then
      if [[ -n $id ]]; then
        # A name and a maker are only claims in this list, so follow the item to its program.
        print_=${team:-none}
        [[ -n $url ]] && print_+=" | at $url"
        [[ $exe == /* ]] && { first=${exe:t}; program_print "$exe" } || print_+=${exe:+" | runs $exe"}
        saw "${name:-$id} ($id)" "$print_"
      fi
      name= team= id= url= exe=
    elif [[ $line =~ '^ *Name: +(.*)$' ]]; then name=${match[1]}
    elif [[ $line =~ '^ *Team Identifier: +(.*)$' ]]; then team=${match[1]}
    elif [[ $line =~ '^ *Identifier: +(.*)$' ]]; then id=${match[1]}
    elif [[ $line =~ '^ *URL: +(.*)$' && $match[1] != "(null)" ]]; then url=${match[1]}
    elif [[ $line =~ '^ *Executable Path: +(.*)$' && $match[1] != "(null)" ]]; then exe=${match[1]}
    fi
  done
  compare watch_background "background items"
}
check watch_helpers "$WATCH" critical everyone "Lucy" "No unapproved helper has admin rights" "$WATCHFIX"
watch_helpers() {
  local f; SEEN=()
  if list_dir /Library/PrivilegedHelperTools \( -type f -o -type l \); then
    for f in ${(f)OUT}; do
      signer "$f" || no_print "${f:t}"
      saw "${f:t}" "$VALUE"
    done
  fi
  compare watch_helpers "helpers"
}
check watch_jobs "$WATCH" critical everyone "Lucy" "No unapproved job is scheduled" "$WATCHFIX"
watch_jobs() {
  local dir f; SEEN=()
  need_admin
  for dir in /private/var/at/tabs /private/var/at/jobs /etc/periodic /usr/local/etc/periodic; do
    list_dir "$dir" \( -type f -o -type l \) || continue
    for f in ${(f)OUT}; do saw_listed "$f"; done
  done
  saw_file /etc/crontab /etc/crontab
  compare watch_jobs "scheduled jobs"
}
# expand_path WORD: works out a path in a shell file without running anything. 1 when that isn't possible.
expand_path() {
  local w=$1 name value n=0
  [[ $w == \'*\' ]] || while [[ $w =~ '[$][{]?([A-Za-z_][A-Za-z0-9_]*)(:-([^}]*))?[}]?' ]]; do
    (( ++n > 20 )) && return 1
    name=$match[1] value=$match[3]
    [[ -n ${VARS[$name]:-} ]] && value=$VARS[$name]
    [[ -n $value ]] || return 1
    w=${w/"$MATCH"/$value}
  done
  w=${(Q)w}
  [[ $w == \~/* ]] && w=$LUCY_HOME${w#\~}
  [[ $w == /* && $w != /dev/* && $w != *[\$\`*?\<\(\{\[]* ]] || return 1
  VALUE=$w
}
# saw_shell FILE: fingerprints a shell file and every file it loads, as far as that can be read
# without running it. What can't be followed is listed too, so a person knows about it.
saw_shell() {
  local file=$1 depth=${2:-0} label=$(here "$1") text line word before arg i; local -a words
  (( ${+FOLLOWED[$file]} )) && return 0
  FOLLOWED[$file]=1
  # A missing file that would be loaded is worth knowing: it counts the day it appears.
  can_open "$file" || { (( depth )) && saw "$label" missing; return 0 }
  sha "$file" || no_print "$label"
  saw "$label" "$VALUE"
  (( depth >= 8 || ${#FOLLOWED} > 300 )) && { saw "$label loads more than Lucy follows" "not followed"; return 0 }
  run_ok /bin/cat "$file"
  text=${OUT//\\$NL/ }
  for line in ${(f)text}; do
    [[ $line == *(source|.|=)* ]] || continue
    words=("${(@Z:C:)line}") before=\;
    for (( i = 1; i <= ${#words}; i++ )); do
      word=$words[i]
      if [[ $word =~ '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$' ]]; then
        arg=$match[1]; VARS[$arg]=$match[2]
        expand_path "$match[2]" && VARS[$arg]=$VALUE
      elif [[ ${(Q)word} == (source|.) && $before == (\;|\&\&|\|\||\{|\(|\!|then|do|else|if|elif|while|until|builtin|command) ]]; then
        arg=${words[i+1]:-}
        if expand_path "$arg"; then saw_shell "$VALUE" $(( depth + 1 ))
        else saw "$label loads something Lucy can't follow: ${arg[1,80]}" "not followed"; fi
      fi
      before=$word
    done
  done
}

check watch_shell "$WATCH" important everyone "Lucy" "Nothing unapproved runs when Terminal opens" "$WATCHFIX"
watch_shell() {
  local f home; SEEN=()
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  # What these are when Terminal opens. Anything else is learned from the files, in the order zsh reads them.
  local -A FOLLOWED VARS=(HOME "$LUCY_HOME" TERM xterm-256color VENDOR apple TERM_PROGRAM Apple_Terminal)
  saw_shell /etc/zshenv; saw_shell "$LUCY_HOME/.zshenv"
  home=${VARS[ZDOTDIR]:-$LUCY_HOME}
  [[ $home == /* && $home != *[\$\`]* ]] || { saw "ZDOTDIR points somewhere Lucy can't follow" "not followed"; home=$LUCY_HOME }
  for f in zprofile zshrc zlogin zlogout; do
    saw_shell "/etc/$f"; saw_shell "$home/.$f"
    [[ $home == "$LUCY_HOME" ]] || saw_shell "$LUCY_HOME/.$f"
  done
  for f in /etc/profile /etc/bashrc "$LUCY_HOME"/{.bash_profile,.bash_login,.profile,.bashrc}; do saw_shell "$f"; done
  saw_file "~/.config/fish/config.fish" "$LUCY_HOME/.config/fish/config.fish"
  compare watch_shell "files"
}
check watch_system_files "$WATCH" critical everyone "Lucy" "The files that control sign-in and websites haven't changed" "$WATCHFIX"
watch_system_files() {
  local f dir; SEEN=()
  need_admin
  for f in /etc/hosts /etc/sudoers /etc/ssh/sshd_config /etc/ssh/ssh_config; do saw_file "$f" "$f"; done
  for dir in /etc/sudoers.d /etc/pam.d /etc/ssh/sshd_config.d /etc/resolver; do
    list_dir "$dir" \( -type f -o -type l \) || continue
    for f in ${(f)OUT}; do saw_listed "$f"; done
  done
  compare watch_system_files "files" all
}
check watch_dns "$WATCH" important everyone "Lucy" "Nobody unapproved decides where website names lead" "$WATCHFIX"
watch_dns() {
  # Whoever answers "where is my bank?" can send you somewhere else. Servers that the network itself
  # hands out change with every network, so those aren't listed. Ones set on this Mac are: by hand in
  # its network settings, or by a program behind their back.
  local line name ip iface list given= n=0; local -a hand servers ifaces; SEEN=()
  run_ok /usr/sbin/networksetup -listallnetworkservices
  [[ $OUT == *"asterisk"* ]] || unknown "macOS gave no list of networks"
  list=${OUT#*$NL}
  for name in ${(f)list}; do
    name=${name#\*}; (( n++ ))
    run_ok /usr/sbin/networksetup -getdnsservers "$name"
    [[ $OUT == *"aren't any DNS Servers"* ]] && continue
    for ip in ${(f)OUT}; do
      [[ $ip =~ '^[0-9a-fA-F.:%]+[a-z0-9]*$' && $ip == *[.:]* ]] || unknown "Couldn't read the name servers of $name"
      hand+=("$ip"); saw "$name: $ip" "set by hand"
    done
  done
  (( n )) || unknown "macOS gave no list of networks"
  run_ok /usr/sbin/scutil --dns
  [[ $OUT == *"DNS configuration"* ]] || unknown "macOS didn't say which name servers it uses"
  for line in ${(f)OUT}; do
    [[ $line =~ '^ *nameserver[[][0-9]+[]] : ([^ ]+)' ]] && servers+=("${match[1]}")
    [[ $line =~ '^ *if_index : [0-9]+ [(](en[0-9]+)[)]' ]] && ifaces+=("${match[1]}")
  done
  for iface in ${(u)ifaces}; do
    run /usr/sbin/ipconfig getsummary "$iface"
    (( RC == 0 )) && [[ $OUT == *"<dictionary>"* ]] || unknown "Couldn't read what the network handed out"
    # An IPv4 address counts only as a name server. IPv6 networks have several ways to say it.
    for line in ${(f)OUT}; do
      [[ $line =~ 'domain_name_server [(]ip_mult[)]: [{]([^}]*)[}]' ]] && given+=" ${match[1]//,/ } "
      [[ $line == *:*:* && $line != *"(ip"* ]] && given+=" ${line//[^0-9a-fA-F:]/ } "
    done
  done
  for ip in ${(u)servers}; do
    (( ${hand[(Ie)$ip]} )) || [[ $given == *" ${ip%%\%*} "* ]] || saw "$ip" "set by a program"
  done
  compare watch_dns "name servers"
}
check watch_ssh "$WATCH" important everyone "Lucy" "Nobody new can sign in with an SSH key" "$WATCHFIX"
watch_ssh() {
  local f; SEEN=()
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  for f in authorized_keys authorized_keys2 config rc environment; do saw_file "~/.ssh/$f" "$LUCY_HOME/.ssh/$f"; done
  compare watch_ssh "files"
}
check watch_profiles "$WATCH" critical everyone "Lucy" "No unapproved profile controls this Mac" "$WATCHFIX"
watch_profiles() {
  SEEN=()
  need_admin
  run /usr/bin/profiles show -type configuration
  local said=$OUT$ERR line id= n=0
  if [[ $said != *"no configuration profiles"* ]]; then
    [[ $said == *"profileIdentifier:"* ]] || unknown "Couldn't list the profiles"
    for line in ${(f)OUT}; do
      [[ $line =~ 'profileIdentifier: (.+)$' ]] && { id=${match[1]}; (( n++ )) }
      [[ $line =~ 'profileUUID: (.+)$' && -n $id ]] && { saw "$id" "${match[1]}"; id= }
    done
    (( ${#SEEN} == n )) || unknown "Couldn't read every profile"
  fi
  compare watch_profiles "profiles"
}
check watch_certificates "$WATCH" critical everyone "Lucy" "No unapproved certificate is trusted" "$WATCHFIX"
watch_certificates() {
  local whose; local -A NAME; SEEN=()
  run_ok /usr/bin/security find-certificate -a -Z /Library/Keychains/System.keychain
  [[ $OUT == *"SHA-256 hash:"* ]] || unknown "Couldn't list the certificates"
  local line hash= list=$OUT
  for line in ${(f)OUT} "SHA-256 hash: end"; do
    if [[ $line == *"SHA-256 hash: "* ]]; then
      [[ -n $hash ]] && saw "No name ${hash[1,12]}" "$hash"
      hash=; [[ $line =~ 'SHA-256 hash: ([0-9A-F]{64})' ]] && hash=${match[1]}
    elif [[ -n $hash && $line =~ '"labl"<blob>=(0x[0-9A-F]+ +)?"(.*)"' ]]; then saw "${match[2]} ${hash[1,12]}" "$hash"; hash=; fi
  done
  _cert_names "$list"
  # Trust that was added by hand, which is how traffic gets read in secret.
  # The Mac keeps one list for everyone, and each person has their own.
  for whose in everyone "this person"; do _trusted_by_hand "$whose"; done
  compare watch_certificates "certificates"
}
_cert_names() {  # TEXT: adds the name of each certificate to NAME, by its SHA-1
  local line hash=
  for line in ${(f)1}; do
    if [[ $line =~ 'SHA-1 hash: ([0-9A-F]{40})' ]]; then hash=${match[1]}
    elif [[ -n $hash && $line =~ '"labl"<blob>=(0x[0-9A-F]+ +)?"(.*)"' ]]; then NAME[$hash]=${match[2]}; hash=; fi
  done
}
# _trusted_by_hand WHOSE: a name can be borrowed, so each one is recorded by the certificate's
# own fingerprint, and by what it's trusted for.
_trusted_by_hand() {
  local whose=$1 file count=0 found=0 key= part= line skip= text all spare=/private/tmp
  if [[ $whose == everyone ]]; then
    run /usr/bin/security dump-trust-settings -d
    [[ $OUT$ERR == *"No Trust Settings were found"* ]] && return 0
  else
    run_user /usr/bin/security dump-trust-settings
    [[ $OUT$ERR == *"No Trust Settings were found"* ]] && return 0
  fi
  [[ $OUT =~ 'Number of trusted certs = ([0-9]+)' ]] || unknown "Couldn't read which certificates were trusted by hand"
  count=${match[1]}
  # That list has names only. The export has fingerprints, but macOS insists on writing it to a file.
  if [[ $whose == everyone ]]; then
    file=$WORK/trust; run_ok /usr/bin/security trust-settings-export -d "$file"
    run_ok /usr/bin/plutil -convert xml1 -o - "$file"; text=$OUT
  else
    [[ -r $WORK/spare ]] && spare=$(<"$WORK/spare")
    run_user_ok /usr/bin/mktemp "$spare/trust.XXXXXXXX"; file=$OUT
    run_user_ok /usr/bin/security trust-settings-export "$file"
    run_user_ok /usr/bin/plutil -convert xml1 -o - "$file"; text=$OUT
    run_user /bin/rm -f "$file"
    run_user /usr/bin/security find-certificate -a -Z; _cert_names "$OUT"
  fi
  for line in ${(f)text} "<key>end</key>"; do
    if [[ $line =~ '<key>([0-9A-F]{40}|end|trustVersion)</key>' ]]; then
      if [[ -n $key ]]; then
        all=$(print -rn -- "$part" | /usr/bin/shasum -a 256) && [[ $all == [0-9a-f](#c64)\ * ]] || unknown "Couldn't fingerprint a trusted certificate"
        saw "Trusted by hand for $whose: ${NAME[$key]:-No name} ${key[1,12]}" "$key ${all%% *}"; (( found++ ))
      fi
      key=${match[1]} part=; [[ $key == [0-9A-F](#c40) ]] || key=
    # The date it was last touched isn't part of what it's trusted for.
    elif [[ $line == *"<key>modDate</key>"* ]]; then skip=1
    elif [[ -n $skip ]]; then skip=
    else part+=$line$NL; fi
  done
  (( found == count )) || unknown "macOS gave two different lists of certificates trusted by hand"
}
check watch_system_extensions "$WATCH" important everyone "Lucy" "Your system extensions are the ones you approved, and still on" "$WATCHFIX"
watch_system_extensions() {
  SEEN=()
  run_ok /usr/bin/systemextensionsctl list
  [[ $OUT == *"extension(s)"* ]] || unknown "macOS gave no list"
  local line state
  for line in ${(f)OUT}; do
    [[ $line =~ '([A-Z0-9]{10})[[:space:]]+([A-Za-z0-9._-]+) [(]' ]] || continue
    local team=$match[1] id=$match[2]
    [[ $line =~ '[[]([^][]+)[]][[:space:]]*$' ]] || unknown "Couldn't tell whether $id is on"
    state=$match[1]
    # The old copy stays listed after an update until the next restart.
    [[ $state == terminated* ]] && continue
    [[ $state == "activated enabled" ]] && state=on
    saw "$id" "$team $state"
  done
  compare watch_system_extensions "extensions" all
}
check watch_browser_extensions "$WATCH" important everyone "Lucy" "No unapproved browser extension is installed" "$WATCHFIX"
watch_browser_extensions() {
  local b dir f; SEEN=()
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  for b in "Google/Chrome" "BraveSoftware/Brave-Browser" "Microsoft Edge" "Arc/User Data" "Vivaldi" "Chromium"; do
    dir="$LUCY_HOME/Library/Application Support/$b"
    list_dir "$dir" -path '*/Extensions/*' -type d -prune || continue
    for f in ${(f)OUT}; do [[ ${f:t} =~ '^[a-p]{32}$' ]] && saw "${b##*/} ${${f:h:h}:t}: ${f:t}" installed; done
  done
  dir="$LUCY_HOME/Library/Application Support/Firefox/Profiles"
  if list_dir "$dir" -path '*/extensions/*.xpi' -type f; then
    for f in ${(f)OUT}; do saw "Firefox: ${f:t:r}" installed; done
  fi
  compare watch_browser_extensions "extensions"
}
check watch_editor_extensions "$WATCH" minor installed "Lucy" "No unapproved code editor extension is installed" "$WATCHFIX"
watch_editor_extensions() {
  local d f n=0; SEEN=()
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  for d in .vscode .cursor .vscode-insiders .windsurf; do
    list_dir "$LUCY_HOME/$d/extensions" -maxdepth 1 -type d || continue
    (( n++ ))
    # The version is left out, so an ordinary update isn't flagged.
    for f in ${(f)OUT}; do [[ ${f:t} =~ '^(.+)-[0-9]+[.][0-9]' ]] && saw "${d#.}: ${match[1]}" installed; done
  done
  (( n )) || not_here "No supported code editor is installed"
  compare watch_editor_extensions "extensions"
}
# hidden_in_support: sets OUT to hidden programs, and CLOSED to the folders macOS keeps to itself.
# It keeps a few private ones closed even to an administrator. Any other gap ends the check.
hidden_in_support() {
  local dir="$LUCY_HOME/Library/Application Support" line; CLOSED=()
  run /bin/ls -d "$dir"
  (( RC )) && { [[ $ERR == *"No such file"* ]] && return 1; unknown "Couldn't look in $(here "$dir")" }
  find_ok -part -L "$dir" -maxdepth 2 -name '.*' -type f -perm +111
  (( RC )) || return 0
  for line in ${(f)ERR}; do
    [[ $line == *": $dir/"?*": Operation not permitted" ]] || unknown "Could only search part of $(here "$dir")"
    line=${line%: Operation not permitted}; CLOSED+=("${line##*/}")
  done
  (( ${#CLOSED} )) || unknown "Could only search part of $(here "$dir")"
}
check watch_hidden_programs "$WATCH" critical everyone "Lucy" "No unapproved program hides in your home folder" "$WATCHFIX"
watch_hidden_programs() {
  local f; local -a CLOSED; SEEN=()
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  find_ok -L "$LUCY_HOME" -maxdepth 1 -name '.*' -type f -perm +111
  (( RC )) && unknown "Could only search part of your home folder"
  for f in ${(f)OUT}; do signer "$f" || no_print "${f:t}"; saw "~/${f:t}" "$VALUE"; done
  if hidden_in_support; then
    for f in ${(f)OUT}; do signer "$f" || no_print "${f:t}"; saw "$(here "$f")" "$VALUE"; done
  fi
  compare watch_hidden_programs "programs"
}
check closed_folders "$WATCH" minor everyone "Lucy" "Lucy can look in every folder where a program could hide" \
  "Leave this as it is. Giving Terminal access to everything would open your private data to every program you run there."
closed_folders() {
  local -a CLOSED
  [[ -n $LUCY_HOME ]] || unknown "Nobody is signed in"
  hidden_in_support || not_here "There is no such folder"
  (( ${#CLOSED} )) && unknown "macOS keeps ${#CLOSED} private folders closed to Lucy: ${(j:, :)${(o)CLOSED}}"
  passed "Nothing was closed to her"
}
