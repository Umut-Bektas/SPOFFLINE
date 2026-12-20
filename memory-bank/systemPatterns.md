# System patterns

- The Flutter/Dart app runs locally on Windows and Android.
- `media_kit` provides MP3 audio and MP4 video playback.
- The library index and settings are stored on-device. Windows library entries
  reference files at their original locations; Android imports are copied to
  app-private storage.
- Update checks read public GitHub release information. Updates are downloaded
  and handed to the platform installer; update checks do not send library or
  playback data.
- The Windows installer and portable build include the app's required runtime
  files. The portable ZIP contains the full Flutter Release directory.
