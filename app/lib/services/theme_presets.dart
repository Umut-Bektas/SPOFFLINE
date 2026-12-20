import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemePreset {
  const ThemePreset({
    required this.name,
    required this.primaryColor,
    required this.accentColor,
    required this.backgroundColor,
  });

  final String name;
  final Color primaryColor;
  final Color accentColor;
  final Color backgroundColor;

  Map<String, Object> toJson() => {
    'name': name,
    'primaryColor': primaryColor.toARGB32(),
    'accentColor': accentColor.toARGB32(),
    'backgroundColor': backgroundColor.toARGB32(),
  };

  factory ThemePreset.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid theme preset.');
    }
    final name = value['name'];
    final primaryColor = value['primaryColor'];
    final accentColor = value['accentColor'];
    final backgroundColor = value['backgroundColor'];
    if (name is! String ||
        name.trim().isEmpty ||
        primaryColor is! int ||
        accentColor is! int ||
        backgroundColor is! int) {
      throw const FormatException('Invalid theme preset fields.');
    }
    return ThemePreset(
      name: name,
      primaryColor: Color(primaryColor),
      accentColor: Color(accentColor),
      backgroundColor: Color(backgroundColor),
    );
  }
}

class ThemePresetStore {
  static const _storageKey = 'theme.presets';

  static Future<List<ThemePreset>> load() async {
    final preferences = await SharedPreferences.getInstance();
    final serialized = preferences.getString(_storageKey);
    if (serialized == null) return const [];
    final decoded = jsonDecode(serialized);
    if (decoded is! List) {
      throw const FormatException('Saved theme presets have an invalid format.');
    }
    return List<ThemePreset>.unmodifiable(decoded.map(ThemePreset.fromJson));
  }

  static Future<void> save(ThemePreset preset) async {
    final name = preset.name.trim();
    if (name.isEmpty) {
      throw ArgumentError.value(preset.name, 'name', 'Preset name is required.');
    }
    final presets = await load();
    if (presets.any(
      (item) => item.name.toLowerCase() == name.toLowerCase(),
    )) {
      throw StateError('A preset with that name already exists.');
    }
    final updated = [
      ...presets,
      ThemePreset(
        name: name,
        primaryColor: preset.primaryColor,
        accentColor: preset.accentColor,
        backgroundColor: preset.backgroundColor,
      ),
    ];
    await _write(updated);
  }

  static Future<void> delete(String name) async {
    final presets = await load();
    final updated = presets.where((preset) => preset.name != name).toList();
    if (updated.length == presets.length) return;
    await _write(updated);
  }

  static Future<void> _write(List<ThemePreset> presets) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      _storageKey,
      jsonEncode(presets.map((preset) => preset.toJson()).toList()),
    );
    if (!saved) throw StateError('Theme presets could not be saved.');
  }
}
