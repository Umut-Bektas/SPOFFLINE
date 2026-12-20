import 'package:path/path.dart' as p;

enum MediaKind { audio, video, mixed }

class MediaTrack {
  const MediaTrack({
    required this.title,
    required this.path,
    required this.kind,
    this.sourceUri,
  });

  final String title;
  final String path;
  final MediaKind kind;
  final String? sourceUri;

  String get extension => p.extension(path).replaceFirst('.', '').toUpperCase();

  MediaTrack copyWith({String? title}) =>
      MediaTrack(
        title: title ?? this.title,
        path: path,
        kind: kind,
        sourceUri: sourceUri,
      );

  Map<String, Object?> toJson() => {
    'title': title,
    'path': path,
    'kind': kind.name,
    'sourceUri': sourceUri,
  };

  factory MediaTrack.fromPath(String path) {
    final extension = p.extension(path).toLowerCase();
    final kind = switch (extension) {
      '.mp3' => MediaKind.audio,
      '.mp4' => MediaKind.video,
      _ => throw FormatException('Unsupported media type: $extension'),
    };

    return MediaTrack(
      title: p.basenameWithoutExtension(path),
      path: path,
      kind: kind,
    );
  }

  factory MediaTrack.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid library entry.');
    }

    final title = value['title'];
    final path = value['path'];
    final kind = value['kind'];
    final sourceUri = value['sourceUri'];
    if (title is! String ||
        path is! String ||
        kind is! String ||
        (sourceUri != null && sourceUri is! String)) {
      throw const FormatException('Invalid library entry fields.');
    }

    final track = MediaTrack.fromPath(path);
    if (track.kind.name != kind) {
      throw const FormatException(
        'Library media type does not match its file.',
      );
    }

    return MediaTrack(
      title: title,
      path: path,
      kind: track.kind,
      sourceUri: sourceUri as String?,
    );
  }
}
