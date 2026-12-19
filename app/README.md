# spoffline MVP

The first prototype is a local-only MP3/MP4 player. Add files from the device,
play/pause/seek, move through the library queue, and remove entries. Windows
can also scan a selected folder and its subfolders. The library stays on the
device; no account or network connection is used.

On Android, imports are copied to app-private storage so they remain available
offline. This uses additional storage space. On Windows, the library references
files in their existing locations and does not move or delete the originals.
MP3/MP4 codec support depends on the platform.

## Build

Install Flutter 3.50.3 or later on the stable channel.

Android APK (requires the Android SDK and Java 17):

```sh
cd app
flutter pub get
flutter test
flutter build apk --release
```

The APK is written to
`app/build/app/outputs/flutter-apk/app-release.apk`. The prototype uses
Flutter's debug signing configuration; configure a private release key before
publishing it to an app store.

Windows installer (requires Windows, the Visual Studio C++ desktop workload,
and Inno Setup 6):

```powershell
cd app
flutter pub get
flutter build windows --release
$version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*(\S+)').Matches[0].Groups[1].Value.Split('+')[0]
& "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" "/DAppVersion=$version" installer.iss
```

The single-file installer is written to `app/build/installer/`. It installs
the app and runtime libraries for the current Windows user, adds a Start Menu
shortcut, and offers an optional desktop shortcut. The installed files can be
removed using Windows' installed-apps settings.

The installer is not code-signed, so Windows SmartScreen may show a warning
for testers. The GitHub Actions workflow builds and uploads the installer on
pushes, pull requests, and manual runs. Download the
`spoffline-windows-installer` artifact, extract the artifact ZIP, and share the
`spoffline-setup-<version>.exe` file with testers.
