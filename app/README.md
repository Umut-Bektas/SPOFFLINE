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

Windows executable (requires Windows and the Visual Studio C++ desktop
workload):

```powershell
cd app
flutter pub get
flutter build windows --release
```

Distribute the complete
`app/build/windows/x64/runner/Release/` directory, not only the `.exe`; it
contains the native media libraries and other runtime files.

The GitHub Actions workflow builds and uploads both target bundles on pushes,
pull requests, and manual runs.
