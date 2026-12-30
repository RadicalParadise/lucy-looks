# tell.zsh: what lucy-tell says, and when.

notify() {  # TITLE TEXT: the words go in as data, never as part of the script
  /usr/bin/osascript -e 'on run a' -e 'display notification (item 2 of a) with title (item 1 of a)' -e 'end run' -- "$1" "$2" >/dev/null 2>&1
}
# Lucy's app shows her own notifications while it's open, with her name and icon. It keeps its process number
# in app-tells, and only while macOS lets it notify. Without it, this part speaks up as before.
APP=/Applications/Lucy.app/Contents/MacOS/Lucy
program_of() { /bin/ps -p "$1" -o comm= 2>/dev/null }
app_tells() {
  local pid=
  [[ -r $MINE/app-tells ]] && read -r pid <"$MINE/app-tells"
  [[ $pid == <2-9999999> && ${"$(program_of $pid)"%% #} == "$APP" ]]
}
tell_person() { app_tells || notify "$1" "$2" }  # what the app says too
# once NAME VALUE: 0 the first time it sees this value, so nothing is said twice
once() {
  local file=$MINE/$1
  [[ -r $file && "$(<"$file")" == "$2" ]] && return 1
  print -r -- "$2" >|"$file"
}
# from_json KEY FILE: one of the plain values at the top of results.json
from_json() { [[ "$(<"$2")" =~ "\"$1\": \"?([^\",}]*)" ]] && print -r -- "$match[1]" }

newest_link() {
  local line= last=
  while IFS= read -r line; do last=$line; done <"$STORE/record.tsv"
  print -r -- "${last##*$TAB}"
}

# make_pdf HTML PDF: with Chrome if it's there. The page can't load anything, and Chrome can't go online.
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
make_pdf() {
  local home n=0 pid
  [[ -x $CHROME ]] || return 1
  home=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/lucy-pdf.XXXXXXXX") || return 1
  /bin/cp "$1" "$home/page.html"
  "$CHROME" --headless --user-data-dir="$home/profile" --no-first-run --no-default-browser-check --disable-gpu \
    --disable-extensions --disable-sync --disable-background-networking --disable-component-update --use-mock-keychain --password-store=basic \
    --proxy-server=http://127.0.0.1:9 --proxy-bypass-list='<-loopback>' --host-resolver-rules='MAP * ~NOTFOUND' \
    --no-pdf-header-footer --print-to-pdf="$home/page.pdf" "file://$home/page.html" </dev/null >/dev/null 2>&1 &
  pid=$!
  while kill -0 $pid 2>/dev/null; do (( ++n > 120 )) && { kill -KILL $pid; break }; /bin/sleep 0.5; done
  wait $pid 2>/dev/null
  # Only a finished PDF counts
  if [[ -s $home/page.pdf && "$(/usr/bin/head -c 5 "$home/page.pdf")" == "%PDF-" && "$(/usr/bin/tail -c 32 "$home/page.pdf")" == *"%%EOF"* ]]; then
    /bin/mv -f "$home/page.pdf" "$2"; n=0
  else n=1; fi
  /bin/rm -rf -- "$home"
  return $n
}

MAIL='on run a
  set theFile to POSIX file (item 3 of a)
  tell application "Mail"
    set msg to make new outgoing message with properties {subject:(item 1 of a), content:(item 2 of a) & return & return, visible:false}
    tell msg
      if (item 5 of a) is not "" then set sender to "Lucy <" & (item 5 of a) & ">"
      make new to recipient at end of to recipients with properties {address:(item 4 of a)}
      make new attachment with properties {file name:theFile} at after the last paragraph
    end tell
    delay 2
    send msg
  end tell
end run'
send_mail() {  # SUBJECT TEXT FILE
  /usr/bin/osascript -e "$MAIL" -- "$1" "$2" "$3" "${CFG[report.to]}" "${CFG[report.from]:-}" >/dev/null
}

email_report() {  # RUN
  local run=$1 day=${1:t} file text
  day=${day[1,10]} file="$MINE/Lucy $day.pdf"
  make_pdf "$run/report.html" "$file" || { file="$MINE/Lucy $day.html"; /bin/cp "$run/report.html" "$file" || return 1 }
  text="$(<"$run/summary.txt")

The full report is attached.

Please keep this email. It holds the proof that nobody changed your reports afterwards. To check, open Lucy, choose Settings, and paste this code:
$(newest_link)

Lucy never asks you to click a link, pay or log in."
  send_mail "${CFG[brand]:-Lucy}: security check, $day" "$text" "$file"; local rc=$?
  /bin/rm -f -- "$file"
  return $rc
}

tell_all() {  # [--email]
  local run day when days=0 score text settings=$STORE/settings.conf now today month
  [[ -e $settings ]] || settings=$LUCY_DIR/settings/default.conf
  strftime -s today '%Y-%m-%d' $EPOCHSECONDS; month=${today[1,7]}
  # She stopped, or somebody changed her settings. That's the news, so it comes back every day.
  if [[ -e $STORE/stopped ]]; then
    text=$(<"$STORE/stopped"); once stopped "$today $text" && tell_person "Lucy couldn't check this Mac" "$(clean "$text")"
  fi
  load_settings "$settings" && check_settings || { once settings "$today" && notify "Lucy's settings have a problem" "$(clean "$SETTINGS_PROBLEM")"; return 1 }
  run=("$STORE"/runs/*(/NOn[1])); run=${run[1]:-}
  if [[ -z $run ]]; then once none "$today" && tell_person "Lucy hasn't checked this Mac yet" "Run lucy-audit in Terminal."; return 0; fi
  day=${run:t}; day=${day[1,10]}
  strftime -r -s when '%Y-%m-%d' "$day" && days=$(( (EPOCHSECONDS - when) / 86400 ))
  (( days > ${CFG[every_days]:-7} + 2 )) && once late "$today" && tell_person "Lucy hasn't checked this Mac for $days days" "The last report is from $day. Ask her to run: lucy-audit"
  if [[ ${1:-} == --email ]]; then
    [[ -n ${CFG[report.to]:-} ]] || { print -u2 "lucy-tell: Your settings have no report.to address"; return 1 }
    email_report "$run"; return
  fi
  if once told "${run:t}"; then
    score=$(from_json score "$run/results.json"); text=$(<"$run/summary.txt")
    tell_person "Lucy checked this Mac: $score out of 100" "$(clean "${text%%$NL*}")"
  fi
  # One email a month, about a report from that month. If it fails, she tries again in an hour.
  if [[ -n ${CFG[report.to]:-} && ${day[1,7]} == $month && "$(cat "$MINE/emailed" 2>/dev/null)" != $month ]]; then
    if email_report "$run"; then print -r -- $month >|"$MINE/emailed"
    else once unsent "$today" && notify "Lucy couldn't send her monthly email" "She'll try again in an hour."; fi
  fi
  return 0
}
