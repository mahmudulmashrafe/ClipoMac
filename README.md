# ClipoMac

A small, native macOS menu bar app that keeps your clipboard history encrypted on disk.

## Features

- **Menu bar app**: no Dock icon. Click the clipboard icon, or press **⇧⌘V** in any app.
- **Encrypted storage**: every clip is sealed with **AES-256-GCM** (Apple CryptoKit). The key is created on first launch and kept in your **macOS Keychain**, never in the folder.
  - Folder: `~/Library/Application Support/ClipoMac/` (permissions `700`, files `600`)
  - `history.vault` holds the encrypted index of text clips, and each image is a separate encrypted `.blob` file
- **Text, images and files** (files copied in Finder are stored as their paths)
- **Search**, with the app each clip came from and when you copied it
- **Pin** clips so they're never auto-deleted
- **Duplicates**: copying the same thing again moves it to the top instead of adding a second entry
- **Keyboard control**: ↑/↓ to move, ↩ to copy, ⌘1–⌘9 to pick quickly, ⌘P to pin, ⌘⌫ to delete, Esc to close
- **Auto-paste** (optional): picking a clip also pastes it into the app you were in. This needs Accessibility permission.
- **Privacy**: it skips items that password managers mark as concealed (1Password, Bitwarden, KeePassXC and others), and has a one-click pause button
- **Limits**: keep up to 50 to 1000 clips, and auto-delete after 1, 7, 30 or 90 days
- **Launch at login**, Clear history, and Show vault folder in Finder

## Build the installer (.dmg)

You need macOS 13 Ventura or later and Apple's command line tools:

```bash
xcode-select --install        # once
cd ClipoMac
./make-dmg.sh                 # → build/ClipoMac.dmg
```

## Download & Install
1. Download **ClipoMac.dmg** from the [Releases](https://github.com/mahmudulmashrafe/ClipoMac/releases) page.
2. Double-click **ClipoMac.dmg**, then double-click **Install ClipoMac**.
3. If macOS shows **"Install ClipoMac" Not Opened**:
   - Click **Done** on the popup.
   - Open **System Settings → Privacy & Security** and scroll down to **Security**.
   - Click **Open Anyway** next to *"Install ClipoMac" was blocked*, then confirm with your Mac password or Touch ID.

   ![How to open Install ClipoMac via System Settings](Design/gatekeeper-open-anyway.png)

The setup assistant will guide you through:
   - **Introduction**: what ClipoMac does, the version, and the developer (Mahmudul Mashrafe)
   - **Location & Options**: where to install the app (/Applications or ~/Applications), where to keep the encrypted history, and options (open at login, save images, skip passwords)
   - **Installation**: copies the app and creates the vault folder
   - **Summary**: click **Open ClipoMac**. The installer disk ejects itself.

Running the installer again later updates the app. The old version goes to the Trash.

### Using it
- Click the paperclip in the menu bar, or press **⇧⌘V**. Click the paperclip again (or press Esc) to close.
- Right-click the paperclip for a quick menu: Pause, Settings, About, Quit.
- To place the icon next to Wi-Fi, hold **⌘** and drag it.

### Signing and password prompts
`build.sh` creates a local signing certificate called "ClipoMac Local Signing" the first time you build (macOS may ask for your login password once to trust it). Every build after that is signed with the same certificate, so when macOS asks to let ClipoMac use the Keychain and you click **Always Allow**, it stays allowed across logins and updates. The same goes for Accessibility. To use the old throwaway signature instead, run `ADHOC=1 ./build.sh`.

### First launch prompts
- **Keychain**: click **Always Allow** so ClipoMac can use its encryption key.
- **Accessibility**: only needed if you turn on "Paste after picking".
- If you downloaded the .dmg rather than building it yourself, macOS may block it at first: go to System Settings → Privacy & Security → **Open Anyway**.

## Security notes
See **SECURITY.md** for the full security review and the launch checklist (Developer ID signing and notarization).
- The vault folder only contains encrypted files (`history.vault`, `*.blob`) plus a plain `About this folder.txt`. Opening the encrypted files shows unreadable data. That's expected: your clips are visible only inside ClipoMac.
- Clips are decrypted only in memory, when you open the history.
- If the Keychain key is denied or missing, ClipoMac **never overwrites** your existing history. It shows Retry and Reset vault buttons instead.
- **Reset vault** deletes the folder and the key. There is no way to undo it.
- Anything in your clipboard is still visible to other apps while it's on the clipboard. Encryption protects the saved history at rest.

## Project layout
```
Package.swift
Resources/Info.plist          LSUIElement = menu-bar-only app
Sources/ClipoMac/
  ClipoMacApp.swift          entry point, preference keys
  AppDelegate.swift           status item, panel, keyboard, auto-paste
  ClipStore.swift             clipboard monitoring, limits, encrypted persistence
  Vault.swift                 Keychain key + AES-GCM
  ClipItem.swift              data model
  HotKey.swift                global ⇧⌘V shortcut (Carbon)
  ClipPanel.swift             translucent drop-down panel
  ContentView.swift           history list, rows, footer
  SettingsView.swift          settings page
  SetupWizard.swift           install assistant UI
  Installer.swift             copies the app into Applications
  StorageLocation.swift       vault folder choice
build.sh
```
