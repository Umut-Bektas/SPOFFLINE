import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spoffline/models/media_track.dart';

class LocalLibrary {
  LocalLibrary(this._preferences, this._supportDirectory, this._isAndroid);

  static const _storageKey = 'library.tracks';

  final SharedPreferences _preferences;
  final Directory _supportDirectory;
  final bool _isAndroid;
  final List<MediaTrack> _tracks = [];

  List<MediaTrack> get tracks => List.unmodifiable(_tracks);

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
    return _addPaths(paths);
  }

  Future<int> _addPaths(Iterable<String> paths) async {
    var added = 0;
    for (final sourcePath in paths) {
      if (!_isSupported(sourcePath)) {
        throw FormatException(
          'Only MP3 and MP4 files are supported: $sourcePath',
        );
      }
      if (_tracks.any((track) => p.equals(track.path, sourcePath))) continue;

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
    }
    return added;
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
