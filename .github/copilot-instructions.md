Follow the repository guidance in `AGENTS.md` and `INSTRUCTIONS.md`.

For Windows changes, preserve the versioned portable test build in the Actions
workflow alongside the installer. Package the complete
`app/build/windows/x64/runner/Release` directory into a ZIP containing
`spoffline.exe`, runtime DLLs, plugins, and `data`; do not publish the EXE by
itself. Upload the ZIP as a versioned workflow artifact and attach it to
authorized Windows releases.
