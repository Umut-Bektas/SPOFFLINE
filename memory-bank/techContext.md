# Technology Context

## Stack status

**Open; no framework, language, or media engine has been selected.**

Before any implementation or scaffolding begins, evaluate cross-platform
options against desktop (Windows/Linux) and Android support, native media and
audio capabilities, HTML/CSS theme isolation, packaging, setup-time selective
downloads, accessibility, maintainability, and the project's FOSS/no-tracking
requirements. Choose the best fit and record the choice and its trade-offs here
before scaffolding.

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

## Decisions pending the implementation phase

- Cross-platform UI/runtime framework and programming language.
- Audio/video playback engine and platform-native integration boundaries.
- Sandboxed HTML/CSS implementation and threat model.
- Local database and media-index strategy.
- Installer and selective-download mechanism for each platform.
- Secure storage and configuration UX for user-supplied API keys.
- Notification scheduling and Android widget integration approach.
- API adapter priorities, resilience policy, and current service-specific
  constraints.

