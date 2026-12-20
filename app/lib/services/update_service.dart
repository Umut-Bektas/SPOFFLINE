import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef ReleaseFetcher = Future<Map<String, Object?>?> Function();
typedef UpdateAssetFetcher =
    Future<UpdateAssetResponse> Function(
      Uri uri,
      UpdateDownloadCancellation cancellation,
    );

class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.assetName,
    required this.downloadUri,
  });

  final String version;
  final String assetName;
  final Uri downloadUri;
}

class UpdateAssetResponse {
  const UpdateAssetResponse({
    required this.body,
    required this.contentLength,
    this.close,
  });

  final Stream<List<int>> body;
  final int contentLength;
  final void Function()? close;
}

class UpdateDownloadCancellation {
  final Completer<void> _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }
}

class UpdateDownloadCancelledException implements Exception {
  const UpdateDownloadCancelledException();
}

class PlatformUpdateUnavailableException implements Exception {
  const PlatformUpdateUnavailableException(this.version);

  final String version;

  @override
  String toString() =>
      'Release $version does not include an update for this platform.';
}

class UpdateService {
  UpdateService({
    ReleaseFetcher? fetchRelease,
    UpdateAssetFetcher? fetchAsset,
  }) : _fetchRelease = fetchRelease ?? _fetchLatestRelease,
       _fetchAsset = fetchAsset ?? _fetchReleaseAsset;

  static final _latestReleaseUri = Uri.https(
    'api.github.com',
    '/repos/Umut-Bektas/SPOFFLINE/releases/latest',
  );
  static const _requestTimeout = Duration(seconds: 8);
  static const _downloadIdleTimeout = Duration(seconds: 30);
  static const _maxRedirects = 5;

  final ReleaseFetcher _fetchRelease;
  final UpdateAssetFetcher _fetchAsset;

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
      if (downloadUri == null || !_isReleaseDownloadUri(downloadUri)) {
        throw const FormatException(
          'The update download URL is not a trusted spoffline release URL.',
        );
      }

      return UpdateInfo(
        version: tagName.replaceFirst(RegExp(r'^v'), ''),
        assetName: assetName,
        downloadUri: downloadUri,
      );
    }

    throw PlatformUpdateUnavailableException(
      tagName.replaceFirst(RegExp(r'^v'), ''),
    );
  }

  Future<File> downloadUpdate({
    required UpdateInfo update,
    required Directory destinationDirectory,
    required UpdateDownloadCancellation cancellation,
    required void Function(int downloadedBytes, int? totalBytes) onProgress,
  }) async {
    if (!_isReleaseDownloadUri(update.downloadUri) ||
        !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(update.assetName)) {
      throw const FormatException('The update asset is not trusted.');
    }
    if (cancellation.isCancelled) {
      throw const UpdateDownloadCancelledException();
    }

    final updateDirectory = Directory(
      '${destinationDirectory.path}${Platform.pathSeparator}spoffline-update',
    );
    await updateDirectory.create(recursive: true);

    final destination = File(
      '${updateDirectory.path}${Platform.pathSeparator}${update.assetName}',
    );
    final partial = File('${destination.path}.part');
    UpdateAssetResponse? response;
    IOSink? sink;
    var completed = false;

    try {
      response = await _fetchAsset(update.downloadUri, cancellation);
      if (response.contentLength == 0) {
        throw const HttpException('The update download is empty.');
      }

      sink = partial.openWrite();
      var downloadedBytes = 0;
      await for (final chunk in response.body.timeout(_downloadIdleTimeout)) {
        if (cancellation.isCancelled) {
          throw const UpdateDownloadCancelledException();
        }
        downloadedBytes += chunk.length;
        if (response.contentLength >= 0 &&
            downloadedBytes > response.contentLength) {
          throw const HttpException(
            'The update download exceeded its declared size.',
          );
        }
        sink.add(chunk);
        onProgress(
          downloadedBytes,
          response.contentLength >= 0 ? response.contentLength : null,
        );
      }
      if (cancellation.isCancelled) {
        throw const UpdateDownloadCancelledException();
      }
      if (downloadedBytes == 0 ||
          (response.contentLength >= 0 &&
              downloadedBytes != response.contentLength)) {
        throw const HttpException('The update download was incomplete.');
      }

      await sink.flush();
      await sink.close();
      sink = null;
      if (await destination.exists()) await destination.delete();
      await partial.rename(destination.path);
      completed = true;
      return destination;
    } catch (_) {
      if (cancellation.isCancelled) {
        throw const UpdateDownloadCancelledException();
      }
      rethrow;
    } finally {
      await sink?.close();
      response?.close?.call();
      if (!completed && await partial.exists()) await partial.delete();
    }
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
      ..connectionTimeout = _requestTimeout;
    try {
      final request = await client
          .getUrl(_latestReleaseUri)
          .timeout(_requestTimeout);
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'spoffline');

      final response = await request.close().timeout(_requestTimeout);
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
          .timeout(_requestTimeout);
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

  static bool _isReleaseDownloadUri(Uri uri) =>
      uri.scheme == 'https' &&
      uri.host == 'github.com' &&
      uri.userInfo.isEmpty &&
      (!uri.hasPort || uri.port == 443) &&
      uri.path.startsWith(
        '/Umut-Bektas/SPOFFLINE/releases/download/',
      );

  static Future<UpdateAssetResponse> _fetchReleaseAsset(
    Uri uri,
    UpdateDownloadCancellation cancellation,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = _requestTimeout;
    unawaited(
      cancellation.whenCancelled.then((_) => client.close(force: true)),
    );
    var currentUri = uri;
    try {
      for (var redirects = 0; ; redirects++) {
        if (!_isTrustedAssetRequestUri(currentUri)) {
          throw const FormatException(
            'The update server redirected to an untrusted URL.',
          );
        }
        if (cancellation.isCancelled) {
          throw const UpdateDownloadCancelledException();
        }

        final request = await client
            .getUrl(currentUri)
            .timeout(_requestTimeout);
        request.followRedirects = false;
        request.headers
          ..set(HttpHeaders.acceptHeader, 'application/octet-stream')
          ..set(HttpHeaders.userAgentHeader, 'spoffline');
        final response = await request.close().timeout(_requestTimeout);

        if (_isRedirect(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          await response.drain<void>();
          if (location == null || redirects >= _maxRedirects) {
            throw const HttpException(
              'The update server returned an invalid redirect.',
            );
          }
          currentUri = currentUri.resolve(location);
          continue;
        }
        if (response.statusCode != HttpStatus.ok) {
          await response.drain<void>();
          throw HttpException(
            'The update server returned HTTP ${response.statusCode}.',
            uri: currentUri,
          );
        }

        return UpdateAssetResponse(
          body: response,
          contentLength: response.contentLength,
          close: () => client.close(force: true),
        );
      }
    } catch (_) {
      client.close(force: true);
      rethrow;
    }
  }

  static bool _isRedirect(int statusCode) =>
      statusCode == HttpStatus.movedPermanently ||
      statusCode == HttpStatus.found ||
      statusCode == HttpStatus.seeOther ||
      statusCode == HttpStatus.temporaryRedirect ||
      statusCode == HttpStatus.permanentRedirect;

  static bool _isTrustedAssetRequestUri(Uri uri) =>
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      (!uri.hasPort || uri.port == 443) &&
      ((_isReleaseDownloadUri(uri)) ||
          uri.host == 'release-assets.githubusercontent.com' ||
          uri.host == 'objects.githubusercontent.com');
}
