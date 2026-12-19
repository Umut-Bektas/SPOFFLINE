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
}
