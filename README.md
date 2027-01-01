<p><img src=".github/pictures/banner.svg" alt="Lucy Looks. Glasses on. Guard up. A read-only security check for your Mac." width="1280"></p>

# Lucy Looks

[![Tests](https://github.com/RadicalParadise/lucy-looks/actions/workflows/tests.yml/badge.svg)](../../actions/workflows/tests.yml)
<img src=".github/pictures/tag-macos.svg" alt="macOS 26" height="20">
<a href="LICENSE"><img src=".github/pictures/tag-licence.svg" alt="Apache 2.0" height="20"></a>

Lucy checks whether a Mac is set up safely and says what to do about it in plain words. She looks, and never changes anything.

<p><img src=".github/pictures/how.svg" alt="A comic strip in three panels. She looks. She tells you: the firewall is off, here's the fix. You fix it." width="1280"></p>

**This is a draft.** It runs on its author's Mac, and nobody outside the project has reviewed it yet. 

Recommended for Personal use and small scale hardening.

<p><img src=".github/pictures/app.png" alt="Her window, with made-up results: 96 out of 100, and the things to fix first." width="1280"></p>

<sub>Her window, with made-up results.</sub>

## Install

You need macOS 26, and an administrator's password.

1. Download the newest `Lucy-Looks-….dmg` from [Releases](../../releases).
2. Open it, and drag Lucy into Applications. Then open her from there.
3. macOS says it can't check her for malware, because she has no paid Apple certificate. Choose **Done**.
4. Open System Settings, choose Privacy & Security, scroll down, and choose **Open Anyway**.
5. In Lucy, choose **Set up Lucy**. Her first check takes a few minutes, and then you see your score. With Xcode on your Mac it can take much longer, because macOS verifies all of it.

Read the code before you trust it with your password, or [build her yourself](app/README.md#building-it-yourself). Then macOS doesn't warn you.

## What she checks

<p><img src=".github/pictures/checks.svg" alt="127 checks: 97 from the CIS Level 1 list for macOS 26, and 30 more she adds herself." width="1280"></p>

- **All 97 Level 1 rules of the CIS Benchmarks™ for macOS 26**, as NIST's project lists them, such as disk encryption, updates, the screen lock and sharing.
- **What that list leaves out:** waiting updates, administrators, security software, app signatures, open ports, proxies, files that look like secrets, and backups.
- **Places malware hides:** startup items, helper programs, scheduled jobs, shell files, system files, SSH keys, profiles, certificates, extensions and the servers that look up website names.
- **Her own settings.** A changed or missing setting is flagged like any other change.

`bin/lucy-audit list` shows every check.

## What the results mean

| Result | Meaning |
|---|---|
| <img src=".github/pictures/result-pass.svg" alt="Pass" height="26"> | She checked, and it's fine |
| <img src=".github/pictures/result-fix.svg" alt="Fix" height="26"> | She checked, and it isn't |
| <img src=".github/pictures/result-accepted.svg" alt="Accepted" height="26"> | It isn't fine, and somebody accepted that, with a reason and a review date |
| <img src=".github/pictures/result-for-you.svg" alt="For you" height="26"> | She found something only a person can judge, such as a new startup item. It counts as not passed until you look |
| <img src=".github/pictures/result-couldnt-check.svg" alt="Couldn't check" height="26"> | She doesn't know. This lowers the score and is never counted as a pass |
| <img src=".github/pictures/result-doesnt-apply.svg" alt="Doesn't apply" height="26"> | It isn't on this Mac, isn't for this role, or your settings leave it out |

One failed critical check turns the whole result red, whatever the score.

## How she stays trustworthy

- **A check that can't run never passes.** The tests run every check with every macOS tool missing, failing, silent, talking nonsense and refused.
- **macOS holds her to "look, never touch".** While the checks run, a sandbox blocks internet connections, looking up website names, and writing outside her own folder. She tests all three on every run, and the report says which held. Other macOS services can still be reached, and Apple has deprecated the tool behind it, so it's a seatbelt and not a wall.
- **Changes stay flagged until a person approves them.** Looking again doesn't make something trusted. `approve` shows who made each thing and what changed, and asks separately about anything unsigned or that runs a script.
- **You can only approve what you were shown.** A program with its own window reads what's waiting from `lucy-audit changes`, and sends back the numbers a person picked with `approve --exactly`. A fingerprint ties those to that report and to how each thing was before and after, so if anything is different by then, nothing is approved. This needs admin rights. A program that already has those could approve things by itself, here or in Terminal, but the record would show it.
- **Losing a protection counts as a change.** A system extension, a sign-in file or anything made by your security software fails when it's switched off or gone.
- **Every report is kept and linked to the one before,** so an edited or missing report shows. An administrator could still rewrite the whole folder. The link in each email is what gives that away.
- **Settings can't be faked quietly.** She only accepts setting names that are in her own code. An unknown name, a double one or a value she can't use stops the run, and she says what to do about it.
- **Admin rights only where macOS insists.** In an admin run, most tools still run as the person at the Mac, and so does anything that opens a file the person could have changed.

## What she can't do

She checks settings and changes. She doesn't detect or stop a live attack, and a program with admin rights could mislead her.

These are the gaps we know about:

- **One person at a time.** She reads the settings of whoever is signed in, not of every account.
- **Programs that start other programs.** She follows every program a startup item names and every file your shell files load, but not what those start themselves, or the output of `eval "$(…)"`. When she can't work out a path without running something, she lists that instead of guessing.
- **Extensions are known by name.** A browser or editor extension that turns bad in an update keeps its name, so she won't notice.
- **Somebody else's Wi-Fi.** The network chooses your name servers, and she doesn't list those. She lists the ones set on the Mac itself.
- **Places she doesn't look yet:** app permissions such as screen recording, sign-in plug-ins, firewall rules added by hand, git hooks inside projects, and the settings of AI tools.
- **Files that look like secrets are found by name,** not by what's in them. She looks in Desktop, Downloads, Documents and the usual folders for code. The report names the ones she searched, and `code_folders` in the settings changes them.
- **macOS 27.** She's built for macOS 26. On 27 she has only been tried in Terminal, without admin rights.
- **Folders macOS keeps closed.** When she runs by herself, macOS may not let her into Desktop, Documents and Downloads. She then says "couldn't check".
- **Short-lived ports.** UDP ports from 49152 up are listed, not failed, because ordinary programs use them all the time. So is UDP 5353, where browsers and developer tools look for devices nearby.
- **Notifications can be silenced.** They run as you, so a harmful program running as you could switch them off or fake one. It can't change the reports, so look at those now and then.
- **Notifications and emails need an administrator's account,** because only administrators can read her reports.
- **Not proven on a real Mac.** Breaking a real Mac shows that most critical checks notice. These can't be broken there, so they're only tested with made-up answers: the sealed system disk, Gatekeeper, new configuration profiles, and a screen that unlocks without a password.

## More about her

<details>
<summary><b>Running her in Terminal</b></summary>
<br>

The app does all of this for you.

An admin run needs her in a folder that only an administrator can change. Otherwise any program on the Mac could edit her and borrow those rights, so she refuses to start. From this folder:

```
sudo bin/lucy-install              # with the settings for anyone
sudo bin/lucy-install MY.conf      # or with your own
```

This puts her in `/Library/Lucy`, and an older copy in the Trash. Your settings go beside her reports, as `settings.conf`.

Then:

```
sudo /Library/Lucy/bin/lucy-audit            # every check, then a report
sudo /Library/Lucy/bin/lucy-audit approve    # approve the changes the last report showed
sudo /Library/Lucy/bin/lucy-audit verify     # check that past reports haven't been edited
sudo /Library/Lucy/bin/lucy-audit schedule on    # run by herself. "off" stops it
```

Two settings can be changed without an editor: `set report.to you@example.com` and `set every_days 14`. Without a value, the line is taken out.

`exempt open_ports "We use AirPlay"` leaves a check out, and `unexempt open_ports` brings it back. The report still lists the check with your reason, and says how many are left out. The checks that notice changes to Lucy herself can't be left out.

A setting you change this way counts as approved, because it takes the same admin rights. Changed any other way, it's flagged in the next report.

Without `sudo` she still runs, but more checks come back as "couldn't check". Some personal files, such as Safari's settings, also need Full Disk Access.

Reports go in `/Library/Application Support/Lucy` in an admin run, or `~/Library/Application Support/Lucy` otherwise. They list weak spots, so treat them as private.

</details>

<details>
<summary><b>The app</b></summary>
<br>

[app](app) holds a small Mac app, and it's the easy way to use her. It installs her, shows her reports in a window and the menu bar, and lets her run by herself.

</details>

<details>
<summary><b>Letting her run by herself</b></summary>
<br>

`schedule on` adds two startup files. macOS starts both every hour, and they stop at once unless there's something to do, so a Mac that was asleep or switched off catches up.

- **looks.lucy.audit** checks the Mac every 7 days, or whatever `every_days` says. It needs admin rights.
  It runs in the background, so macOS gives it what other programs leave over. She also rests between apps while macOS checks their signatures, because that's the heaviest part. Her first check-up skips the rests, because you're waiting for it. Each check may take four times as long then, before it counts as "couldn't check".
- **looks.lucy.tell** runs as you. It also starts when a new report is saved. It shows a notification after each check-up, unless the app is open and does that itself, and also when one is late, when she couldn't run, or when her settings have a problem.

With an address in `report.to`, she also emails the newest report once a month, through the Mail app. Without one, nothing ever leaves the Mac. Each email holds the newest link of her record. `verify LINK` later shows whether anything up to that point was rewritten, even by an administrator.

</details>

<details>
<summary><b>Settings</b></summary>
<br>

[settings/default.conf](settings/default.conf) suits anyone. A company keeps its own file outside this repository, with its look, roles, software and accepted risks. Nothing about a company belongs in the code. The file is read as plain text and never run.

Each check is for `everyone`, only for people who have the software (`installed`), or for a role such as `role:developer`.

</details>

<details>
<summary><b>Where she differs from CIS</b></summary>
<br>

Many CIS checks ask whether a company profile enforces a setting. Lucy asks whether the Mac is protected, passes it if so, and has a stricter reading for companies: `require_profiles = yes`. Lucy isn't affiliated with CIS, and CIS hasn't approved or certified her or her results.

</details>

<details>
<summary><b>Tests</b></summary>
<br>

```
zsh -f tests/cis-test.zsh       # a good and a bad answer for all 97 rules
zsh -f tests/more-test.zsh      # the same for everything else
zsh -f tests/engine-test.zsh    # broken tools, the score, settings, the record and the schedule
zsh -f tests/mutate.zsh         # makes each check lie, and expects the tests above to notice
```

`tests/real-mac-test.zsh` breaks a real Mac on purpose and checks that Lucy notices. It only runs on a throwaway virtual machine, and GitHub runs it for each pull request.

</details>

## Licence and credit

Lucy Looks is free to use, change and share under the [Apache License 2.0](LICENSE). She comes without any warranty.

Rule names and some commands come from NIST's [macOS Security Compliance Project](https://github.com/usnistgov/macos_security) and stay under its licence, CC BY 4.0. [NOTICE](NOTICE) has the details, and it also travels inside the app.
