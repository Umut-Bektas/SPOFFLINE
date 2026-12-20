import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spoffline/services/update_service.dart';

void main() {
  test('reports when no published release is available', () async {
    final service = UpdateService(fetchRelease: () async => null);

    expect(
      () => service.checkForUpdate(
        currentVersion: '1.0.0',
        assetName: 'spoffline-android.apk',
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('repository may be private'),
        ),
      ),
    );
  });

  test('returns a platform download when a newer release is available', () async {
    final service = UpdateService(
      fetchRelease: () async => {
        'tag_name': 'v1.2.0',
        'assets': [
          {
            'name': 'spoffline-android.apk',
            'browser_download_url':
                'https://github.com/Umut-Bektas/SPOFFLINE/releases/download/v1.2.0/spoffline-android.apk',
          },
        ],
      },
    );

    final update = await service.checkForUpdate(
      currentVersion: '1.1.9',
      assetName: 'spoffline-android.apk',
    );

    expect(update?.version, '1.2.0');
    expect(update?.assetName, 'spoffline-android.apk');
    expect(update?.downloadUri.host, 'github.com');
  });

  test('does not offer the same or an older release', () async {
    final service = UpdateService(
      fetchRelease: () async => {
        'tag_name': 'v1.2.0',
        'assets': <Map<String, Object?>>[],
      },
    );

    expect(
      await service.checkForUpdate(
        currentVersion: '1.2.0',
        assetName: 'spoffline-android.apk',
      ),
      isNull,
    );
    expect(
      await service.checkForUpdate(
        currentVersion: '1.3.0',
        assetName: 'spoffline-android.apk',
      ),
      isNull,
    );
  });

  test('reports when a newer release has no asset for this platform', () async {
    final service = UpdateService(
      fetchRelease: () async => {
        'tag_name': 'v1.3.0',
        'assets': [
          {
            'name': 'spoffline-windows-setup.exe',
            'browser_download_url':
                'https://github.com/Umut-Bektas/SPOFFLINE/releases/download/v1.3.0/spoffline-windows-setup.exe',
          },
        ],
      },
    );

    expect(
      () => service.checkForUpdate(
        currentVersion: '1.2.0',
        assetName: 'spoffline-android.apk',
      ),
      throwsA(isA<PlatformUpdateUnavailableException>()),
    );
  });

  test('rejects download links outside GitHub releases', () async {
    final service = UpdateService(
      fetchRelease: () async => {
        'tag_name': 'v1.2.0',
        'assets': [
          {
            'name': 'spoffline-windows-setup.exe',
            'browser_download_url':
                'https://example.com/installer.exe',
          },
        ],
      },
    );

    expect(
      () => service.checkForUpdate(
        currentVersion: '1.1.0',
        assetName: 'spoffline-windows-setup.exe',
      ),
      throwsFormatException,
    );
  });

  test('downloads an update to a temporary file and reports progress', () async {
    final directory = await Directory.systemTemp.createTemp('spoffline-test-');
    addTearDown(() => directory.delete(recursive: true));
    final service = UpdateService(
      fetchAsset: (uri, cancellation) async => UpdateAssetResponse(
        body: Stream.fromIterable([
          [1, 2],
          [3, 4],
        ]),
        contentLength: 4,
      ),
    );
    final progress = <(int, int?)>[];

    final file = await service.downloadUpdate(
      update: UpdateInfo(
        version: '1.2.0',
        assetName: 'spoffline-android.apk',
        downloadUri: Uri.parse(
          'https://github.com/Umut-Bektas/SPOFFLINE/releases/download/v1.2.0/spoffline-android.apk',
        ),
      ),
      destinationDirectory: directory,
      cancellation: UpdateDownloadCancellation(),
      onProgress: (downloaded, total) => progress.add((downloaded, total)),
    );

    expect(file.existsSync(), isTrue);
    expect(await file.readAsBytes(), [1, 2, 3, 4]);
    expect(progress, [(2, 4), (4, 4)]);
  });

  test('removes incomplete update files after a failed download', () async {
    final directory = await Directory.systemTemp.createTemp('spoffline-test-');
    addTearDown(() => directory.delete(recursive: true));
    final service = UpdateService(
      fetchAsset: (uri, cancellation) async => UpdateAssetResponse(
        body: Stream.value([1, 2]),
        contentLength: 4,
      ),
    );

    await expectLater(
      service.downloadUpdate(
        update: UpdateInfo(
          version: '1.2.0',
          assetName: 'spoffline-android.apk',
          downloadUri: Uri.parse(
            'https://github.com/Umut-Bektas/SPOFFLINE/releases/download/v1.2.0/spoffline-android.apk',
          ),
        ),
        destinationDirectory: directory,
        cancellation: UpdateDownloadCancellation(),
        onProgress: (_, _) {},
      ),
      throwsA(isA<HttpException>()),
    );

    expect(
      Directory('${directory.path}${Platform.pathSeparator}spoffline-update')
          .listSync(),
      isEmpty,
    );
  });

  test('does not start a download after it has been cancelled', () async {
    final directory = await Directory.systemTemp.createTemp('spoffline-test-');
    addTearDown(() => directory.delete(recursive: true));
    final cancellation = UpdateDownloadCancellation()..cancel();
    var fetched = false;
    final service = UpdateService(
      fetchAsset: (uri, token) async {
        fetched = true;
        return UpdateAssetResponse(
          body: const Stream<List<int>>.empty(),
          contentLength: 0,
        );
      },
    );

    await expectLater(
      service.downloadUpdate(
        update: UpdateInfo(
          version: '1.2.0',
          assetName: 'spoffline-android.apk',
          downloadUri: Uri.parse(
            'https://github.com/Umut-Bektas/SPOFFLINE/releases/download/v1.2.0/spoffline-android.apk',
          ),
        ),
        destinationDirectory: directory,
        cancellation: cancellation,
        onProgress: (_, _) {},
      ),
      throwsA(isA<UpdateDownloadCancelledException>()),
    );
    expect(fetched, isFalse);
  });

  test('refuses to download a manually constructed untrusted update', () async {
    final directory = await Directory.systemTemp.createTemp('spoffline-test-');
    addTearDown(() => directory.delete(recursive: true));
    var fetched = false;
    final service = UpdateService(
      fetchAsset: (uri, cancellation) async {
        fetched = true;
        return UpdateAssetResponse(
          body: const Stream<List<int>>.empty(),
          contentLength: 0,
        );
      },
    );

    await expectLater(
      service.downloadUpdate(
        update: UpdateInfo(
          version: '1.2.0',
          assetName: 'spoffline-android.apk',
          downloadUri: Uri.parse('https://example.com/update.apk'),
        ),
        destinationDirectory: directory,
        cancellation: UpdateDownloadCancellation(),
        onProgress: (_, _) {},
      ),
      throwsFormatException,
    );
    expect(fetched, isFalse);
  });

  test('cancels an active download and removes its partial file', () async {
    final directory = await Directory.systemTemp.createTemp('spoffline-test-');
    addTearDown(() => directory.delete(recursive: true));
    final cancellation = UpdateDownloadCancellation();
    final service = UpdateService(
      fetchAsset: (uri, token) async => UpdateAssetResponse(
        body: Stream.fromIterable([
          [1, 2],
          [3, 4],
        ]),
        contentLength: 4,
      ),
    );

    await expectLater(
      service.downloadUpdate(
        update: UpdateInfo(
          version: '1.2.0',
          assetName: 'spoffline-android.apk',
          downloadUri: Uri.parse(
            'https://github.com/Umut-Bektas/SPOFFLINE/releases/download/v1.2.0/spoffline-android.apk',
          ),
        ),
        destinationDirectory: directory,
        cancellation: cancellation,
        onProgress: (_, _) => cancellation.cancel(),
      ),
      throwsA(isA<UpdateDownloadCancelledException>()),
    );

    expect(
      Directory('${directory.path}${Platform.pathSeparator}spoffline-update')
          .listSync(),
      isEmpty,
    );
  });
}
