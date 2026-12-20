# Repository agent instructions

- Read `INSTRUCTIONS.md` and the relevant application documentation before
  changing project behavior.
- Preserve the versioned Windows portable build in CI alongside the installer.
  It must package the complete Flutter Release directory, not only
  `spoffline.exe`, because the executable needs its runtime DLLs and `data`
  directory.
- Keep the portable ZIP available as a build artifact for every Windows CI
  run and include it in authorized Windows releases.
- Do not change Android build or APK behavior for a Windows-only request unless
  explicitly asked.
