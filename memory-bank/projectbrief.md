# Project Brief

## Identity

- **Name:** spoffline
- **Type:** FOSS, offline-capable music and video player
- **Stage:** Initial Windows/Android MVP implemented; platform release builds
  are configured and awaiting platform runners.

## Vision

Build a niche, bloat-free, ultra-customizable player for local media, permitted
offline downloads, and supported free music/video services. It should work
without an account, keep user data on-device, and let users choose which
optional resources they install.

## Non-negotiables

- Free and open source; no advertisements, monetization, telemetry, or
  tracking.
- No login, sign-up, or cloud account requirement for the planned product.
- Local-first storage: library data, playlists, notes, settings, and caches
  remain on the device.
- Selective installation of optional themes, language packs, and modules to
  keep the default installation lean.
- Imported or user-authored HTML/CSS themes run in a strict sandbox, with no
  arbitrary script/OS execution or local filesystem escape.
- Do not hardcode third-party API keys. Support user-supplied keys where
  required and honor service terms, licensing, rate limits, and download
  permissions.
- Do not inspect, copy, or reuse anything from `spotifyclone/`; it is a
  separate project and must remain ignored.

## Scope

### Planned product scope

- Windows (`.exe`), Linux (`.AppImage`, `.deb`), and Android (`.apk`).
- Setup wizard with selective downloads.
- MP3 audio and MP4 video playback, local media discovery, playlists, queue,
  offline playback, and permitted downloads.
- Two-tier theme customization, theme package import/export, wallpaper,
  visualizers, and analog/digital clock module.
- Audio controls including equalizer, crossfade, normalization, volume, and
  output-device selection where supported.
- Notes, per-song notes, scheduled reminders/notifications, and desktop
  Discord Rich Presence as a user-controlled option.
- Turkish and English initial localization; further languages as optional
  packs.

### Out of scope for the foundation phase

- Application code, framework selection, dependency installation, API
  integration, service credentials, and executable packaging.
- Accounts, cloud sync, monetization, ads, telemetry, or user tracking.

