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
Language, light/dark mode, layout, and the editable three-color theme are
stored on the device. The new **spoffline** workspace is the default for new
installations on Windows and Android. It provides Home, Playlists, and Settings
views, live library and playlist search, playlist management, responsive
navigation, and a persistent player with an animated Now Playing panel.
Settings lets users switch between spoffline and the previous layouts: Classic
is available on both platforms, and Unified is available on Windows. The
spoffline Settings view also keeps the existing language, appearance, theme,
logo tint (Windows), and update controls. Existing Classic selections are
migrated; other existing users can select their preferred layout at any time.

The Windows Unified layout has collapsible music and video playlist navigation,
custom playlist images, editable playlist and song names, and a switch back to
Classic. The Classic Windows layout has a collapsible playlist sidebar, with
video entries styled as a compact MP4 list. Windows video playback uses the
main viewing area with built-in player controls and a visible video selector,
without the app's duplicate playback controls. The Classic Android layout
keeps its responsive touch layout with music/video filters, playlist
navigation and management, custom playlist images, editable media names, and
a visible video list; video playback uses built-in controls without duplicate
app controls.

Android downloads updates to temporary storage and opens the package
installer; it may first require allowing installs from spoffline in system
settings, and the user must approve the install. Windows downloads the
installer in-app, exits, and runs an in-place silent upgrade without opening
the setup wizard. The installer shows progress and launches spoffline again
when complete.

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

For quick testing without installing, run the executable from the complete
Flutter release folder:

```powershell
.\build\windows\x64\runner\Release\spoffline.exe
```

Keep `spoffline.exe`, `flutter_windows.dll`, the plugin DLLs, and the `data`
directory together; the executable is not standalone. Windows CI packages that
entire folder into a versioned portable ZIP, so testers can download and extract
it without running the installer.

Windows installers are not code-signed, so SmartScreen may show a warning.
Update and Inno Setup logs are saved under
`%LOCALAPPDATA%\spoffline\update-logs`; on failure, the app displays the log
locations and attempts to reopen the existing version. Windows updates reuse
the existing installation directory and do not show the Inno Setup wizard.

The GitHub Actions workflow builds and uploads the Windows installer on branch
pushes, pull requests, and manual runs. Android analysis and tests run on pull
requests and manual runs without access to the signing key. Version-tag builds
publish the Windows installer, portable ZIP, and persistently signed Android
APK. All four Android signing secrets must be configured before creating a
release tag; the release fails rather than publishing only a subset of platform
assets. The persistent key is required for Android APK updates to install
instead of being rejected as a different app.
Artifact names include the app version and workflow run number, for example
`spoffline-windows-installer-v1.3.4-build-<run>`.
The matching
`spoffline-windows-portable-v1.3.4-build-<run>` artifact contains the portable
ZIP with the executable and all required runtime files. Authorized Windows
releases include the installer, portable ZIP, and signed Android APK.

## Publishing updates

The app checks the latest GitHub release at startup and from Options. This
contacts GitHub and requires internet access; no library or playback data is
sent, and an unavailable connection does not prevent local playback.
The repository and its releases must be public because the app checks GitHub
without credentials. If the repository is private or has no published release,
GitHub returns no public release and the app reports that update checking is
unavailable; it does not claim that the installed app is up to date. Do not
embed a GitHub token in the app.

Only an explicit maintainer request using the exact phrase
`UPLOAD AS NEW RELEASE` authorizes publishing. Mentioning that phrase in
discussion or documentation does not publish anything. Unless another version
is requested, increment the patch component in `pubspec.yaml` (and keep the
build number increasing), update `CHANGELOG.md`, run analysis/tests, and create
a matching `v<version>` tag. The tag workflow publishes the Windows installer,
portable ZIP, and persistently signed Android APK. The update service consumes
the Android asset named `spoffline-android.apk`; Windows consumes
`spoffline-windows-setup.exe`. Never create a partial release manually.

Before building Android APKs, confirm that all four repository Actions secrets
are configured; never commit the keystore or disclose secret values:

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
