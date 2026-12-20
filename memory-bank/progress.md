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
- [x] spoffline workspace: responsive Home, Playlists, and Settings views with
  live search, playlist management, persistent player controls, and animated
  Now Playing panel; Classic remains available on Windows and Android, and
  Unified remains available on Windows. Release `v1.3.4` passed validation.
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
- [ ] Verification: tests, accessibility, security review of theme isolation,
  and platform validation.
- [x] Release setup: configure the Android signing keystore secrets in GitHub
  Actions and publish versioned Windows and Android update assets. Release
  `v1.3.4` completed successfully with the Windows installer, portable ZIP,
  and persistently signed Android APK; Windows code signing remains deferred.

## Explicit constraint

Do not inspect, copy, or reuse anything in `spotifyclone/`. It is explicitly
ignored by `.gitignore`.

