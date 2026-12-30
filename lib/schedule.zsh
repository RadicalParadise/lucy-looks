# schedule.zsh: lets Lucy run by herself.
#
# She runs in the background, so macOS gives her what other programs leave over of the processor and the disk.
# macOS starts her every hour, and she stops at once unless a check-up is due. That way a Mac that
# was asleep or switched off catches up by itself. Two parts, because they need different rights:
#   looks.lucy.audit   checks the Mac and saves the report. Runs as an administrator.
#   looks.lucy.tell    shows a notification and sends the monthly email. Runs as the person.

DAEMON=/Library/LaunchDaemons/looks.lucy.audit.plist
AGENT=/Library/LaunchAgents/looks.lucy.tell.plist

_plist() {  # LABEL EXTRA ARG…
  local label=$1 extra=$2 a; shift 2
  print -r -- '<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>'$label'</string>
  <key>ProgramArguments</key><array>'
  for a in "$@"; do print -r -- "    <string>$(h "$a")</string>"; done
  print -r -- '  </array>
  <key>StartInterval</key><integer>3600</integer>
  <key>RunAtLoad</key><true/>
  <key>Nice</key><integer>10</integer>
  <key>LowPriorityIO</key><true/>'
  [[ -n $extra ]] && print -r -- "$extra"
  print -r -- '</dict></plist>'
}
GENTLE='  <key>ProcessType</key><string>Background</string>'
# Without this, a report could wait up to an hour before anybody hears about it. This part does very little,
# and macOS may hold back what's in the background, so it isn't.
AT_ONCE='  <key>WatchPaths</key><array>
    <string>/Library/Application Support/Lucy/runs</string>
    <string>/Library/Application Support/Lucy/stopped</string>
  </array>'
_unload() {  # stops both, and doesn't mind when they weren't there
  /bin/launchctl bootout system/looks.lucy.audit 2>/dev/null
  [[ -n $LUCY_UID ]] && /bin/launchctl bootout gui/$LUCY_UID/looks.lucy.tell 2>/dev/null
  return 0
}

schedule() {  # on | off
  local trash
  is_admin || die "This needs admin rights. Put sudo in front"
  case $1 in
    on)
      [[ $STORE == "/Library/Application Support/Lucy" ]] || die "She can only run by herself from the usual folder, so leave out --store"
      [[ -n $LUCY_USER ]] || die "Sign in first, so she knows whom to tell"
      _unload
      _plist looks.lucy.audit "$GENTLE" /bin/zsh -f "$LUCY_DIR/bin/lucy-audit" scheduled >|"$DAEMON" \
        && _plist looks.lucy.tell "$AT_ONCE" /bin/zsh -f "$LUCY_DIR/bin/lucy-tell" >|"$AGENT" || die "Couldn't write the startup files"
      /usr/sbin/chown 0:0 "$DAEMON" "$AGENT" && /bin/chmod 644 "$DAEMON" "$AGENT" || die "Couldn't protect the startup files"
      /bin/launchctl bootstrap system "$DAEMON" || die "macOS didn't accept the schedule"
      /bin/launchctl bootstrap gui/$LUCY_UID "$AGENT" || die "The schedule is on, but macOS didn't accept the part that tells you about it"
      print -r -- "Lucy now runs by herself. Her two startup files are new, so your next report asks about them:"
      print -r -- "  $DAEMON$NL  $AGENT" ;;
    off)
      _unload
      trash=${LUCY_HOME:-/private/var/root}/.Trash
      [[ -L $trash ]] && trash=/private/var/root/.Trash  # a link could point anywhere
      /bin/mkdir -p "$trash"
      for f in "$DAEMON" "$AGENT"; do [[ -e $f ]] && { /bin/mv "$f" "$trash/${f:t:r}-$EPOCHSECONDS.plist" || die "Couldn't move $f to the Trash" }; done
      print "Lucy no longer runs by herself. Her startup files are in the Trash, and your reports are still there." ;;
    *) die "Say schedule on or schedule off" ;;
  esac
}

# due EVERY-DAYS: is the newest report old enough? The two hours keep it from creeping later each time.
due() {
  local newest= when
  newest=(${STORE}/runs/*(/NOn[1]:t))
  [[ ${newest[1]:-} =~ '^([0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6})' ]] || return 0
  strftime -r -s when '%Y-%m-%d-%H%M%S' "$match[1]" || return 0
  # A report from the future means the clock was wrong. Don't wait for it.
  (( when > EPOCHSECONDS + 86400 || EPOCHSECONDS - when >= $1 * 86400 - 7200 ))
}

run_if_due() {
  local why rc settings=$STORE/settings.conf
  is_admin || die "This needs admin rights"
  # Without a person there would be nobody's settings to check, so she waits for one.
  [[ -n $LUCY_USER ]] || exit 0
  [[ -e $settings ]] || settings=$LUCY_DIR/settings/default.conf
  # With settings she can't read, run anyway. She then stops and says why.
  load_settings "$settings" && check_settings && ! due ${CFG[every_days]:-7} && [[ ! -e $STORE/stopped ]] && exit 0
  why=$("$LUCY_DIR/bin/lucy-audit" --patient run 2>&1 >/dev/null); rc=$?
  [[ $why == *"Another run is still going"* ]] && exit 0
  if (( rc == 0 )); then /bin/rm -f "$STORE/stopped"
  else print -r -- "${${why%%$NL*}#lucy-audit: }" >|"$STORE/stopped"; fi
  exit $rc
}
