# spoffline

**spoffline** is a niche, bloat-free, highly customizable, FOSS music and video
player built for local-first, offline-capable listening.

## Vision and principles

- Free and open source: no ads, monetization, telemetry, or tracking.
- Accountless and local-first: no login or cloud account; user data stays on
  the device.
- Selective by design: optional themes, language packs, and modules can be
  declined during setup.
- Customizable from approachable color controls through sandboxed HTML/CSS
  themes.
- Offline-capable playback for local media and permitted downloads.

## Planned platforms

- Windows setup installer (`.exe`)
- Linux (`.AppImage`, `.deb`)
- Android (`.apk`), including theme-matching home-screen widgets

The initial application is being built with Flutter/Dart for Windows and
Android. See `memory-bank/techContext.md` for the stack decision and MVP scope.

## Foundation documents

- [Development specification and instructions](INSTRUCTIONS.md)
- [Changelog](CHANGELOG.md)
- [Project brief](memory-bank/projectbrief.md)
- [Product context](memory-bank/productContext.md)
- [System patterns](memory-bank/systemPatterns.md)
- [Technology context and API inventory](memory-bank/techContext.md)
- [Active context](memory-bank/activeContext.md)
- [Progress and milestones](memory-bank/progress.md)

## MVP

The first prototype focuses on local MP3/MP4 files, offline playback, a
persistent library, and responsive English/Turkish controls. It does not
require an account or network connection. Android imports are stored inside the
app so they remain available offline; Windows uses the selected local files in
place. Language and light/dark theme are available under Options. On startup,
the app checks GitHub Releases for an update, and users can check again from
Options. The Easy theme builder offers editable primary, accent, and background
colors using HEX values, RGB sliders, or direct RGB channel entry. Language and
theme settings persist locally. The Windows app has a unified library workspace
with collapsible music/video playlist navigation, custom playlist artwork, and
editable track names. The classic desktop layout remains available in Options.
Update checks need internet access but do not block local playback; Android
downloads the official APK and asks the user to approve installation.

## Published releases and test builds

The app's update checker reads the latest public GitHub Release:
[Download the latest release](https://github.com/Umut-Bektas/SPOFFLINE/releases/latest).
This page stays empty until the first release has completed successfully.
Ordinary code changes do not publish a release; publishing is reserved for an
explicit `UPLOAD AS NEW RELEASE` request, and every release must contain both
the Windows installer and signed Android APK.

The [Build Windows and Android workflow page](https://github.com/Umut-Bektas/SPOFFLINE/actions/workflows/build.yml)
also contains CI test artifacts. Those artifacts are not published releases.
Open the newest successful `main` run and download the versioned Windows
artifact. Pull requests and manual runs validate Android without receiving the
signing key; Android APKs are produced only for version-tag releases:

- `spoffline-windows-installer-v<version>-build-<run>`: extract the ZIP and run
  the setup executable.
- `spoffline-android-apk-v<version>-build-<run>`: extract the ZIP and install
  the APK. APK artifacts are created only after the persistent Android signing
  key is configured in repository Actions secrets. Earlier test APKs used
  temporary signing keys and must be uninstalled before installing a
  persistently signed build.

Open `app/` for the application and its build instructions. See
[memory-bank/progress.md](memory-bank/progress.md) for milestone status and
[INSTRUCTIONS.md](INSTRUCTIONS.md) for the complete product specification.
