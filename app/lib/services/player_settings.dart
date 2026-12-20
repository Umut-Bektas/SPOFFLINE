import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppLayout { classic, unified, spoffline }

class PlayerSettings {
  const PlayerSettings({
    required this.isTurkish,
    required this.themeMode,
    required this.primaryColor,
    required this.accentColor,
    required this.backgroundColor,
    this.layout = AppLayout.spoffline,
    this.tintLogoWithTheme = false,
  });

  static const _languageKey = 'settings.isTurkish';
  static const _darkThemeKey = 'settings.isDarkTheme';
  static const _primaryColorKey = 'theme.primaryColor';
  static const _accentColorKey = 'theme.accentColor';
  static const _backgroundColorKey = 'theme.backgroundColor';
  static const _layoutKey = 'settings.libraryLayout';
  static const _legacyDesktopLayoutKey = 'settings.legacyDesktopLayout';
  static const _tintLogoWithThemeKey = 'settings.tintLogoWithTheme';

  final bool isTurkish;
  final ThemeMode themeMode;
  final Color primaryColor;
  final Color accentColor;
  final Color backgroundColor;
  final AppLayout layout;
  final bool tintLogoWithTheme;

  bool get isDark => themeMode == ThemeMode.dark;

  static PlayerSettings defaults({
    required bool isTurkish,
    ThemeMode themeMode = ThemeMode.dark,
  }) {
    final isDark = themeMode == ThemeMode.dark;
    return PlayerSettings(
      isTurkish: isTurkish,
      themeMode: themeMode,
      primaryColor: const Color(0xFF1DB954),
      accentColor: const Color(0xFF1DB954),
      backgroundColor: isDark
          ? const Color(0xFF0F0F11)
          : const Color(0xFFF5F5F5),
    );
  }

  static Future<PlayerSettings> load() async {
    final preferences = await SharedPreferences.getInstance();
    final isTurkish =
        preferences.getBool(_languageKey) ??
        WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'tr';
    final themeMode = (preferences.getBool(_darkThemeKey) ?? true)
        ? ThemeMode.dark
        : ThemeMode.light;
    final defaults = PlayerSettings.defaults(
      isTurkish: isTurkish,
      themeMode: themeMode,
    );

    final layoutName = preferences.getString(_layoutKey);
    AppLayout? savedLayout;
    for (final item in AppLayout.values) {
      if (item.name == layoutName) {
        savedLayout = item;
        break;
      }
    }
    final previousDesktopLayout = preferences.getBool(_legacyDesktopLayoutKey);
    final layout = savedLayout ??
        (previousDesktopLayout == true
            ? AppLayout.classic
            : AppLayout.spoffline);

    return PlayerSettings(
      isTurkish: isTurkish,
      themeMode: themeMode,
      primaryColor: Color(
        preferences.getInt(_primaryColorKey) ??
            defaults.primaryColor.toARGB32(),
      ),
      accentColor: Color(
        preferences.getInt(_accentColorKey) ?? defaults.accentColor.toARGB32(),
      ),
      backgroundColor: Color(
        preferences.getInt(_backgroundColorKey) ??
            defaults.backgroundColor.toARGB32(),
      ),
      layout: layout,
      tintLogoWithTheme: preferences.getBool(_tintLogoWithThemeKey) ?? false,
    );
  }

  PlayerSettings copyWith({
    bool? isTurkish,
    ThemeMode? themeMode,
    Color? primaryColor,
    Color? accentColor,
    Color? backgroundColor,
    AppLayout? layout,
    bool? tintLogoWithTheme,
  }) {
    final updatedThemeMode = themeMode ?? this.themeMode;
    final useUpdatedDefaults =
        updatedThemeMode != this.themeMode &&
        primaryColor == null &&
        accentColor == null &&
        backgroundColor == null &&
        _matchesDefaults();
    final defaults = PlayerSettings.defaults(
      isTurkish: isTurkish ?? this.isTurkish,
      themeMode: updatedThemeMode,
    );

    return PlayerSettings(
      isTurkish: isTurkish ?? this.isTurkish,
      themeMode: updatedThemeMode,
      primaryColor:
          primaryColor ??
          (useUpdatedDefaults ? defaults.primaryColor : this.primaryColor),
      accentColor:
          accentColor ??
          (useUpdatedDefaults ? defaults.accentColor : this.accentColor),
      backgroundColor:
          backgroundColor ??
          (useUpdatedDefaults
              ? defaults.backgroundColor
              : this.backgroundColor),
      layout: layout ?? this.layout,
      tintLogoWithTheme: tintLogoWithTheme ?? this.tintLogoWithTheme,
    );
  }

  Future<void> save() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await Future.wait([
      preferences.setBool(_languageKey, isTurkish),
      preferences.setBool(_darkThemeKey, isDark),
      preferences.setInt(_primaryColorKey, primaryColor.toARGB32()),
      preferences.setInt(_accentColorKey, accentColor.toARGB32()),
      preferences.setInt(_backgroundColorKey, backgroundColor.toARGB32()),
      preferences.setString(_layoutKey, layout.name),
      preferences.setBool(_tintLogoWithThemeKey, tintLogoWithTheme),
    ]);
    if (saved.any((success) => !success)) {
      throw StateError('The player settings could not be saved.');
    }
  }

  bool _matchesDefaults() {
    final defaults = PlayerSettings.defaults(
      isTurkish: isTurkish,
      themeMode: themeMode,
    );
    return primaryColor == defaults.primaryColor &&
        accentColor == defaults.accentColor &&
        backgroundColor == defaults.backgroundColor;
  }
}
