import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spoffline/models/media_track.dart';

class LocalLibrary {
  LocalLibrary(this._preferences, this._supportDirectory, this._isAndroid);

  static const _storageKey = 'library.tracks';
  static const _playbackKey = 'playback.last';

  final SharedPreferences _preferences;
  final Directory _supportDirectory;
  final bool _isAndroid;
  final List<MediaTrack> _tracks = [];

  List<MediaTrack> get tracks => List.unmodifiable(_tracks);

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
    if (serialized == null) return;

    final decoded = jsonDecode(serialized);
    if (decoded is! List) {
      throw const FormatException('The saved library has an invalid format.');
    }

    _tracks
      ..clear()
      ..addAll(decoded.map(MediaTrack.fromJson));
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
    for (final sourcePath in paths) {
      if (!_isSupported(sourcePath)) {
        throw FormatException(
          'Only MP3 and MP4 files are supported: $sourcePath',
        );
      }
      final existing = _tracks.where(
        (track) => p.equals(track.path, sourcePath),
      );
      if (existing.isNotEmpty) {
        importedTracks.add(existing.first);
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
      String? copiedPath;
      if (_isAndroid) {
        final mediaDirectory = Directory(
          p.join(_supportDirectory.path, 'media'),
        );
        await mediaDirectory.create(recursive: true);
        copiedPath = p.join(
          mediaDirectory.path,
          '${DateTime.now().microsecondsSinceEpoch}_${p.basename(sourcePath)}',
        );
        await source.copy(copiedPath);
        storedPath = copiedPath;
      }

      final sourceTrack = MediaTrack.fromPath(sourcePath);
      final track = MediaTrack(
        title: sourceTrack.title,
        path: storedPath,
        kind: sourceTrack.kind,
      );
      _tracks.add(track);
      try {
        await _save();
      } catch (_) {
        _tracks.remove(track);
        if (copiedPath != null) await File(copiedPath).delete();
        rethrow;
      }
      added++;
      importedTracks.add(track);
    }
    return _ImportResult(tracks: importedTracks, added: added);
  }

  Future<void> remove(MediaTrack track) async {
    final index = _tracks.indexOf(track);
    if (index < 0) return;

    _tracks.removeAt(index);
    try {
      await _save();
    } catch (_) {
      _tracks.insert(index, track);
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
