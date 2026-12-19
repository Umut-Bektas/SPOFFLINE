import 'dart:convert';
import 'dart:io';

typedef ReleaseFetcher = Future<Map<String, Object?>?> Function();

class UpdateInfo {
  const UpdateInfo({required this.version, required this.downloadUri});

  final String version;
  final Uri downloadUri;
}

class PlatformUpdateUnavailableException implements Exception {
  const PlatformUpdateUnavailableException(this.version);

  final String version;

  @override
  String toString() =>
      'Release $version does not include an update for this platform.';
}

class UpdateService {
  UpdateService({ReleaseFetcher? fetchRelease})
    : _fetchRelease = fetchRelease ?? _fetchLatestRelease;

  static final _latestReleaseUri = Uri.https(
    'api.github.com',
    '/repos/Umut-Bektas/SPOFFLINE/releases/latest',
  );

  final ReleaseFetcher _fetchRelease;

  Future<UpdateInfo?> checkForUpdate({
    required String currentVersion,
    required String assetName,
  }) async {
    final release = await _fetchRelease();
    if (release == null) {
      throw StateError(
        'No public GitHub release is available. The repository may be private '
        'or have no published releases.',
      );
    }

    final tagName = release['tag_name'];
    if (tagName is! String) {
      throw const FormatException('The latest release has no version tag.');
    }

    final latestVersion = _versionParts(tagName);
    final installedVersion = _versionParts(currentVersion);
    if (latestVersion == null || installedVersion == null) {
      throw FormatException(
        'Could not compare app versions "$currentVersion" and "$tagName".',
      );
    }

    var isNewer = false;
    for (var index = 0; index < latestVersion.length; index++) {
      if (latestVersion[index] == installedVersion[index]) continue;
      isNewer = latestVersion[index] > installedVersion[index];
      break;
    }
    if (!isNewer) return null;

    final assets = release['assets'];
    if (assets is! List) {
      throw const FormatException('The latest release has no asset list.');
    }

    for (final asset in assets) {
      if (asset is! Map<String, dynamic> || asset['name'] != assetName) {
        continue;
      }
      final downloadUrl = asset['browser_download_url'];
      if (downloadUrl is! String) {
        throw const FormatException(
          'The update download URL is missing from the release.',
        );
      }

      final downloadUri = Uri.tryParse(downloadUrl);
      if (downloadUri == null ||
          downloadUri.scheme != 'https' ||
          downloadUri.host != 'github.com' ||
          !downloadUri.path.startsWith(
            '/Umut-Bektas/SPOFFLINE/releases/download/',
          )) {
        throw const FormatException(
          'The update download URL is not a trusted spoffline release URL.',
        );
      }

      return UpdateInfo(
        version: tagName.replaceFirst(RegExp(r'^v'), ''),
        downloadUri: downloadUri,
      );
    }

    throw PlatformUpdateUnavailableException(
      tagName.replaceFirst(RegExp(r'^v'), ''),
    );
  }

  static List<int>? _versionParts(String version) {
    final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:\+\d+)?$')
        .firstMatch(version);
    if (match == null) return null;
    return [
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    ];
  }

  static Future<Map<String, Object?>?> _fetchLatestRelease() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client
          .getUrl(_latestReleaseUri)
          .timeout(const Duration(seconds: 8));
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'spoffline');

      final response = await request
          .close()
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == HttpStatus.notFound) return null;
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'GitHub returned HTTP ${response.statusCode}.',
          uri: _latestReleaseUri,
        );
      }

      final body = await utf8
          .decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException(
          'The latest release response has an invalid format.',
        );
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }
}
