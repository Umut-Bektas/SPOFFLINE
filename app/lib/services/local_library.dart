import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spoffline/models/media_playlist.dart';
import 'package:spoffline/models/media_track.dart';

class LocalLibrary {
  LocalLibrary(this._preferences, this._supportDirectory, this._isAndroid);

  static const _storageKey = 'library.tracks';
  static const _playbackKey = 'playback.last';
  static const _playlistsKey = 'library.playlists';

  final SharedPreferences _preferences;
  final Directory _supportDirectory;
  final bool _isAndroid;
  final List<MediaTrack> _tracks = [];
  final List<MediaPlaylist> _playlists = [];

  List<MediaTrack> get tracks => List.unmodifiable(_tracks);
  List<MediaPlaylist> get playlists => List.unmodifiable(_playlists);

  PlaybackCheckpoint? get playbackCheckpoint {
    final serialized = _preferences.getString(_playbackKey);
    if (serialized == null) return null;

    final decoded = jsonDecode(serialized);
    if (decoded is! Map<String, dynamic> ||
        decoded['path'] is! String ||
        decoded['positionMs'] is! int) {
      throw const FormatException('The saved playback state is invalid.');
    }

    return PlaybackCheckpoint(
      path: decoded['path'] as String,
      position: Duration(milliseconds: decoded['positionMs'] as int),
    );
  }

  static Future<LocalLibrary> create() async {
    final library = LocalLibrary(
      await SharedPreferences.getInstance(),
      await getApplicationSupportDirectory(),
      Platform.isAndroid,
    );
    await library.load();
    return library;
  }

  Future<void> load() async {
    final serialized = _preferences.getString(_storageKey);
    if (serialized != null) {
      final decoded = jsonDecode(serialized);
      if (decoded is! List) {
        throw const FormatException(
          'The saved library has an invalid format.',
        );
      }

      _tracks
        ..clear()
        ..addAll(decoded.map(MediaTrack.fromJson));
    }

    final serializedPlaylists = _preferences.getString(_playlistsKey);
    if (serializedPlaylists == null) return;
    final decodedPlaylists = jsonDecode(serializedPlaylists);
    if (decodedPlaylists is! List) {
      throw const FormatException(
        'The saved playlists have an invalid format.',
      );
    }

    _playlists
      ..clear()
      ..addAll(decodedPlaylists.map(MediaPlaylist.fromJson));
  }

  Future<int> importPaths(Iterable<String> paths) => _addPaths(paths);

  Future<List<MediaTrack>> importAndGetTracks(Iterable<String> paths) async {
    final result = await _importPaths(paths);
    return result.tracks;
  }

  Future<void> savePlaybackState(MediaTrack track, Duration position) async {
    final saved = await _preferences.setString(
      _playbackKey,
      jsonEncode({
        'path': track.path,
        'positionMs': position.inMilliseconds < 0 ? 0 : position.inMilliseconds,
      }),
    );
    if (!saved) {
      throw StateError('The playback position could not be saved.');
    }
  }

  Future<void> clearPlaybackState() async {
    final removed = await _preferences.remove(_playbackKey);
    if (!removed) {
      throw StateError('The saved playback state could not be cleared.');
    }
  }

  Future<MediaPlaylist> createPlaylist({
    required String name,
    required MediaKind kind,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Playlist name cannot be empty.');
    }
    var id = DateTime.now().microsecondsSinceEpoch.toString();
    while (_playlists.any((playlist) => playlist.id == id)) {
      id = (int.parse(id) + 1).toString();
    }
    final playlist = MediaPlaylist(
      id: id,
      name: trimmedName,
      kind: kind,
      trackPaths: const [],
    );
    _playlists.add(playlist);
    try {
      await _savePlaylists();
    } catch (_) {
      _playlists.remove(playlist);
      rethrow;
    }
    return playlist;
  }

