# System Patterns

The patterns below describe the planned product. The MVP implementation
decisions are noted where they differ from the eventual full product.

## Implemented MVP boundaries

- Flutter UI and playback run locally with no account, service calls, or
  telemetry.
- `media_kit` handles local MP3 audio and MP4 video on Windows and Android.
- The library index is stored in app preferences. Windows retains selected
  source paths; Android copies imported media to app-private storage.
- Android imports use the system file picker. Windows supports file selection
  and explicit recursive scanning of a user-selected folder.
- Imported file names are shown as text; the MVP does not render custom HTML
  or execute imported content.
- Update checks fetch only public GitHub release metadata and send no library
  or playback data. Downloads are stored temporarily, validated against trusted
  release URLs, and handed to the native Windows or Android installer; each
  platform retains its own user confirmation and signing requirements.

## Pluggable service adapters with fallbacks

- Put each remote catalog, metadata, lyrics, radio, or video source behind an
  adapter boundary.
- Normalize results into shared internal models and expose source-specific
  capabilities and licensing/download constraints.
- Allow users to configure redundant Piped/Invidious instances and fail over
  when an instance is unavailable.
- Prioritize SoundCloud while supporting a fallback and user-supplied-key
  strategy because official app registration may be restricted.
- Keep credentials out of source control; use user-supplied configuration
  where required.
- Respect API terms, rate limits, required User-Agent identification, and
  source licensing.

## Sandboxed theme engine

- Easy mode exposes a three-color builder with HEX, RGB, and visual sliders.
- Power-user mode accepts HTML/CSS and theme package import/export.
- Render untrusted theme content in a strict isolated context with no
  arbitrary script or OS execution and no local filesystem escape.
- Treat imported theme assets and package metadata as untrusted input.

## Local-first storage

- Keep library index, playlists, queue state, preferences, notes, reminders,
  and cache configuration on-device.
- Support configurable cache size and explicit cache clearing.
- Do not require accounts, cloud storage, or network availability for local
  playback and core library access.

## Modular selective-download setup

- Setup presents optional ready-made themes, extra language packs, and modules
  for opt-in/opt-out before download.
- Keep modules and packs separable from the minimal core installation.
- Support the target deliverables: Windows `.exe`, Linux `.AppImage` and `.deb`,
  Android `.apk`.

## Media and audio pipeline

- Separate source discovery/acquisition, media metadata, decode/playback, and
  UI controls behind platform-appropriate boundaries.
- Support MP3 audio and MP4 video with an integrated video player.
- Include high-fidelity playback controls: equalizer, crossfade, volume
  normalization, volume, and output-device selection where the platform allows.
- Support local scanning/import, playlists, queue, offline downloads only when
  permitted, and smart caching of streamed tracks.
- Include selectable visualizers, media keys/shortcuts, sleep timer, and
  mini-player where appropriate.

## Notes and reminders

- Provide a general in-app notebook and notes associated with individual
  songs.
- Schedule local reminders/notifications so users can return to tracks later.
- Keep notes and schedules local to the device.

## Other modular UI capabilities

- Support wallpaper, theme-matching analog/digital clock modes, and
  theme-matching Android home-screen widgets.
- Make desktop Discord Rich Presence toggleable.
- Keep easter eggs tasteful and unobtrusive.
- Ship Turkish (`tr`) and English (`en`) first; distribute additional
  localizations, such as Spanish, as optional packs.

