import 'package:spoffline/models/media_track.dart';

class MediaPlaylist {
  const MediaPlaylist({
    required this.id,
    required this.name,
    required this.kind,
    required this.trackPaths,
    this.iconPath,
  });

  final String id;
  final String name;
  final MediaKind kind;
  final List<String> trackPaths;
  final String? iconPath;

  MediaPlaylist copyWith({
    String? name,
    List<String>? trackPaths,
    String? iconPath,
  }) => MediaPlaylist(
    id: id,
    name: name ?? this.name,
    kind: kind,
    trackPaths: trackPaths ?? this.trackPaths,
    iconPath: iconPath ?? this.iconPath,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'trackPaths': trackPaths,
    'iconPath': iconPath,
  };

  factory MediaPlaylist.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid playlist entry.');
    }

    final id = value['id'];
    final name = value['name'];
    final kindName = value['kind'];
    final trackPaths = value['trackPaths'];
    final iconPath = value['iconPath'];
    final kind = MediaKind.values.where((item) => item.name == kindName);
    if (id is! String ||
        id.isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        kind.isEmpty ||
        trackPaths is! List ||
        trackPaths.any((path) => path is! String) ||
        (iconPath != null && iconPath is! String)) {
      throw const FormatException('Invalid playlist fields.');
    }

    return MediaPlaylist(
      id: id,
      name: name,
      kind: kind.first,
      trackPaths: List<String>.unmodifiable(trackPaths.cast<String>()),
      iconPath: iconPath as String?,
    );
  }
}
