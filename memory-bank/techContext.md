# Technology context

- **Framework:** Flutter with Dart.
- **Platforms:** Windows desktop and Android.
- **Playback:** `media_kit` and its video/platform codec packages.
- **Local storage:** app preferences and platform-local files.
- **Windows packaging:** Inno Setup installer and portable ZIP containing the
  complete Flutter Release directory.
- **Android packaging:** APK; published update APKs use the configured
  persistent signing key.
- **Updates:** Public GitHub Releases. Windows runs the installer; Android
  opens the system package installer for user approval.

Linux builds and online media integrations are not currently implemented.
