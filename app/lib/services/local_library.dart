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
  List<MediaTrack>? _tracksSnapshot;

  List<MediaTrack> get tracks =>
      _tracksSnapshot ??= List<MediaTrack>.unmodifiable(_tracks);
  List<MediaPlaylist> get playlists => List.unmodifiable(_playlists);

  MediaPlaylist? playlistById(String id) {
    for (final playlist in _playlists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  void _invalidateTracksSnapshot() {
    _tracksSnapshot = null;
  }
  Set<String> get importedAndroidSourceUris => {
    for (final track in _tracks)
      if (track.sourceUri != null) track.sourceUri!,
  };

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

      _invalidateTracksSnapshot();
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

  Future<MediaPlaylist?> importAndroidFolder({
    required String name,
    required String sourceUri,
    required Iterable<ImportedAndroidMediaFile> files,
  }) async {
    if (!_isAndroid) {
      throw UnsupportedError(
        'Folder playlist import is only available on Android.',
      );
    }
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || sourceUri.isEmpty) {
      throw ArgumentError('The selected folder has no usable name or URI.');
    }
    final incomingFiles = files.toList(growable: false);
    final managedDirectoryPath = await Directory(
      p.join(_supportDirectory.path, 'media'),
    ).resolveSymbolicLinks();
    final resolvedPaths = <String>[];
    for (final file in incomingFiles) {
      if (file.sourceUri.isEmpty || file.title.trim().isEmpty) {
        throw FileSystemException(
          'An imported folder item is invalid or unavailable.',
          file.path,
        );
      }
      final importedFile = File(file.path);
      if (!await importedFile.exists()) {
        throw FileSystemException(
          'An imported folder item is invalid or unavailable.',
          file.path,
        );
      }
      final resolvedPath = await importedFile.resolveSymbolicLinks();
      if (!p.isWithin(managedDirectoryPath, resolvedPath)) {
        throw FileSystemException(
          'An imported folder item is invalid or unavailable.',
          file.path,
        );
      }
      MediaTrack.fromPath(resolvedPath);
      resolvedPaths.add(resolvedPath);
    }

    final existingPlaylistIndex = _playlists.indexWhere(
      (playlist) => playlist.sourceUri == sourceUri,
    );
    if (incomingFiles.isEmpty && existingPlaylistIndex < 0) return null;

    final previousTracks = List<MediaTrack>.of(_tracks);
    final previousPlaylists = List<MediaPlaylist>.of(_playlists);
    final tracksBySourceUri = {
      for (final track in _tracks)
        if (track.sourceUri != null) track.sourceUri!: track,
    };
    final importedTrackPaths = <String>[];
    final newlyImportedPaths = <String>{};
    for (var index = 0; index < incomingFiles.length; index++) {
      final file = incomingFiles[index];
      final existing = tracksBySourceUri[file.sourceUri];
      if (existing != null) {
        importedTrackPaths.add(existing.path);
        continue;
      }
      final resolvedPath = resolvedPaths[index];
      final media = MediaTrack.fromPath(resolvedPath);
      final track = MediaTrack(
        title: file.title.trim(),
        path: resolvedPath,
        kind: media.kind,
        sourceUri: file.sourceUri,
      );
      _tracks.add(track);
      _invalidateTracksSnapshot();
      tracksBySourceUri[file.sourceUri] = track;
      importedTrackPaths.add(track.path);
      newlyImportedPaths.add(track.path);
    }

    final playlist = existingPlaylistIndex < 0
        ? MediaPlaylist(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            name: trimmedName,
            kind: MediaKind.audio,
            trackPaths: const [],
            sourceUri: sourceUri,
          )
        : _playlists[existingPlaylistIndex];
    final mergedPaths = <String>{
      ...playlist.trackPaths,
      ...importedTrackPaths,
    }.toList();
    final tracksByPath = {for (final track in _tracks) track.path: track};
    final kinds = mergedPaths
        .map((path) => tracksByPath[path]?.kind)
        .whereType<MediaKind>()
        .toSet();
    final kind = kinds.length > 1
        ? MediaKind.mixed
        : kinds.isEmpty
        ? playlist.kind
        : kinds.first;
    final updatedPlaylist = playlist.copyWith(
      kind: kind,
      trackPaths: mergedPaths,
    );
    if (existingPlaylistIndex < 0) {
      _playlists.add(updatedPlaylist);
    } else {
      _playlists[existingPlaylistIndex] = updatedPlaylist;
    }

    try {
      if (_tracks.length != previousTracks.length) await _save();
      await _savePlaylists();
    } catch (error, stackTrace) {
      _tracks
        ..clear()
        ..addAll(previousTracks);
      _invalidateTracksSnapshot();
      _playlists
        ..clear()
        ..addAll(previousPlaylists);
      try {
        await _save();
        await _savePlaylists();
      } catch (rollbackError) {
        throw StateError(
          'Folder import failed and its saved state could not be restored: '
          '$rollbackError',
        );
      }
      for (final path in newlyImportedPaths) {
        if (p.isWithin(managedDirectoryPath, path)) {
          final importedFile = File(path);
          if (await importedFile.exists()) await importedFile.delete();
        }
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
    return updatedPlaylist;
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
    if (playlist.kind != MediaKind.mixed && playlist.kind != track.kind) {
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

  bool canMergePlaylists(MediaPlaylist source, MediaPlaylist destination) {
    if (source.id == destination.id) return false;
    if (destination.kind == MediaKind.mixed ||
        source.kind == destination.kind) {
      return true;
    }
    if (source.kind != MediaKind.mixed) return false;
    final tracksByPath = {for (final track in _tracks) track.path: track};
    return source.trackPaths.every(
      (path) => tracksByPath[path]?.kind == destination.kind,
    );
  }

  Future<void> mergePlaylists({
    required String sourcePlaylistId,
    required String destinationPlaylistId,
    required bool move,
  }) async {
    if (sourcePlaylistId == destinationPlaylistId) {
      throw ArgumentError('A playlist cannot be merged into itself.');
    }
    final sourceIndex = _playlists.indexWhere(
      (playlist) => playlist.id == sourcePlaylistId,
    );
    final destinationIndex = _playlists.indexWhere(
      (playlist) => playlist.id == destinationPlaylistId,
    );
    if (sourceIndex < 0 || destinationIndex < 0) {
      throw StateError('A playlist no longer exists.');
    }
    final source = _playlists[sourceIndex];
    final destination = _playlists[destinationIndex];
    if (!canMergePlaylists(source, destination)) {
      throw ArgumentError('The playlists contain incompatible media types.');
    }

    final previousPlaylists = List<MediaPlaylist>.of(_playlists);
    final mergedPaths = <String>{
      ...destination.trackPaths,
      ...source.trackPaths,
    }.toList();
    final tracksByPath = {for (final track in _tracks) track.path: track};
    final kinds = mergedPaths
        .map((path) => tracksByPath[path]?.kind)
        .whereType<MediaKind>()
        .toSet();
    final destinationKind =
        destination.kind == MediaKind.mixed || kinds.length > 1
        ? MediaKind.mixed
        : kinds.isEmpty
        ? destination.kind
        : kinds.first;
    _playlists[destinationIndex] = destination.copyWith(
      kind: destinationKind,
      trackPaths: mergedPaths,
    );
    if (move) _playlists.removeAt(sourceIndex);

    try {
      await _savePlaylists();
    } catch (_) {
      _playlists
        ..clear()
        ..addAll(previousPlaylists);
      rethrow;
    }
    if (move) await _deleteManagedIcon(source.iconPath);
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
    _invalidateTracksSnapshot();
    try {
      await _save();
    } catch (_) {
      _tracks[index] = previous;
      _invalidateTracksSnapshot();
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
        _invalidateTracksSnapshot();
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
      _invalidateTracksSnapshot();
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
    _invalidateTracksSnapshot();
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
      _invalidateTracksSnapshot();
      _playlists
        ..clear()
        ..addAll(previousPlaylists);
      rethrow;
    }

    if (_isAndroid) {
      final managedPath = await _resolveManagedMediaPath(track.path);
      if (managedPath != null) await File(managedPath).delete();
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

  Future<String?> _resolveManagedMediaPath(String path) async {
    final mediaFile = File(path);
    final mediaDirectory = Directory(
      p.join(_supportDirectory.path, 'media'),
    );
    if (!await mediaFile.exists() || !await mediaDirectory.exists()) return null;
    final mediaDirectoryPath = await mediaDirectory.resolveSymbolicLinks();
    final resolvedPath = await mediaFile.resolveSymbolicLinks();
    return p.isWithin(mediaDirectoryPath, resolvedPath) ? resolvedPath : null;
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

class ImportedAndroidMediaFile {
  const ImportedAndroidMediaFile({
    required this.sourceUri,
    required this.path,
    required this.title,
  });

  final String sourceUri;
  final String path;
  final String title;
}

class _ImportResult {
  const _ImportResult({required this.tracks, required this.added});

  final List<MediaTrack> tracks;
  final int added;
}
