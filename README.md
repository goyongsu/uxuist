<div align="center">
  <img src="Resources/AppIcon.png" width="112" alt="uxuist icon">
  <h1>uxuist</h1>
  <p><strong>Your apps. Your library. Your Mac.</strong></p>
  <p>Personal iPhone, iPad and Apple Watch app restoration and a local IPA archive for macOS.</p>
  <p><strong>v0.2.3 beta</strong> · macOS 13+ deployment target · Apple Silicon / Intel · SwiftUI</p>
  <p><a href="README.ru.md">Русская инструкция</a> · <a href="docs/guide-ru.md">Руководство</a> · <a href="docs/index.html">Сайт</a> · <a href="RELEASE-GUIDE.ru.md">Публикация релиза</a></p>
  <img src="assets/demo-0.2.3.gif" width="960" alt="Illustrative walkthrough: restore a full IPA on iPhone, then let the system install its Watch companion">
  <p><sub>Illustrative interface reconstruction with fictional data, not a recording of an installation.</sub></p>
</div>

## What's new in 0.2.3 beta

- **iPhone-first Watch restoration.** For an iPhone IPA containing a Watch companion, the app recommends installing the whole original package on the paired iPhone and letting Apple's Watch app handle the companion.
- Direct Watch installation via Xcode is now an optional, expandable advanced section. The Watch-only IPA route remains available.
- Explicit **Check launch** action with a FairPlay-specific error message. A successful install or an accepted launch request does not prove that the app runs.
- Updated documentation and demo.

Field result from the maintainer using **0.2.2**: a direct transfer succeeded at installation but failed on launch with FairPlay. Reinstalling the full iPhone IPA via uxuist, followed by automatic Watch companion installation, restored a working app on an Apple Watch Series 11. This is one verified user case, not a guarantee for other apps or a physical-device test of 0.2.3.

## Features

| Capability | Description |
|---|---|
| Personal library | Browse paginated purchase history and search loaded items; experimental watchOS store access. |
| Restore by ID | Use a numeric App Store ID or previous official Store URL. |
| Version lookup | Request available build IDs from Apple. |
| IPA archive | Download previously acquired apps or import existing original packages. |
| USB install | Install a compatible original iOS/iPadOS IPA on a trusted device. |
| Apple Watch | Inspect embedded Watch app metadata; prefer installing the full iPhone IPA; optional CoreDevice direct installation and launch diagnostic. |
| Apple Account | Sign in through ipatool's Terminal prompt, check the session, or revoke it. |

## Install

The project targets macOS 13+ and Apple Silicon/Intel. Current SDKs and Homebrew dependencies may require newer macOS. Requirements: Apple Command Line Tools, Homebrew, a valid Apple Account for Store access, and a trusted USB-connected device for iPhone/iPad installation.

Download a release's source bundle, extract it, and from the extracted `uxuist` directory run:

```bash
bash Setup.command
```

The script asks before installing Homebrew dependencies. It builds and opens `Build/uxuist.app`. For subsequent builds with dependencies installed:

```bash
bash Build.command
```

The Mac app is locally compiled and ad hoc signed, not notarized. Do not disable Gatekeeper globally. The full Xcode installation is **not required** for the usual iPhone-first restoration; only the optional direct Watch mode needs compatible Xcode and CoreDevice.

## Restore a Watch companion (recommended)

1. Use the same legitimate Apple Account that acquired the app. Pair the Watch to the iPhone normally.
2. On the iPhone, open Watch → My Watch → General and enable automatic app installation if desired.
3. In uxuist, choose/download/import the complete iPhone IPA. Select it in IPA Archive; confirm that it contains an embedded Watch component.
4. Connect and unlock the paired iPhone by USB, trust the Mac, and click the iPhone/iPad install button. Confirm replacement only after backing up app data.
5. Keep the Watch near the iPhone. Wait for the system to transfer the companion or look in Watch → My Watch → Apps → Available Apps and tap Install.
6. Verify that the application actually opens on both devices.

If it does not transfer, check the legitimate license, connectivity, compatibility, and the Watch app's available apps. Redownload through the App Store on the Watch if available. A separately distributed watchOS package cannot be sent to an iPhone as an iOS IPA.

## Advanced: direct Watch install

For a compatible signed package whose license permits launch. Expand the advanced Xcode section in IPA Archive, select the Watch component and discover the target in Xcode. Use the direct install button. The explicit Check launch action submits the selected bundle ID to CoreDevice. Verify the app remains open on the Watch; an accepted request is not a health check.

Full Xcode 15+ with support for the device's watchOS is required. With Xcode 27 and watchOS 27+, Device Hub offers wireless pairing; earlier systems use the paired iPhone route. Xcode may request Developer Mode on both devices. If the Watch has no Developer Mode menu, initiate pairing first. Confirm both devices' trust prompts, and use the read-only command:

```bash
xcrun devicectl list devices
```

If direct launch fails with **FairPlay**, the system has rejected the original protected executable. Do not modify signatures, encrypted contents, or licenses. Try the full iPhone IPA flow above (when a companion exists), or use Apple's legitimate distribution routes. There is no universal offline restoration guarantee.

## Updating

Quit old uxuist, extract the new source archive into a separate directory, then run `bash Build.command` (or `bash Setup.command` if dependencies are missing). The app's bundle ID and local IPA archive location are unchanged:

```
~/Library/Application Support/AppRestore/IPA
```

IPA archives contain app packages, not user data. Back up before replacing any installed app. No automatic uninstallation is performed.

## Architecture, privacy and limitations

Native SwiftUI/AppKit; a Foundation engine uses explicit process arguments to call [ipatool](https://github.com/majd/ipatool), [libimobiledevice](https://github.com/libimobiledevice/libimobiledevice), and [ideviceinstaller](https://github.com/libimobiledevice/ideviceinstaller). The optional companion proxy helper performs read-only Watch registry discovery; CoreDevice is used only for the advanced route. The app does not collect credentials, run its own server, purchase new apps, jailbreak, re-sign or decrypt IPA executables. Apple may refuse downloads, installation, or launch.

## Validation

17 Python unit tests for the extraction and CoreDevice routing/launch diagnostic passed on Linux with mocked device responses. Shell scripts passed syntax checks. The new SwiftUI release has not been compiled or run on macOS in the preparation environment; a Mac build and smoke test are required before public release. The user-confirmed iPhone-to-Watch path was tested on 0.2.2.

```bash
python3 Tests/test_watch_install.py -v
swiftc Sources/AppRestore/Core.swift Sources/AppRestore/Watch.swift Tests/main.swift -o /tmp/uxuist-tests && /tmp/uxuist-tests
```

Independent project, not affiliated with Apple or iMazing. External dependencies are installed separately and retain their own licenses.
