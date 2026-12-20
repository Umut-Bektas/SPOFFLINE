# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.4.3] - 2026-12-20

### Changed

- Cache immutable library snapshots, streamline playlist lookups, and move file
  availability checks out of synchronous rendering to keep large libraries
  responsive.

## [1.4.2] - 2026-12-20

### Fixed

- Initialize full-screen playback progress from the player's current state and
  avoid displaying a false seek position when duration is unknown.

### Changed

- Use system volume controls on Android and a single volume slider on Windows
  desktop.

## [1.4.1] - 2026-12-20

### Added

- Open the now-playing track in a full-screen player with seeking, playback
  navigation.

## [1.3.4] - 2026-12-20

### Added

- Add the responsive spoffline workspace as the default Windows and Android
  layout, with Home, Playlists, and Settings views, live search, playlist
  management, and a persistent player.
- Keep Classic available on both platforms and Unified available on Windows;
  persist layout selection and migrate existing Classic preferences.

## [1.3.3] - 2026-12-20

### Added

- Adapt the Windows playlist workspace features for Android with touch-friendly
  music/video filters, playlist management, custom images, and editable media.
- Show an Android video selector and use built-in video controls without
  duplicate playback controls.
- Allow direct RGB channel entry in the Android theme color picker.

## [1.3.2] - 2026-12-20

### Changed

- Give Windows video playback a full-height viewing area with a visible video
  selector and built-in player controls; hide the app's duplicate controls
  while videos play.

## [1.3.1] - 2026-12-20

### Added

- Download updates in-app with progress and cancellation, silently upgrade the
  existing Windows installation, and hand Android APKs to the system installer.
- Publish persistently signed Android APKs with version-tag releases so the
  Android updater has a matching release asset.
- Record Windows update and installer logs and attempt to restore the current
  app after an update failure.

## [1.3.0] - 2026-12-19

### Added

- Screenshot-inspired Windows video rows and a collapsible right-side playlist
  library in the classic desktop layout.
- A versioned portable Windows ZIP with the executable and runtime files for
  testing without running the installer.
- Windows-only release publishing so missing Android signing credentials do
  not block desktop updates; update checks clearly report when a release has no
  matching platform asset.

## [1.2.1] - 2026-12-19

### Changed

- Batch local media imports and deduplicate paths to reduce library update work.
- Report when no public GitHub release is available instead of claiming the app
  is up to date.
- Publish Windows and signed Android release assets together; keep signing
  credentials out of pull request and manual validation workflows.
- Cache Flutter and Pub dependencies in CI.

## [1.1.0] - 2026-12-19

### Added

- Windows unified library workspace with collapsible playlist navigation,
  separate audio/video playlists, custom playlist artwork, and editable song
  and playlist names.
- Windows classic-layout toggle, optional theme-tinted logo, and direct RGB
  channel entry alongside the existing color sliders.
- Persistent playlist metadata and track membership, plus Windows-only build
  publishing on branch pushes so Android APK artifacts are not rebuilt.
- Flutter MVP for accountless local MP3/MP4 playback on Windows and Android.
- Persistent library with queue navigation, seeking, file removal, and Windows
  folder scanning; Android imports are copied to app-private storage.
- Responsive English/Turkish UI with persistent language and theme settings,
  light/dark mode, and a three-color HEX/RGB theme builder.
- Contrast-aware text and surfaces for custom light and dark palettes.
- Startup and manual update checks with a skip-version option and GitHub release
  downloads for Windows and Android.
- Inno Setup Windows installer and Android APK CI build artifacts.
- Versioned CI artifact names that include the app version and workflow run.

## [0.1.0-foundation] - 2026-12-19

### Added

- Initial project specification for a FOSS, accountless, local-first,
  offline-capable music and video player.
- Repository README, documentation structure, and ignore rules.
- Memory bank covering project brief, product context, planned system patterns,
  open technology context and free API inventory, active context, and milestone
  progress.
- Development instructions for target platforms, selective setup, themes,
  media and audio, offline behavior, integrations, notes, reminders,
  localization, and security.

### Decisions

- Keep the technology stack open until a documented cross-platform evaluation
  is completed before implementation or scaffolding.
- Explicitly exclude and ignore `spotifyclone/`; do not inspect, copy, or reuse
  it.
- Require strict sandboxing for imported/user-authored HTML/CSS themes and
  source-specific handling of API credentials, terms, rate limits, and download
  permissions.

