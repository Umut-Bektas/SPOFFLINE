import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppLayout { classic, unified, spoffline }

enum AppAppearance { dark, light, custom }

class PlayerSettings {
  const PlayerSettings({
    required this.isTurkish,
    required this.themeMode,
    required this.primaryColor,
    required this.accentColor,
    required this.backgroundColor,
    this.isCustomTheme = false,
    Color? customPrimaryColor,
    Color? customAccentColor,
    Color? customBackgroundColor,
    this.layout = AppLayout.spoffline,
    this.tintLogoWithTheme = false,
  }) : customPrimaryColor = customPrimaryColor ?? primaryColor,
       customAccentColor = customAccentColor ?? accentColor,
       customBackgroundColor = customBackgroundColor ?? backgroundColor;

  static const _languageKey = 'settings.isTurkish';
  static const _darkThemeKey = 'settings.isDarkTheme';
  static const _appearanceKey = 'settings.appearance';
  static const _primaryColorKey = 'theme.primaryColor';
  static const _accentColorKey = 'theme.accentColor';
  static const _backgroundColorKey = 'theme.backgroundColor';
  static const _customPrimaryColorKey = 'theme.custom.primaryColor';
  static const _customAccentColorKey = 'theme.custom.accentColor';
  static const _customBackgroundColorKey = 'theme.custom.backgroundColor';
  static const _layoutKey = 'settings.libraryLayout';
  static const _legacyDesktopLayoutKey = 'settings.legacyDesktopLayout';
  static const _tintLogoWithThemeKey = 'settings.tintLogoWithTheme';

  final bool isTurkish;
  final ThemeMode themeMode;
  final Color primaryColor;
  final Color accentColor;
  final Color backgroundColor;
  final bool isCustomTheme;
  final Color customPrimaryColor;
  final Color customAccentColor;
  final Color customBackgroundColor;
  final AppLayout layout;
  final bool tintLogoWithTheme;

  bool get isDark => themeMode == ThemeMode.dark;
  AppAppearance get appearance => isCustomTheme
      ? AppAppearance.custom
      : isDark
      ? AppAppearance.dark
      : AppAppearance.light;

  static PlayerSettings defaults({
    required bool isTurkish,
    ThemeMode themeMode = ThemeMode.dark,
  }) {
    final palette = _palette(themeMode);
    return PlayerSettings(
      isTurkish: isTurkish,
      themeMode: themeMode,
      primaryColor: palette.primary,
      accentColor: palette.accent,
      backgroundColor: palette.background,
    );
  }

  static _ThemePalette _palette(ThemeMode mode) => mode == ThemeMode.dark
      ? const _ThemePalette(
          primary: Color(0xFF526C57),
          accent: Color(0xFF91AD94),
          background: Color(0xFF1D211E),
        )
      : const _ThemePalette(
          primary: Color(0xFF526C57),
          accent: Color(0xFF708C74),
          background: Color(0xFFFFFFFF),
        );

  static Future<PlayerSettings> load() async {
    final preferences = await SharedPreferences.getInstance();
    final isTurkish =
        preferences.getBool(_languageKey) ??
        WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'tr';
    final legacyThemeMode = (preferences.getBool(_darkThemeKey) ?? true)
        ? ThemeMode.dark
        : ThemeMode.light;
    final oldPrimary = Color(
      preferences.getInt(_primaryColorKey) ??
          const Color(0xFF1DB954).toARGB32(),
    );
    final oldAccent = Color(
      preferences.getInt(_accentColorKey) ?? const Color(0xFF1DB954).toARGB32(),
    );
    final oldBackground = Color(
      preferences.getInt(_backgroundColorKey) ??
          (legacyThemeMode == ThemeMode.dark
              ? const Color(0xFF0F0F11).toARGB32()
              : const Color(0xFFF5F5F5).toARGB32()),
    );
    final appearanceName = preferences.getString(_appearanceKey);
    AppAppearance? savedAppearance;
    for (final item in AppAppearance.values) {
      if (item.name == appearanceName) {
        savedAppearance = item;
        break;
      }
    }
    final legacyColorsWereCustomized =
        oldPrimary != const Color(0xFF1DB954) ||
        oldAccent != const Color(0xFF1DB954) ||
        oldBackground !=
            (legacyThemeMode == ThemeMode.dark
                ? const Color(0xFF0F0F11)
                : const Color(0xFFF5F5F5));
    final appearance = savedAppearance ??
        (legacyColorsWereCustomized
            ? AppAppearance.custom
            : legacyThemeMode == ThemeMode.dark
            ? AppAppearance.dark
            : AppAppearance.light);
    final themeMode = appearance == AppAppearance.light
        ? ThemeMode.light
        : appearance == AppAppearance.dark
        ? ThemeMode.dark
        : legacyThemeMode;
    final defaults = PlayerSettings.defaults(
      isTurkish: isTurkish,
      themeMode: themeMode,
    );
    final customPrimary = Color(
      preferences.getInt(_customPrimaryColorKey) ?? oldPrimary.toARGB32(),
    );
    final customAccent = Color(
      preferences.getInt(_customAccentColorKey) ?? oldAccent.toARGB32(),
    );
    final customBackground = Color(
      preferences.getInt(_customBackgroundColorKey) ??
          oldBackground.toARGB32(),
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
      primaryColor: appearance == AppAppearance.custom
          ? customPrimary
          : defaults.primaryColor,
      accentColor: appearance == AppAppearance.custom
          ? customAccent
          : defaults.accentColor,
      backgroundColor: appearance == AppAppearance.custom
          ? customBackground
          : defaults.backgroundColor,
      isCustomTheme: appearance == AppAppearance.custom,
      customPrimaryColor: customPrimary,
      customAccentColor: customAccent,
      customBackgroundColor: customBackground,
      layout: layout,
      tintLogoWithTheme: preferences.getBool(_tintLogoWithThemeKey) ?? false,
    );
  }

