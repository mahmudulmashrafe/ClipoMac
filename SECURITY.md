# ClipoMac security review

Reviewed before public launch, December 2026. This covers how ClipoMac protects clipboard history, what was fixed in this review, and what a release still needs.

## How your data is protected

| Area | Protection |
|---|---|
| Encryption | AES-256-GCM (Apple CryptoKit). Every file gets a fresh random nonce. GCM also detects any change to a file, so tampered data is rejected instead of being read. |
| Key | Random 256-bit key, created on first launch and stored only in the macOS Keychain (`ThisDeviceOnly`). It is never written to the vault folder, so copying the folder to another Mac, a USB drive or a cloud folder exposes nothing. |
| Files | Vault folder is `700`, files are `600` (only your user account can open them). Writes are atomic, so a crash can't leave a half-written file. |
| Network | ClipoMac makes no network connections at all: no analytics, no updates check, no cloud. Nothing leaves the Mac. |
| Passwords | Skips clipboard items marked secret (the nspasteboard.org markers used by 1Password, Bitwarden, KeePassXC and others), and anything copied while a password manager, Keychain Access or the Passwords app is in front. |
| Screen capture | The history panel is hidden from screenshots, screen recordings and screen sharing by default (Settings → Privacy). |
| Code integrity | Built with the hardened runtime, which stops other programs injecting code into ClipoMac or reading its memory with a debugger. |
| Permissions | Accessibility is only requested if you turn on "Paste after picking". The global shortcut (⇧⌘V) needs no permission. |

## Fixed in this review

1. **Encrypted files are now bound to their file names** (format v2, `CMV2` header with authenticated data). Before, someone with access to your files could swap two encrypted images or put an old history file back, and the app would accept it. Now any swap, rename or replay fails to decrypt. Older files are still read, and are rewritten in the new format on the next save.
2. **"Reset vault" deletes only ClipoMac's files.** It used to delete the whole folder, which could remove unrelated files if you had picked an existing folder called "ClipoMac".
3. **Password managers are excluded by app, not only by marker.** Some password managers don't mark their clipboard items; anything copied while they are in front is now skipped.
4. **Huge clipboard text (over 2 MB) is skipped**, so pasting a giant log file can't slow the app down or bloat the vault.
5. **The vault folder is recreated if it disappears** while ClipoMac is running, instead of locking the app with a storage error.
6. **Hidden from screen capture by default**, with a switch to turn it off.
7. **Hardened runtime** turned on for every build.
8. **Clipboard privacy setting detected.** Newer macOS versions let people block apps from reading the clipboard. If macOS blocks ClipoMac, it now says so with a button to open the setting, instead of silently saving nothing.

## Known limits (true of every clipboard manager)

- Anything on the clipboard can be read by other apps while it is there. ClipoMac protects the saved history, not the live clipboard.
- Malware already running as your user account with your Keychain unlocked could ask the Keychain for the key. macOS will show a prompt for any app other than ClipoMac.
- "Hide from screenshots" uses macOS's window sharing setting. Recent macOS versions honour it for normal screenshots and screen sharing, but some capture tools may not.
- Universal Clipboard: items copied on your iPhone and pasted on the Mac are recorded like any other copy.

## Before a public launch

- [ ] **Apple Developer Program** membership (USD 99 / year). Without it, every person who downloads ClipoMac sees "Apple could not verify ClipoMac is free of malware" and has to approve it in System Settings.
- [ ] Create a **Developer ID Application** certificate in Xcode → Settings → Accounts.
- [ ] Store notarization credentials once:
  `xcrun notarytool store-credentials clipomac-notary --apple-id you@example.com --team-id TEAMID1234 --password <app-specific password>`
- [ ] Build the release .dmg:
  `DEVELOPER_ID="Developer ID Application: Your Name (TEAMID1234)" NOTARY_PROFILE=clipomac-notary UNIVERSAL=1 ./make-dmg.sh`
  This signs with a secure timestamp, notarizes with Apple, staples the ticket and checks the result with Gatekeeper.
- [ ] Test the notarized .dmg on a second Mac (or a new user account): install, copy text and an image, restart, confirm history is still there and no warnings appear.
- [ ] Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist` for each release.
- [ ] Publish a short privacy statement: "ClipoMac stores your clipboard history only on your Mac, encrypted, and never sends anything over the internet."
