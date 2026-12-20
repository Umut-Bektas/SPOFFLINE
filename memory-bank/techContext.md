# Technology Context

## Selected MVP stack

- **Application/UI:** Flutter with Dart.
- **Initial build targets:** Windows desktop (`.exe`) and Android (`.apk`).
- **Media:** `media_kit` with its video and platform codec bundles for local
  audio/video playback.
- **Persistence:** App-local files and preferences; no account or server.
- **Windows packaging:** Inno Setup installer containing the full Flutter
  application bundle.
- **Updates:** Dart downloads trusted release assets to temporary storage.
  Windows silently runs the Inno Setup installer after the app exits and
  reuses its prior installation directory; Android uses a `FileProvider` URI
  and the system package installer with user confirmation.

Flutter provides one responsive UI and shared application code for Windows
and Android, is FOSS, and has established file-picker and local media plugins.
Its native runners provide the appropriate desktop and mobile packaging path.
Compared with Electron, Flutter avoids shipping a browser runtime; compared
with platform-specific implementations, it avoids maintaining two application
UIs. `media_kit` provides one local playback API backed by native media
libraries on Windows and Android, including MP3 and MP4 handling. Its trade-offs
include a larger native payload and codec/build integration that must be
validated on each release platform. The other trade-offs are the Flutter/Dart
toolchain, native plugin maintenance, and platform-specific SDKs for release
builds. Windows release builds and installer compilation require Windows
tooling, so they cannot be produced on the Linux development host.

This selection is for the MVP and does not imply that every planned integration
or feature is implemented. The first implementation is limited to accountless
local media library/playback and the two requested build targets. Remote
catalogs, theme HTML/CSS authoring, optional-content downloads, and Android
home-screen widgets remain out of the MVP until their security and platform
requirements are designed. No untrusted HTML or scripts are needed in this
initial implementation.

The MVP uses `media_kit` for local MP3 audio and MP4 video playback. Platform
codec availability still applies. Android imports are copied into app-private
storage so library entries remain available offline; desktop imports keep
their source paths. This can consume additional device storage on Android and
must be clear in the import UX.

Do not treat this inventory as a commitment to a specific integration method.
Verify each service's current API availability, terms, authentication,
licensing, and download permissions during implementation.

## Platform targets

- Windows: `.exe`
- Linux: `.AppImage`, `.deb`
- Android: `.apk`, including theme-matching home-screen widgets

## Free API and source inventory

All sources should be integrated through pluggable adapters with fallbacks
where practical. API keys must never be hardcoded. Use `.env` only for local
development when appropriate and user-supplied credentials at runtime where
needed. Never commit secrets.

### Music search and streaming

| Source | Intended use | Integration notes |
|---|---|---|
| SoundCloud API | Priority music search/streaming source | Include a fallback and BYO-key strategy; official app registration is periodically restricted. |
| Audius API | Free, open, keyless music source | Confirm current endpoints and service terms. |
| Jamendo API | Independent and Creative Commons music | Streaming and downloads only where the relevant license/permission allows. |
| Internet Archive API | Free audio and concert archive | Respect item-level metadata and rights; keyless access as available. |
| Radio Browser API | Global live radio directory | Radio streaming is not equivalent to track download/offline storage. |
| Free Music Archive (FMA) / ccMixter | Open-licensed music discovery | Verify current API/access path and each work's license before enabling downloads. |
| Piped / Invidious API | Open-source YouTube front-end for video and music | Support configurable redundant instances and failover; comply with applicable terms and instance policies. |

### Metadata, artwork, lyrics, and recommendations

| Source | Intended use | Integration notes |
|---|---|---|
| MusicBrainz API | Open music metadata | Respect rate limits and send a descriptive User-Agent. |
| Cover Art Archive | Album artwork | Pair with metadata identifiers where available; handle missing artwork. |
| LRCLIB | Synchronized LRC lyrics | Treat lyrics as optional metadata and handle no-match responses. |
| Last.fm API | Similar artists/tracks, recommendations, optional stats | Free-tier service; optional integration, credential needs and terms to verify. |

## Decisions pending beyond the MVP

- Sandboxed HTML/CSS implementation and threat model.
- Local database and media-index strategy.
- Installer and selective-download mechanism for each platform.
- Secure storage and configuration UX for user-supplied API keys.
- Notification scheduling and Android widget integration approach.
- API adapter priorities, resilience policy, and current service-specific
  constraints.