  Future<void> renamePlaylist(String playlistId, String name) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Playlist name cannot be empty.');
    }
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0) throw StateError('The playlist no longer exists.');
    final previous = _playlists[index];
    _playlists[index] = previous.copyWith(name: trimmedName);
    try {
      await _savePlaylists();
    } catch (_) {
      _playlists[index] = previous;
      rethrow;
    }
  }

  Future<void> deletePlaylist(String playlistId) async {
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0) return;
    final playlist = _playlists.removeAt(index);
    try {
      await _savePlaylists();
    } catch (_) {
      _playlists.insert(index, playlist);
      rethrow;
    }
    await _deleteManagedIcon(playlist.iconPath);
  }

  Future<void> addTrackToPlaylist(String playlistId, MediaTrack track) async {
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0) throw StateError('The playlist no longer exists.');
    final playlist = _playlists[index];
    if (playlist.kind != track.kind) {
      throw ArgumentError('The media type does not match the playlist.');
    }
    if (!_tracks.any((item) => item.path == track.path)) {
      throw ArgumentError('The media file is not in the library.');
    }
    if (playlist.trackPaths.contains(track.path)) return;
    _playlists[index] = playlist.copyWith(
      trackPaths: [...playlist.trackPaths, track.path],
    );
    try {
      await _savePlaylists();
    } catch (_) {
      _playlists[index] = playlist;
      rethrow;
    }
  }

  Future<void> removeTrackFromPlaylist(
    String playlistId,
    String trackPath,
  ) async {
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0) throw StateError('The playlist no longer exists.');
    final playlist = _playlists[index];
    _playlists[index] = playlist.copyWith(
      trackPaths: playlist.trackPaths
          .where((path) => path != trackPath)
          .toList(),
    );
    try {
      await _savePlaylists();
    } catch (_) {
      _playlists[index] = playlist;
      rethrow;
    }
  }

  Future<MediaTrack> renameTrack(MediaTrack track, String title) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Track name cannot be empty.');
    }
    final index = _tracks.indexWhere((item) => item.path == track.path);
    if (index < 0) throw StateError('The media file is no longer in library.');
    final previous = _tracks[index];
    final renamed = previous.copyWith(title: trimmedTitle);
    _tracks[index] = renamed;
    try {
      await _save();
    } catch (_) {
      _tracks[index] = previous;
      rethrow;
    }
    return renamed;
  }

  Future<void> setPlaylistIconFromPath(
    String playlistId,
    String sourcePath,
  ) async {
    final extension = p.extension(sourcePath).toLowerCase();
    if (!const {'.png', '.jpg', '.jpeg', '.gif', '.webp'}.contains(extension)) {
      throw FormatException('Unsupported playlist image type: $extension');
    }
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw FileSystemException(
        'The selected image is unavailable.',
        sourcePath,
      );
    }
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0) throw StateError('The playlist no longer exists.');

    final iconDirectory = Directory(
      p.join(_supportDirectory.path, 'playlist-icons'),
    );
    await iconDirectory.create(recursive: true);
    final iconPath = p.join(
      iconDirectory.path,
      '${playlistId}_${DateTime.now().microsecondsSinceEpoch}$extension',
    );
    await source.copy(iconPath);
    final previous = _playlists[index];
    _playlists[index] = previous.copyWith(iconPath: iconPath);
    try {
      await _savePlaylists();
    } catch (_) {
      _playlists[index] = previous;
      await File(iconPath).delete();
      rethrow;
    }
    await _deleteManagedIcon(previous.iconPath);
  }

  Future<int> scanDirectory(String directoryPath) async {
    if (_isAndroid) {
      throw UnsupportedError('Folder scanning is only available on Windows.');
    }

    final directory = Directory(directoryPath);
    if (!await directory.exists()) {
      throw FileSystemException('The selected folder is no longer available.');
    }

    final paths = <String>[];
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File && _isSupported(entity.path)) {
        paths.add(entity.path);
      }
    }
    return importPaths(paths);
  }

  Future<int> _addPaths(Iterable<String> paths) async {
    final result = await _importPaths(paths);
    return result.added;
  }

  Future<_ImportResult> _importPaths(Iterable<String> paths) async {
    var added = 0;
    final importedTracks = <MediaTrack>[];
    final initialTrackCount = _tracks.length;
    final copiedPaths = <String>[];
    final tracksByPath = <String, MediaTrack>{};
    for (final track in _tracks) {
      tracksByPath.putIfAbsent(p.canonicalize(track.path), () => track);
    }
    Object? importFailure;
    StackTrace? importStackTrace;

    try {
      for (final sourcePath in paths) {
        if (!_isSupported(sourcePath)) {
          throw FormatException(
            'Only MP3 and MP4 files are supported: $sourcePath',
          );
        }
        final pathKey = p.canonicalize(sourcePath);
        final existing = tracksByPath[pathKey];
        if (existing != null) {
          importedTracks.add(existing);
          continue;
        }

        final source = File(sourcePath);
        if (!await source.exists()) {
          throw FileSystemException(
            'The selected media file is unavailable.',
            sourcePath,
          );
        }

        var storedPath = sourcePath;
        if (_isAndroid) {
          final mediaDirectory = Directory(
            p.join(_supportDirectory.path, 'media'),
          );
          await mediaDirectory.create(recursive: true);
          final copiedPath = p.join(
            mediaDirectory.path,
            '${DateTime.now().microsecondsSinceEpoch}_${p.basename(sourcePath)}',
          );
          await source.copy(copiedPath);
          copiedPaths.add(copiedPath);
          storedPath = copiedPath;
        }

        final sourceTrack = MediaTrack.fromPath(sourcePath);
        final track = MediaTrack(
          title: sourceTrack.title,
          path: storedPath,
          kind: sourceTrack.kind,
        );
        _tracks.add(track);
        tracksByPath[pathKey] = track;
        added++;
        importedTracks.add(track);
      }
    } catch (error, stackTrace) {
      importFailure = error;
      importStackTrace = stackTrace;
    }

    try {
      if (added > 0) await _save();
    } catch (_) {
      _tracks.removeRange(initialTrackCount, _tracks.length);
      for (final copiedPath in copiedPaths) {
        final file = File(copiedPath);
        if (await file.exists()) await file.delete();
      }
      rethrow;
    }

    if (importFailure != null) {
      Error.throwWithStackTrace(importFailure, importStackTrace!);
    }
    return _ImportResult(tracks: importedTracks, added: added);
  }

  Future<void> remove(MediaTrack track) async {
    final index = _tracks.indexOf(track);
    if (index < 0) return;

    _tracks.removeAt(index);
    final previousPlaylists = List<MediaPlaylist>.of(_playlists);
    for (var playlistIndex = 0;
        playlistIndex < _playlists.length;
        playlistIndex++) {
      final playlist = _playlists[playlistIndex];
      if (playlist.trackPaths.contains(track.path)) {
        _playlists[playlistIndex] = playlist.copyWith(
          trackPaths: playlist.trackPaths
              .where((path) => path != track.path)
              .toList(),
        );
      }
    }
    try {
      await _save();
      await _savePlaylists();
    } catch (_) {
      _tracks.insert(index, track);
      _playlists
        ..clear()
        ..addAll(previousPlaylists);
      rethrow;
    }

    if (_isAndroid &&
        p.isWithin(p.join(_supportDirectory.path, 'media'), track.path)) {
      final file = File(track.path);
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _save() async {
    final saved = await _preferences.setString(
      _storageKey,
      jsonEncode(_tracks.map((track) => track.toJson()).toList()),
    );
    if (!saved) {
      throw StateError('The local library could not be saved.');
    }
  }

  Future<void> _savePlaylists() async {
    final saved = await _preferences.setString(
      _playlistsKey,
      jsonEncode(_playlists.map((playlist) => playlist.toJson()).toList()),
    );
    if (!saved) {
      throw StateError('The playlists could not be saved.');
    }
  }

  Future<void> _deleteManagedIcon(String? iconPath) async {
    if (iconPath == null) return;
    final iconDirectory = p.join(_supportDirectory.path, 'playlist-icons');
    if (!p.isWithin(iconDirectory, iconPath)) return;
    final file = File(iconPath);
    if (await file.exists()) await file.delete();
  }

  bool _isSupported(String filePath) {
    final extension = p.extension(filePath).toLowerCase();
    return extension == '.mp3' || extension == '.mp4';
  }
}

class PlaybackCheckpoint {
  const PlaybackCheckpoint({required this.path, required this.position});

  final String path;
  final Duration position;
}

class _ImportResult {
  const _ImportResult({required this.tracks, required this.added});

  final List<MediaTrack> tracks;
  final int added;
}
