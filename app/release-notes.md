A read-only security check for your Mac. This is a draft version, and nobody outside the project has reviewed it yet.

**Needs macOS 26.** Built for Apple and Intel Macs, though it hasn't been run on an Intel one.

1. Download `Lucy-Looks-….dmg`. To check that it arrived undamaged, compare `shasum -a 256 ~/Downloads/Lucy-Looks-*.dmg` in Terminal with the `.sha256` file.
2. Open it, and drag Lucy into Applications.
3. Open Lucy. macOS says it can't check her for malware, because she has no paid Apple certificate. Choose **Done**.
4. Go to System Settings, Privacy & Security, scroll down, and choose **Open Anyway**.
5. In Lucy, choose **Set up Lucy**.

macOS asks for your password so she can install her checks, so only do this if you trust this repository. You can also read the code and build her yourself. Then macOS doesn't warn you.
