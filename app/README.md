# The app

A window and a menu bar icon for what `lucy-audit` finds: the score, what to fix first by severity, what changed since the time before, every check, and past reports. Click a check to see what she saw and the steps to fix it. **This is a draft.**

The checks travel inside the app. **Set up Lucy** installs them in `/Library/Lucy`, checks this Mac, and lets her run by herself. No Terminal needed.

## Installing it

Every release on GitHub has a disk image. [The release notes](release-notes.md) have the steps. Lucy has no paid Apple certificate, so macOS makes you allow her once in System Settings.

## Building it yourself

You need macOS 26. An app you build yourself opens without a warning from macOS.

1. Get Apple's Command Line Tools, if you don't have them. Xcode isn't needed.

   ```
   xcode-select --install
   ```

2. Get the code.

   ```
   git clone https://github.com/RadicalParadise/lucy-looks.git && cd lucy-looks
   ```

3. Build her. This makes `app/build/Lucy.app`.

   ```
   zsh -f app/make-app.zsh
   ```

4. If there's a Lucy in Applications already, quit her and move her to the Trash.
5. Install her so that only an administrator can change what's inside her, because she asks for your password.

   ```
   sudo /usr/bin/ditto app/build/Lucy.app /Applications/Lucy.app && sudo /usr/sbin/chown -R root:wheel /Applications/Lucy.app
   ```

She has no Apple certificate, so Lucy's own check "Your apps are genuine" names the app, until your settings say `apps.allowed = Lucy`.

## What it can and can't do

- **It has no admin rights.** It reads the reports, which administrators can open. It asks macOS to run one of a few fixed jobs: check, set up, update, schedule on or off, approve, leave a check out or count it again, compare a code from an email, protect the app itself, and change the email address or the days between check-ups. They're all in [Engine.swift](Sources/LucyCore/Engine.swift). macOS shows the password window, and the app never sees what's typed.
- **Set up doesn't trust the app's own folder.** The checks are one archive. It's first copied to a new folder that only root can touch, and nothing in it runs unless the copy matches the fingerprint in the app's `Info.plist`. This doesn't help when a program changed the app before you opened it.
- **It can protect itself.** An app you drag into Applications belongs to your account, so any program you run could change it. Set up, Update and "Protect it" in Settings give it to the system. They work on a copy in a folder only root can touch, and refuse one that was changed after it was built. The old copy goes to the Trash. This isn't a wall: every administrator can write in Applications, so a program could still put a different app in its place. An Apple certificate would make that easier to notice.
- **It won't run her if somebody else could have changed her.** Every folder on the way to `lucy-audit` has to belong to the system, with nobody else allowed to write there.
- **It never fills in a gap.** A report with totals that don't match, or a word it doesn't know, is shown as unreadable. If that's the newest one, it shows no score instead of an old one.
- **It never goes online,** and Lucy only looks. When you ask, the app installs the copy in `/Library/Lucy` and adds or removes her two startup files. Three kinds of settings change when you ask: the email address, the days between check-ups, and the checks you exempt. She can also open when you log in, which you can turn off in Settings.
- **You approve only what you saw.** Every change has its own tick box, and none is ticked for you. The app sends back numbers and a fingerprint, never a name. If anything is different by then, `lucy-audit` approves nothing.
- **An exemption needs a reason and your password.** The reason is the only free text the app ever hands to an administrator's command. It has to be one line without hidden characters, and goes along as one quoted word. The two checks that notice changes to Lucy herself can't be exempted.
- **Her glasses can't see anything.** They're a drawing on a see-through window that needs no permission. They stay away when macOS is set to reduce motion.
- **Notifications come from the app while it's open,** also when it's only in the menu bar. Otherwise `lucy-tell` shows them, without her icon.
- **It doesn't check whether a report was edited.** `sudo /Library/Lucy/bin/lucy-audit verify` does.
- **A check started here can see less than one started in Terminal,** if you gave Terminal Full Disk Access. The checks that differ say "couldn't check".

## Making a release

Raise `VERSION` in `make-app.zsh`, merge that, and push a tag with the same number, such as `v0.3.0`. GitHub then runs the tests, builds the disk image for Apple and Intel Macs, and saves a draft release. Publish it when you've tried it. `zsh -f app/make-app.zsh --release` builds the same thing on your own Mac.

To take her off a Mac, turn off "Running by herself" in Settings and move the app to the Trash. Her checks are in `/Library/Lucy`, and your reports in `/Library/Application Support/Lucy`.

## Tests

```
swift test --package-path app
```

The tests read reports written by Lucy's real code from made-up answers, so the two can't drift apart. On GitHub, a throwaway Mac also builds the app, opens it, draws its windows, and proves that Set up and a check work when macOS starts them with admin rights, and that Set up refuses a changed archive.
