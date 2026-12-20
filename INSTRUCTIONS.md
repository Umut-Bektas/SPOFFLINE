# Project instructions

spoffline is a Flutter/Dart music and video player for local files. The current
app runs on Windows and Android and supports offline playback without an
account.

## Current app

- Plays local MP3 audio and MP4 video.
- Provides a searchable library, playlists, playback controls, and saved
  playback position.
- Windows can scan a selected folder. Android copies imports into app-private
  storage so they remain available offline.
- Includes Turkish and English UI, appearance settings, and update checks.
  Update checks need internet; local playback does not.
- Windows and Android are supported. Linux packages are not currently
  available.

## Working in this repository

- Keep changes focused and follow existing code and documentation conventions.
- Read relevant app documentation before changing behavior. Add focused tests
  and run the narrowest applicable checks.
- Keep documentation accurate to implemented behavior; label unavailable
  platforms or features clearly.
- Every Windows CI run must provide both the installer and a versioned
  portable ZIP containing the complete
  `app/build/windows/x64/runner/Release` directory, including the executable,
  runtime DLLs, plugins, and `data` directory. Include both in authorized
  Windows releases.
- Do not change Android build or APK behavior for a Windows-only request unless
  asked.
- Publish a release only when the maintainer explicitly requests it with the
  exact phrase `UPLOAD AS NEW RELEASE`.
