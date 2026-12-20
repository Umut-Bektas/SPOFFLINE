import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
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
    'track snapshots stay immutable and stable as the library changes',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final supportDirectory = await Directory.systemTemp.createTemp();
      final source = File('${supportDirectory.path}/song.mp3');
      await source.writeAsBytes([1, 2, 3]);
      addTearDown(() => supportDirectory.delete(recursive: true));

      final library = LocalLibrary(preferences, supportDirectory, false);
      final emptySnapshot = library.tracks;
      final track = (await library.importAndGetTracks([source.path])).single;
      final importedSnapshot = library.tracks;

      expect(emptySnapshot, isEmpty);
      expect(importedSnapshot.single.title, 'song');
      await library.renameTrack(track, 'renamed');

      expect(importedSnapshot.single.title, 'song');
      expect(library.tracks.single.title, 'renamed');
      expect(() => importedSnapshot.add(track), throwsUnsupportedError);
    },
  );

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

  test('playlists and renamed media persist across restarts', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final supportDirectory = await Directory.systemTemp.createTemp();
    final source = File('${supportDirectory.path}/song.mp3');
    final icon = File('${supportDirectory.path}/cover.png');
    await source.writeAsBytes([1, 2, 3]);
    await icon.writeAsBytes([4, 5, 6]);
    addTearDown(() => supportDirectory.delete(recursive: true));

    final library = LocalLibrary(preferences, supportDirectory, false);
    final track = (await library.importAndGetTracks([source.path])).single;
    final playlist = await library.createPlaylist(
      name: '  Favorites  ',
      kind: MediaKind.audio,
    );
    await library.addTrackToPlaylist(playlist.id, track);
    await library.renamePlaylist(playlist.id, 'Morning mix');
    await library.renameTrack(track, 'Morning light');
    await library.setPlaylistIconFromPath(playlist.id, icon.path);

    final restored = LocalLibrary(preferences, supportDirectory, false);
    await restored.load();
    expect(restored.playlists.single.name, 'Morning mix');
    expect(restored.playlists.single.kind, MediaKind.audio);
    expect(restored.playlists.single.trackPaths, [source.path]);
    expect(
      await File(restored.playlists.single.iconPath!).readAsBytes(),
      [4, 5, 6],
    );
    expect(restored.tracks.single.title, 'Morning light');

    await restored.remove(restored.tracks.single);
    expect(restored.playlists.single.trackPaths, isEmpty);
    await restored.deletePlaylist(playlist.id);
    expect(restored.playlists, isEmpty);
  });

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

  test(
    'Android folder imports persist mixed media and deduplicate by URI',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final supportDirectory = await Directory.systemTemp.createTemp();
      final mediaDirectory = Directory('${supportDirectory.path}/media');
      await mediaDirectory.create();
      final audio = File('${mediaDirectory.path}/audio.mp3');
      final video = File('${mediaDirectory.path}/video.mp4');
      await audio.writeAsBytes([1, 2]);
      await video.writeAsBytes([3, 4]);
      final resolvedAudioPath = await audio.resolveSymbolicLinks();
      final resolvedVideoPath = await video.resolveSymbolicLinks();
      addTearDown(() => supportDirectory.delete(recursive: true));

      final library = LocalLibrary(preferences, supportDirectory, true);
      final imported = [
        ImportedAndroidMediaFile(
          sourceUri: 'content://media/audio',
          path: audio.path,
          title: 'audio',
        ),
        ImportedAndroidMediaFile(
          sourceUri: 'content://media/video',
          path: video.path,
          title: 'video',
        ),
      ];
      final playlist = await library.importAndroidFolder(
        name: 'Trips',
        sourceUri: 'content://tree/trips',
        files: imported,
      );

      expect(playlist?.kind, MediaKind.mixed);
      expect(playlist?.trackPaths, [
        resolvedAudioPath,
        resolvedVideoPath,
      ]);
      await library.importAndroidFolder(
        name: 'Trips',
        sourceUri: 'content://tree/trips',
        files: imported,
      );
      expect(library.tracks, hasLength(2));
      expect(library.playlists, hasLength(1));

      final restored = LocalLibrary(preferences, supportDirectory, true);
      await restored.load();
      expect(restored.playlists.single.kind, MediaKind.mixed);
      expect(restored.playlists.single.trackPaths, [
        resolvedAudioPath,
        resolvedVideoPath,
      ]);
    },
  );

  test(
    'Android folder import normalizes an aliased app storage path',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final supportDirectory = await Directory.systemTemp.createTemp();
      final aliasDirectory = await Directory.systemTemp.createTemp();
      final mediaDirectory = Directory(
        p.join(supportDirectory.path, 'media'),
      );
      await mediaDirectory.create();
      final sourceFile = File(p.join(mediaDirectory.path, 'song.mp3'));
      await sourceFile.writeAsBytes([1, 2, 3]);
      final alias = Link(p.join(aliasDirectory.path, 'app-files'));
      await alias.create(supportDirectory.path);
      addTearDown(() async {
        await aliasDirectory.delete(recursive: true);
        await supportDirectory.delete(recursive: true);
      });

      final library = LocalLibrary(preferences, supportDirectory, true);
      final playlist = await library.importAndroidFolder(
        name: 'Aliased folder',
        sourceUri: 'content://tree/alias',
        files: [
          ImportedAndroidMediaFile(
            sourceUri: 'content://media/aliased-song',
            path: p.join(alias.path, 'media', 'song.mp3'),
            title: 'song',
          ),
        ],
      );

      expect(playlist, isNotNull);
      expect(
        library.tracks.single.path,
        await sourceFile.resolveSymbolicLinks(),
      );
      final outsideFile = File(p.join(aliasDirectory.path, 'outside.mp3'));
      await outsideFile.writeAsBytes([4, 5, 6]);
      final escapingLink = Link(p.join(mediaDirectory.path, 'outside.mp3'));
      await escapingLink.create(outsideFile.path);
      await expectLater(
        library.importAndroidFolder(
          name: 'Outside folder',
          sourceUri: 'content://tree/outside',
          files: [
            ImportedAndroidMediaFile(
              sourceUri: 'content://media/outside',
              path: escapingLink.path,
              title: 'outside',
            ),
          ],
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await outsideFile.exists(), isTrue);

      await library.remove(library.tracks.single);
      expect(await sourceFile.exists(), isFalse);
    },
    skip: Platform.isWindows
        ? 'Directory symlinks are unavailable on Windows.'
        : false,
  );

  test('playlist copy and move never alter the media file', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final supportDirectory = await Directory.systemTemp.createTemp();
    final sourceFile = File('${supportDirectory.path}/song.mp3');
    await sourceFile.writeAsBytes([1, 2, 3]);
    addTearDown(() => supportDirectory.delete(recursive: true));

    final library = LocalLibrary(preferences, supportDirectory, false);
    final track = (await library.importAndGetTracks([sourceFile.path])).single;
    final source = await library.createPlaylist(
      name: 'Source',
      kind: MediaKind.audio,
    );
    final copyDestination = await library.createPlaylist(
      name: 'Copy',
      kind: MediaKind.audio,
    );
    await library.addTrackToPlaylist(source.id, track);

    await library.mergePlaylists(
      sourcePlaylistId: source.id,
      destinationPlaylistId: copyDestination.id,
      move: false,
    );
    expect(
      library.playlists.map((playlist) => playlist.id),
      contains(source.id),
    );
    expect(
      library.playlists
          .singleWhere((playlist) => playlist.id == copyDestination.id)
          .trackPaths,
      [track.path],
    );
    expect(await sourceFile.exists(), isTrue);

    final moveDestination = await library.createPlaylist(
      name: 'Move',
      kind: MediaKind.audio,
    );
    await library.mergePlaylists(
      sourcePlaylistId: source.id,
      destinationPlaylistId: moveDestination.id,
      move: true,
    );
    expect(
      library.playlists.map((playlist) => playlist.id),
      isNot(contains(source.id)),
    );
    expect(
      library.playlists
          .singleWhere((playlist) => playlist.id == moveDestination.id)
          .trackPaths,
      [track.path],
    );
    expect(await sourceFile.exists(), isTrue);
  });

  test(
    'persists valid imports when a later path in the batch is invalid',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final supportDirectory = await Directory.systemTemp.createTemp();
      final source = File('${supportDirectory.path}/song.mp3');
      final invalid = File('${supportDirectory.path}/notes.txt');
      await source.writeAsBytes([1]);
      await invalid.writeAsBytes([2]);
      addTearDown(() => supportDirectory.delete(recursive: true));

      final library = LocalLibrary(preferences, supportDirectory, false);
      await expectLater(
        library.importPaths([source.path, invalid.path]),
        throwsFormatException,
      );

      final restored = LocalLibrary(preferences, supportDirectory, false);
      await restored.load();
      expect(restored.tracks.map((track) => track.path), [source.path]);
    },
  );
}
