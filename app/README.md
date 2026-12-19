# spoffline MVP

The first prototype is a local-only MP3/MP4 player. Select a file to add it to
the library and start playback immediately. Play/pause/seek, move through the
library queue, and remove entries. The library remembers the last-played item
and playback position across app restarts, reopening it paused so playback
doesn't start unexpectedly. Windows can also scan a selected folder and its
subfolders. The library stays on the device; no account or network connection
is used.

On Android, imports are copied to app-private storage so they remain available
offline. This uses additional storage space. On Windows, the library references
files in their existing locations and does not move or delete the originals.
The Android import copy remains in app-private storage; the original file is
left where it was selected.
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
Flutter's debug signing configuration when built locally. Locally built APKs
cannot update the persistently signed APKs produced by CI.
Language, light/dark mode, and the editable three-color theme are stored on the
device. Open Options to set primary, accent, and background colors with HEX
values, RGB sliders, or direct RGB channel entry, or to manually check for an
update. Windows also has a unified library layout with collapsible music and
video playlist navigation, custom playlist images, editable playlist and song
names, and a switch back to the classic layout. Android keeps its existing
responsive library layout. On Android, the app
opens the official APK download and the user approves the installation.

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
for testers. The GitHub Actions workflow builds and uploads the Windows
installer on branch pushes, pull requests, and manual runs. Android APKs are
built only for pull requests, manual runs, and version tags when the persistent
signing key is configured; normal Windows-only branch pushes do not create an
APK. The persistent key is required for subsequent APK builds to install as
updates instead of being rejected as a different app. Artifact names include
the app version and workflow run number, for example
`spoffline-windows-installer-v1.2.0-build-<run>`.

## Publishing updates

The app checks the latest GitHub release at startup and from Options. This
contacts GitHub and requires internet access; no library or playback data is
sent, and an unavailable connection does not prevent local playback. To publish
an update, bump the app version in `pubspec.yaml`, push a
matching `v<version>` tag (for example, `v1.2.0`), and let the release workflow
build and attach `spoffline-windows-setup.exe` and `spoffline-android.apk`.

Before building downloadable Android APKs or publishing Android updates,
configure these repository Actions secrets with one persistent private signing
key. Never commit the keystore to the repository:

- `ANDROID_KEYSTORE_BASE64`: base64-encoded upload keystore.
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`
- `ANDROID_STORE_PASSWORD`

Generate the key locally with `keytool`, then add its base64-encoded keystore
and credentials as repository Actions secrets. For example:

```sh
keytool -genkeypair -v -keystore spoffline-upload.jks -keyalg RSA \
  -keysize 2048 -validity 10000 -alias spoffline
base64 -w 0 spoffline-upload.jks | gh secret set ANDROID_KEYSTORE_BASE64 \
  --repo Umut-Bektas/SPOFFLINE
gh secret set ANDROID_KEY_ALIAS --repo Umut-Bektas/SPOFFLINE
gh secret set ANDROID_KEY_PASSWORD --repo Umut-Bektas/SPOFFLINE
gh secret set ANDROID_STORE_PASSWORD --repo Umut-Bektas/SPOFFLINE
```

The `gh secret set` commands read each value from standard input. Keep the
keystore and passwords private and backed up; Android only accepts in-place
updates signed with the same key. Previously distributed CI test APKs used
temporary debug keys and cannot be updated in place; uninstall one of those
once before installing the first APK signed with this persistent key. That
uninstall removes app-private media and settings.
