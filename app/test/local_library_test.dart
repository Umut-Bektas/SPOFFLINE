import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spoffline/models/media_track.dart';
import 'package:spoffline/services/local_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Android imports persist a private copy without deleting the source',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final supportDirectory = await Directory.systemTemp.createTemp();
      final source = File('${supportDirectory.path}/song.mp3');
      await source.writeAsBytes([1, 2, 3, 4]);
      addTearDown(() => supportDirectory.delete(recursive: true));

      final library = LocalLibrary(preferences, supportDirectory, true);
      final imported = await library.importPaths([source.path]);

      expect(imported, 1);
      final savedTrack = library.tracks.single;
      expect(savedTrack.path, isNot(source.path));
      expect(await File(savedTrack.path).readAsBytes(), [1, 2, 3, 4]);
      await library.savePlaybackState(savedTrack, const Duration(seconds: 42));

      final restored = LocalLibrary(preferences, supportDirectory, true);
      await restored.load();
      expect(restored.tracks.single.title, 'song');
      expect(restored.playbackCheckpoint?.path, savedTrack.path);
      expect(
        restored.playbackCheckpoint?.position,
        const Duration(seconds: 42),
      );

      await restored.remove(restored.tracks.single);
      expect(await File(savedTrack.path).exists(), isFalse);
      expect(await source.exists(), isTrue);
    },
  );

  test('only MP3 and MP4 media are accepted', () {
    expect(MediaTrack.fromPath('/music/song.mp3').kind, MediaKind.audio);
    expect(MediaTrack.fromPath('/videos/clip.mp4').kind, MediaKind.video);
    expect(
      () => MediaTrack.fromPath('/music/track.wav'),
      throwsFormatException,
    );
  });

  test(
    'desktop selection keeps the original path and restores play position',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final supportDirectory = await Directory.systemTemp.createTemp();
      final source = File('${supportDirectory.path}/song.mp3');
      await source.writeAsBytes([5, 6, 7]);
      addTearDown(() => supportDirectory.delete(recursive: true));

      final library = LocalLibrary(preferences, supportDirectory, false);
      final selected = await library.importAndGetTracks([source.path]);
      expect(selected.single.path, source.path);
      expect(await source.readAsBytes(), [5, 6, 7]);

      await library.savePlaybackState(
        selected.single,
        const Duration(minutes: 1, seconds: 15),
      );
      final reopened = LocalLibrary(preferences, supportDirectory, false);
      await reopened.load();

      expect(reopened.tracks.single.path, source.path);
      expect(reopened.playbackCheckpoint?.path, source.path);
      expect(
        reopened.playbackCheckpoint?.position,
        const Duration(minutes: 1, seconds: 15),
      );
      expect(await source.exists(), isTrue);
    },
  );

  test(
    'folder scans recurse, filter media, and avoid duplicate paths',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final supportDirectory = await Directory.systemTemp.createTemp();
      final nestedDirectory = Directory('${supportDirectory.path}/nested');
      await nestedDirectory.create();
      await File('${supportDirectory.path}/song.mp3').writeAsBytes([1]);
      await File('${nestedDirectory.path}/clip.mp4').writeAsBytes([2]);
      await File('${nestedDirectory.path}/cover.jpg').writeAsBytes([3]);
      addTearDown(() => supportDirectory.delete(recursive: true));

      final library = LocalLibrary(preferences, supportDirectory, false);
      expect(await library.scanDirectory(supportDirectory.path), 2);
      expect(await library.scanDirectory(supportDirectory.path), 0);
      expect(library.tracks.map((track) => track.title).toSet(), {
        'song',
        'clip',
      });
    },
  );
}