  PlayerSettings withAppearance(AppAppearance appearance) {
    if (appearance == AppAppearance.custom) {
      return PlayerSettings(
        isTurkish: isTurkish,
        themeMode: themeMode,
        primaryColor: customPrimaryColor,
        accentColor: customAccentColor,
        backgroundColor: customBackgroundColor,
        isCustomTheme: true,
        customPrimaryColor: customPrimaryColor,
        customAccentColor: customAccentColor,
        customBackgroundColor: customBackgroundColor,
        layout: layout,
        tintLogoWithTheme: tintLogoWithTheme,
      );
    }

    final mode = appearance == AppAppearance.dark
        ? ThemeMode.dark
        : ThemeMode.light;
    final palette = _palette(mode);
    return PlayerSettings(
      isTurkish: isTurkish,
      themeMode: mode,
      primaryColor: palette.primary,
      accentColor: palette.accent,
      backgroundColor: palette.background,
      isCustomTheme: false,
      customPrimaryColor: customPrimaryColor,
      customAccentColor: customAccentColor,
      customBackgroundColor: customBackgroundColor,
      layout: layout,
      tintLogoWithTheme: tintLogoWithTheme,
    );
  }

  PlayerSettings withCustomColors({
    required Color primaryColor,
    required Color accentColor,
    required Color backgroundColor,
  }) => PlayerSettings(
    isTurkish: isTurkish,
    themeMode: themeMode,
    primaryColor: primaryColor,
    accentColor: accentColor,
    backgroundColor: backgroundColor,
    isCustomTheme: true,
    customPrimaryColor: primaryColor,
    customAccentColor: accentColor,
    customBackgroundColor: backgroundColor,
    layout: layout,
    tintLogoWithTheme: tintLogoWithTheme,
  );

  PlayerSettings copyWith({
    bool? isTurkish,
    ThemeMode? themeMode,
    Color? primaryColor,
    Color? accentColor,
    Color? backgroundColor,
    bool? isCustomTheme,
    Color? customPrimaryColor,
    Color? customAccentColor,
    Color? customBackgroundColor,
    AppLayout? layout,
    bool? tintLogoWithTheme,
  }) {
    final colorsChanged =
        primaryColor != null || accentColor != null || backgroundColor != null;
    final nextIsCustom =
        isCustomTheme ?? (colorsChanged || this.isCustomTheme);
    final baseCustomPrimary = this.isCustomTheme
        ? this.customPrimaryColor
        : this.primaryColor;
    final baseCustomAccent = this.isCustomTheme
        ? this.customAccentColor
        : this.accentColor;
    final baseCustomBackground = this.isCustomTheme
        ? this.customBackgroundColor
        : this.backgroundColor;

    return PlayerSettings(
      isTurkish: isTurkish ?? this.isTurkish,
      themeMode: themeMode ?? this.themeMode,
      primaryColor: primaryColor ?? this.primaryColor,
      accentColor: accentColor ?? this.accentColor,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      isCustomTheme: nextIsCustom,
      customPrimaryColor:
          customPrimaryColor ?? primaryColor ?? baseCustomPrimary,
      customAccentColor: customAccentColor ?? accentColor ?? baseCustomAccent,
      customBackgroundColor:
          customBackgroundColor ?? backgroundColor ?? baseCustomBackground,
      layout: layout ?? this.layout,
      tintLogoWithTheme: tintLogoWithTheme ?? this.tintLogoWithTheme,
    );
  }

  Future<void> save() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await Future.wait([
      preferences.setBool(_languageKey, isTurkish),
      preferences.setBool(_darkThemeKey, isDark),
      preferences.setString(_appearanceKey, appearance.name),
      preferences.setInt(_primaryColorKey, primaryColor.toARGB32()),
      preferences.setInt(_accentColorKey, accentColor.toARGB32()),
      preferences.setInt(_backgroundColorKey, backgroundColor.toARGB32()),
      preferences.setInt(
        _customPrimaryColorKey,
        customPrimaryColor.toARGB32(),
      ),
      preferences.setInt(
        _customAccentColorKey,
        customAccentColor.toARGB32(),
      ),
      preferences.setInt(
        _customBackgroundColorKey,
        customBackgroundColor.toARGB32(),
      ),
      preferences.setString(_layoutKey, layout.name),
      preferences.setBool(_tintLogoWithThemeKey, tintLogoWithTheme),
    ]);
    if (saved.any((success) => !success)) {
      throw StateError('The player settings could not be saved.');
    }
  }
}

class _ThemePalette {
  const _ThemePalette({
    required this.primary,
    required this.accent,
    required this.background,
  });

  final Color primary;
  final Color accent;
  final Color background;
}
