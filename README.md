<div align="center">
  <img src="Resources/AppIcon.png" width="112" alt="uxuist app icon" />
  <h1>uxuist</h1>
  <p><strong>Your apps. Your library. Your Mac.</strong></p>
  <p>A native macOS utility for rediscovering previously acquired iPhone and iPad apps,<br> downloading original IPA packages and managing a personal local archive.</p>
  <p>
    <img alt="Version" src="https://img.shields.io/badge/version-0.1.2%20beta-242424?style=flat-square" />
    <img alt="macOS" src="https://img.shields.io/badge/macOS-13%2B-242424?style=flat-square" />
    <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square" />
    <img alt="Architecture" src="https://img.shields.io/badge/architecture-arm64%20%2F%20x86__64-242424?style=flat-square" />
  </p>
  <p><strong>English</strong> · <a href="README.ru.md">Русский</a></p>
  <img src="assets/demo.gif" width="960" alt="Animated walkthrough: purchase history, App ID recovery, IPA archive and USB installation" />
  <p><sub>Illustrative UI walkthrough based on v0.1.2 source code, using fictional data. Not a recording of a live Apple session or a successful device installation.</sub></p>
</div>

## Why uxuist?

An app can disappear from the App Store long before you stop needing it. If you previously acquired it, Apple may still make its package available for download. uxuist brings purchase history, version lookup, IPA downloads and USB installation into one focused desktop interface — without having to assemble command-line arguments yourself.

It is designed for **your own Apple Account and your own app library**, not as an alternative app store or a way to bypass Apple's licensing restrictions.

## Features

| | Capability |
| :-- | :-- |
| **Personal library** | Browse paginated purchase history for iPhone or iPad; search the loaded entries by name, ID or bundle identifier. |
| **Restore by ID** | Enter a numeric App Store ID or paste an old Apple App Store URL. |
| **Version lookup** | Request available build identifiers and choose a specific build when Apple still serves it. |
| **IPA archive** | Download original packages, import existing IPA files and reveal the local library in Finder. |
| **USB installation** | Discover trusted iOS/iPadOS devices and request installation of a selected IPA. |
| **Apple Account** | Sign in through ipatool's Terminal prompt, check the session and sign out. |

## Under the hood

uxuist is a native **Swift / SwiftUI** application with AppKit integration. It uses a small Foundation-based engine to orchestrate existing command-line tools rather than reimplement Apple's private store interfaces or device protocols.

```mermaid
flowchart LR
    UI[SwiftUI interface] --> VM[ObservableObject model]
    VM --> E[Foundation engine]
    E --> I[ipatool]
    I <--> A[Apple App Store services]
    I --> L[(Local IPA archive)]
    E --> L
    E --> D[libimobiledevice / ideviceinstaller]
    D <--> P[iPhone / iPad via USB]
    L -. selected IPA .-> D
    UI -. login script / Terminal .-> I
```

