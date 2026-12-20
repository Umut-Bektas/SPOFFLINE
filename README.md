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
editable track names. The classic desktop layout remains available in Options
and includes the same collapsible playlist sidebar.
Update checks need internet access but do not block local playback; Android
downloads the official APK and asks the user to approve installation.

## Published releases and test builds

The app's update checker reads the latest public GitHub Release:
[Download the latest release](https://github.com/Umut-Bektas/SPOFFLINE/releases/latest).
The app downloads a selected update itself; Android then asks the user to
approve installation, and Windows silently upgrades the existing installation
after the app exits.
This page lists the most recently published release.
Ordinary code changes do not publish a release; publishing is reserved for an
explicit `UPLOAD AS NEW RELEASE` request. Version-tag releases from the current
workflow publish the Windows installer, portable ZIP, and persistently signed
Android APK. All Android signing secrets must be configured before a release
tag is pushed. Windows installers are currently unsigned; SmartScreen may show
a warning.
Windows CI artifacts from branch, pull-request, and manual runs are test builds.

The [Build Windows and Android workflow page](https://github.com/Umut-Bektas/SPOFFLINE/actions/workflows/build.yml)
also contains CI test artifacts. Those artifacts are not published releases.
Open the newest successful `main` run and download the versioned Windows
artifact. Pull requests and manual runs validate Android without receiving the
signing key. Current version-tag builds publish these release assets:

- `spoffline-windows-installer-v<version>-build-<run>`: extract the ZIP and run
  the setup executable.
- `spoffline-windows-portable-v<version>-build-<run>`: extract the ZIP and run
  `spoffline.exe` directly; keep the accompanying runtime files and `data`
  folder together.
- `spoffline-android-apk-v<version>-build-<run>`: signed APK artifact for the
  Android update asset.

Open `app/` for the application and its build instructions. See
[memory-bank/progress.md](memory-bank/progress.md) for milestone status and
[INSTRUCTIONS.md](INSTRUCTIONS.md) for the complete product specification.
