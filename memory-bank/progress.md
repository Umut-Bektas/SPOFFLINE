# Progress

## Milestones

- [x] Foundation: project vision, principles, and target platforms documented.
- [x] Foundation: repository README, ignore rules, and documentation structure
  established.
- [x] Foundation: full product requirements and API inventory recorded.
- [x] Foundation: implementation explicitly deferred; stack remains open.
- [x] Stack evaluation: selected Flutter/Dart for the Windows and Android MVP;
  rationale and trade-offs recorded in `techContext.md`.
- [x] MVP core: local MP3/MP4 library, playback, queue navigation, seeking,
  Android private-copy storage, and Windows folder scanning implemented.
- [x] MVP UI: responsive player/library layout and initial English/Turkish
  interface implemented.
- [x] Media selection starts playback; last-played item and play position
  persist across app restarts without moving desktop source files.
- [x] MVP settings and update flow: persistent language/theme options,
  three-color HEX/RGB theme builder, startup and manual GitHub release checks,
  update opt-out per version, in-app update downloads, and platform installer
  handoff.
- [x] Android release APK built locally and APK signature/package metadata
  verified; the prototype uses debug signing only.
- [x] Single-file Windows setup installer built with Inno Setup on the Windows
  CI runner.
- [ ] Architecture: define media, storage, theme sandbox, adapters, packaging,
  and selective-download designs.
- [x] MVP implementation: local library, MP3/MP4 playback, player controls,
  and offline persistence.
- [x] Windows video layout: full-height integrated player, built-in controls,
  visible video selection list, and no duplicate app controls during playback.
- [x] Android library: touch-friendly music/video and playlist navigation,
  playlist management and artwork, editable media names, and playlist-aware
  playback controls.
- [x] UI refresh implementation: a shared responsive, square-cornered
  Windows/Android workspace with lazy lists, direct player controls, and no
  animated Now Playing visualizer; tapping the now-playing track opens a
  full-screen player with seeking and playback navigation. Android uses
  system volume controls, while Windows desktop has one player volume slider.
  Old layouts are no longer selectable on those platforms.
- [x] Appearance implementation: Dark, Light, and Custom palettes with saved
  custom colors, automatic Custom mode after edits, and named color presets.
- [x] Android folder playlists: recursive MP3/MP4 import into app-private
  storage, mixed-media support, source-URI deduplication, and playlist-only
  copy/move merging.
- [ ] Customization: theme modes, theme packages, wallpaper, visualizers, and
  clock module.
- [ ] Integrations: free API adapters, metadata/artwork/lyrics, and fallbacks.
- [ ] User features: notes, per-song notes, scheduled reminders, optional
  desktop presence, and easter eggs.
- [x] MVP delivery: build the Windows setup `.exe` on a Windows runner;
  Android `.apk` is built.
- [ ] Later platform delivery: selective setup experience, Linux packaging,
  and Android widgets.
- [ ] Localization: Turkish and English initial packs; modular optional
  additional languages.
- [ ] Verification: run Dart formatting, Flutter tests/analyze, accessibility,
  theme-isolation review, and platform validation. Local Flutter validation is
  pending because the SDK is unavailable in the current environment.
- [x] Release setup: configure the Android signing keystore secrets in GitHub
  Actions and publish versioned Windows and Android update assets. Release
  `v1.4.1` completed successfully with the Windows installer, portable ZIP,
  and persistently signed Android APK; Windows code signing remains deferred.

## Explicit constraint

Do not inspect, copy, or reuse anything in `spotifyclone/`. It is explicitly
ignored by `.gitignore`.

