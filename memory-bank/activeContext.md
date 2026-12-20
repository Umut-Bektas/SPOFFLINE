# Active Context

## Current phase

**MVP delivery.** The Flutter/Dart app has local MP3/MP4 import and playback,
a persistent offline library, and responsive English/Turkish UI. The Android
APK has been built and verified locally. A Windows setup installer is
successfully built on the Windows CI runner; it cannot be compiled on this
Linux host.
Remote APIs and other nonessential planned features are not part of this
prototype.
The app now persists language/theme settings, provides an Easy three-color
HEX/RGB theme builder, and checks GitHub Releases at startup and on demand from
Options. The app downloads trusted update files into temporary storage with
progress and cancellation. The now-playing track opens a full-screen player
with seeking and playback navigation. Android uses system volume controls;
Windows desktop has one player volume slider.
Android hands the APK to its package installer; Windows exits and silently
upgrades the existing installation, then restarts the app. Version-tag releases
require the configured Android signing keystore in GitHub Actions secrets.
Windows installers are currently unsigned; the updater records local
update/installer logs and attempts to reopen the existing version on failure.

## Confirmed decisions

- Project name is `spoffline`.
- Target platforms are Windows (`.exe`), Linux (`.AppImage`, `.deb`), and
  Android (`.apk`).
- Product is FOSS, free, ad-free, without monetization or telemetry/tracking;
  it is local-first and accountless.
- Optional themes, extra language packs, and modules must be selectable during
  setup.
- Theme customization has easy color-builder and sandboxed HTML/CSS modes.
- Flutter/Dart is selected for the MVP; see [techContext.md](techContext.md)
  for justification and trade-offs.
- **Ignore `spotifyclone/` completely. Do not read, copy, or reuse anything
  from it. Keep it explicitly ignored.**

The full product specification remains in [INSTRUCTIONS.md](../INSTRUCTIONS.md).
Planned service integrations, sandboxed HTML/CSS themes, selective optional
content, and Android widgets require separate design and are outside the
current MVP.

