# Development Instructions

This document is the product specification for future implementation work.
Treat the requirements below as binding unless a maintainer explicitly revises
this document.

## 1. Repository and scope

- Project name: **spoffline**.
- Build a niche, bloat-free, ultra-customizable FOSS music and video player
  designed for offline-capable use.
- During the foundation phase, create/edit documentation and repository
  foundations only. Do not add application code until the next phase.
- **Completely ignore `spotifyclone/`: do not read, copy, or reuse anything
  from that folder.** Keep it explicitly excluded in `.gitignore`.
- Keep the `memory-bank/` documents current as decisions and implementation
  progress change.

## 2. Core principles

- FOSS, completely free, ad-free, zero monetization, and zero telemetry or
  tracking.
- Local-first and accountless: no login, sign-up, or cloud account required
  for the planned product. User data stays on the device.
- Zero bloat: ready-made themes, extra language packs, and optional modules
  must be individually selectable or declinable during installation through
  selective download.
- Security is mandatory. User-authored or imported HTML/CSS themes must run in
  a strict sandbox with no arbitrary script/OS execution and no local
  filesystem escape.
- Do not hardcode API keys. Support local `.env` configuration during
  development and user-supplied keys where services require them. Do not
  commit credentials.
- Respect third-party API terms, rate limits, attribution/identification
  requirements, licenses, and source-specific download permissions. Clearly
  distinguish streaming from permitted offline downloads.

## 3. Platforms and setup

Targets:

- Windows: `.exe`
- Linux: `.AppImage` and `.deb`
- Android: `.apk`

Provide a polished setup wizard. The installation flow must allow users to
select or decline optional themes, language packs, and modules before those
items are downloaded. Keep the minimal installation useful without optional
content.

Android must support theme-matching home-screen widgets for the APK.

## 4. Technology choice gate

The technology stack is deliberately open. **Before scaffolding or starting
application implementation**, evaluate cross-platform options and choose the
best fit for Windows, Linux, and Android. Document the selected stack,
justification, and meaningful trade-offs in `memory-bank/techContext.md`
first. Evaluate media/audio capabilities, HTML/CSS theme isolation, selective
packaging, Android widgets, and maintainability as part of the choice.

## 5. Customization

### Two-tier theme engine

- **Easy Mode:** three-color theme builder supporting HEX, RGB, and visual
  color sliders.
- **Power-User Mode:** direct HTML/CSS editing for full UI customization.
- Enforce strict isolation for imported and user-created theme content. Do
  not permit arbitrary scripts, operating-system execution, or filesystem
  escape.
- Provide export/import of theme packages so users can share themes.
- Allow optional preinstalled themes to be declined in setup.
- Support custom wallpaper.
- Provide selectable and customizable audio visualizers.
- Provide a theme-matching clock module with analog/digital toggle.

## 6. Media, audio, and offline behavior

- Support MP3 audio and MP4 video, including an integrated video player.
- Automatically scan local folders/device storage and import discovered
  media into the library. Make scan behavior understandable and avoid
  uploading media.
- Provide high-fidelity audio playback and an equalizer.
- Include essential controls such as crossfade, volume normalization, volume,
  and output-device selection where the platform supports it.
- Allow offline downloads from free APIs only when the source explicitly
  permits them.
- Smartly cache streamed tracks. Make cache size configurable and provide a
  clear-cache action.
- Provide playlists, queue, media keys/shortcuts, sleep timer, and a mini-player
  where appropriate.
- Preserve useful local library and playback functionality when offline.

## 7. Free APIs and pluggable adapters

Include the following services in the planned adapter inventory. Put
integrations behind pluggable adapters, normalize their data, handle failures,
and use fallbacks where available. Do not claim guaranteed availability:
service endpoints, access policies, and terms can change.

### Music search and streaming

- **SoundCloud API:** priority source. Include a fallback and a bring-your-own
  key strategy because official app registration is periodically restricted.
- **Audius API:** free, open, keyless source.
- **Jamendo API:** independent/Creative Commons catalog; stream and download
  only as permitted by the relevant license.
- **Internet Archive API:** free audio/concert archive, keyless access where
  available; observe item-level rights.
- **Radio Browser API:** free global live-radio directory. Do not treat live
  radio as downloadable tracks.
- **Free Music Archive (FMA) / ccMixter:** open-licensed music; verify access
  paths and individual track licenses.
- **Piped / Invidious API:** open-source YouTube front-end for video and music.
  Support configurable redundant instances with failover, subject to service
  policies and applicable terms.

### Metadata, artwork, lyrics, and recommendations

- **MusicBrainz API:** open metadata; respect rate limits and send a
  descriptive User-Agent.
- **Cover Art Archive:** high-resolution album covers where available.
- **LRCLIB:** free synchronized LRC lyrics.
- **Last.fm API:** free-tier recommendations, similar artists/tracks, and
  optional stats; keep optional and verify current credential requirements
  and terms.

All required and optional keys must be user-supplied or locally configured.
Never commit secrets or ship private credentials in binaries.

## 8. Extra features

- General in-app notebook.
- Per-song notes.
- Scheduled local reminders/notifications that help users return to forgotten
  tracks.
- Toggleable Discord Rich Presence on desktop.
- Tasteful, hidden easter eggs.
- Localization: Turkish (`tr`) and English (`en`) first. Structure additional
  languages, for example Spanish, as modular packs available through selective
  download.

## 9. Quality and implementation expectations

- Follow the repository's existing conventions and keep changes scoped to the
  active milestone.
- Startup update checks must be non-blocking, send no library/playback data,
  and ask before downloading/installing an update; users can skip a release
  version.
- Make failures explicit; do not silently disguise unavailable services or
  unsupported download permissions.
- GitHub Releases are the app's public update source. Keep the repository and
  release assets public; never embed GitHub credentials in the client.
- Do not publish a release for ordinary code changes. Publish only when the
  maintainer explicitly requests a release using the exact phrase
  `UPLOAD AS NEW RELEASE`. Mentioning or quoting the phrase while discussing
  policy, plans, or documentation is not release authorization.
- For an authorized release, use the next patch version unless the maintainer
  specifies another version, and keep the Git tag identical to the app version.
  For Windows desktop releases, require both the installer and portable ZIP.
  A Windows-only release must not build an Android APK. When Android update
  distribution is enabled, require the persistently signed APK as well and
  verify all signing prerequisites before pushing the tag. Publish only after
  every requested platform artifact succeeds; never create a partial release
  manually.
- Add focused tests for behavior introduced or fixed and run the narrowest
  relevant test/build/lint validation.
- Every Windows workflow run must publish both the installer and a versioned
  portable ZIP containing the complete Flutter Release directory (the EXE,
  runtime DLLs, plugins, and `data`). Keep this portable build available for
  testing without installation and include it with authorized Windows releases.
- Validate the theme sandbox against the stated security boundary before
  shipping power-user themes.
- Update relevant documentation and `memory-bank/progress.md` when milestones
  or decisions change.

## 10. Foundation directory map

```text
.
├── README.md
├── INSTRUCTIONS.md
├── CHANGELOG.md
├── LICENSE
├── .gitignore
├── assets/                 # Placeholder for future, optional project assets
├── docs/                   # Placeholder for future design and user docs
└── memory-bank/
    ├── projectbrief.md
    ├── productContext.md
    ├── systemPatterns.md
    ├── techContext.md
    ├── activeContext.md
    └── progress.md
```

This is a documentation/repository foundation only; application source
directories and code are intentionally deferred.