| Layer | Implementation |
| :-- | :-- |
| UI | `NavigationSplitView`, SwiftUI tables, pickers and dialogs; AppKit file selection and Finder integration |
| State | `@MainActor` `ObservableObject` with `@Published` properties |
| Execution | Foundation `Process` with explicit arguments; background tasks for long-running work |
| Store access | [ipatool](https://github.com/majd/ipatool): authentication, purchase history, versions and downloads |
| Device access | [libimobiledevice](https://github.com/libimobiledevice/libimobiledevice) and [ideviceinstaller](https://github.com/libimobiledevice/ideviceinstaller) |
| Storage | `~/Library/Application Support/AppRestore/IPA` (legacy path retained for compatibility) |
| Packaging | Local `swiftc` compilation, `.app` bundle, ICNS icon and ad hoc signing |

The engine parses JSON-line output, validates App Store identifiers, normalizes archive filenames and moves non-empty downloads from a temporary staging directory into the local archive. Error handling covers common authentication, licensing, availability and device-trust failures.

## Getting started

**Requirements:** macOS 13+ deployment target, Apple Silicon or Intel, Apple Command Line Tools, and [Homebrew](https://brew.sh/). Current Homebrew packages or SDKs may require a newer macOS release. For USB installation, use an unlocked, trusted iPhone or iPad.

Download or clone this repository, then open Terminal in its root directory:

```bash
# Install Apple developer tools if necessary
xcode-select --install
```

After the tools are installed (skip that command if already installed), run:

```bash
bash Setup.command
```

The setup script asks before installing dependencies with Homebrew, then compiles and opens `Build/uxuist.app`. For subsequent builds:

```bash
bash Build.command
```

The build is local to your Mac's architecture and ad hoc signed, not notarized. There is no prebuilt DMG in this source package. See the [detailed Russian guide](docs/guide-ru.md) for troubleshooting and migration from AppRestore.

### Workflow

1. In **Apple Account**, open the Terminal sign-in prompt and complete authentication, including 2FA if requested. Return to uxuist and check the session.
2. In **Мои приложения**, choose iPhone or iPad and refresh purchase history. Alternatively, enter an App ID or old URL in **Восстановить по ID**.
3. Choose the latest available package or request build IDs, then download the IPA into your archive.
4. Open **Архив IPA**, connect a trusted device over USB, select the IPA and confirm installation. Verify the app launches on the device.

The current UI is in Russian. Existing app data should be backed up before installing over an existing version or attempting a downgrade.

## Privacy & limitations

- Credentials are entered in ipatool's interactive Terminal prompt, not in the SwiftUI app or in command-line password arguments supplied by uxuist. Authentication and session storage are handled by ipatool.
- There is no uxuist backend or telemetry implementation in this source version. Apple service requests are made through ipatool.
- Downloads do not request new purchases (`--purchase` is not used). No DRM bypass, jailbreak, signature bypass or IPA re-signing is implemented.
- Prior acquisition is **not a guarantee** of availability: Apple may remove packages, reject a session or restrict downloads. An archived IPA is not a backup of app data and does not guarantee future installation or launch.
- Purchase history is server-dependent. Delisted apps are not automatically classified; version IDs are not mapped to marketing version numbers. iOS may reject a package because of licensing, signing, compatibility or downgrade restrictions.

## Project layout

```text
.
├── Sources/AppRestore/
│   ├── AppRestore.swift      # SwiftUI views and application state
│   └── Core.swift            # CLI integration, parsing and file operations
├── Resources/                # App icon, Info.plist and login script
├── Tests/main.swift          # Core logic checks
├── assets/                   # Illustrative animated walkthrough and still
├── docs/guide-ru.md          # Detailed setup and troubleshooting
├── Setup.command
└── Build.command
```

### Development status

**0.1.2 beta.** Core logic has 11 local checks covering identifier validation, JSON parsing, purchase metadata, safe filenames and server error mapping.

```bash
swiftc Sources/AppRestore/Core.swift Tests/main.swift -o /tmp/uxuist-tests
/tmp/uxuist-tests
```

Full macOS GUI integration, Apple authentication and physical-device installation have not been independently verified by the authoring environment. Compatibility depends on installed CLI versions; the implementation targets ipatool 2.8.1 and ideviceinstaller's modern `install PATH` interface.

Potential next steps (not implemented): English UI localization, improved build metadata, integration testing on macOS and more detailed progress reporting.

## Acknowledgements

Built around the independent projects [ipatool](https://github.com/majd/ipatool), [libimobiledevice](https://github.com/libimobiledevice/libimobiledevice), [ideviceinstaller](https://github.com/libimobiledevice/ideviceinstaller) and [Homebrew](https://brew.sh/). Dependencies are installed separately; their own licenses apply.

uxuist is an independent project and is not affiliated with Apple or iMazing. A license for uxuist itself has not yet been specified.

---

<div align="center"><sub>uxuist · Personal app library for macOS</sub></div>
