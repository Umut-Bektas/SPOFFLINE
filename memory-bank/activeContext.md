# Active Context

## Current phase

**Foundation and specification.** Repository documentation and ignore rules
are being established. No application code or scaffolding is authorized in
this phase.

## Confirmed decisions

- Project name is `spoffline`.
- Target platforms are Windows (`.exe`), Linux (`.AppImage`, `.deb`), and
  Android (`.apk`).
- Product is FOSS, free, ad-free, without monetization or telemetry/tracking;
  it is local-first and accountless.
- Optional themes, extra language packs, and modules must be selectable during
  setup.
- Theme customization has easy color-builder and sandboxed HTML/CSS modes.
- The listed free service/API inventory is in
  [techContext.md](techContext.md); integrations must be pluggable and respect
  credentials, rate limits, terms, and licensing.
- **Ignore `spotifyclone/` completely. Do not read, copy, or reuse anything
  from it. Keep it explicitly ignored.**

## Next phase

Before scaffolding or writing application code, compare cross-platform stack
options and document the chosen stack and justification in
`memory-bank/techContext.md`. Then proceed to architecture and implementation
planning against [INSTRUCTIONS.md](../INSTRUCTIONS.md).

