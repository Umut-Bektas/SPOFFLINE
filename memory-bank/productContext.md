# Product Context

## Why spoffline exists

Many mainstream music services center accounts, subscriptions, advertising,
recommendation tracking, and always-online use. spoffline is intended as a
niche FOSS alternative for listeners who want an accountless player that works
with their own local collection, permitted free sources, and offline playback.
It should be bloat-free by allowing users to decline optional content and
modules instead of shipping every resource by default.

## Target users

- People who want a free, ad-free, non-tracking media player.
- Listeners who maintain local audio/video libraries or need offline access.
- Users who want to personalize the interface beyond a fixed theme picker.
- Power users who want an editable HTML/CSS presentation layer without
  compromising the host device's security.

## Target experience

- A polished setup wizard that selects optional themes, language packs, and
  modules before downloading them.
- Immediate accountless use with automatic local-folder/device-storage
  scanning and import.
- Familiar player comfort: playlists, queue, media keys/shortcuts, sleep
  timer, mini-player where appropriate, and clear playback controls.
- An approachable three-color theme builder supporting HEX, RGB, and visual
  sliders, alongside a sandboxed HTML/CSS power-user mode.
- A consistent offline experience for local media, permitted downloads, and
  configurable smart cache.
- User-controlled, optional integrations; no hidden tracking or mandatory
  third-party account.

## Product constraints

Service access and download permissions vary. The product must not imply that
all streams can be downloaded or that all APIs are always available. Present
source-specific capabilities and failures clearly, with fallback adapters
where feasible.

