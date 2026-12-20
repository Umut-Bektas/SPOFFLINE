import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spoffline/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spoffline/services/player_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('persists language, theme mode, and custom theme colors', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = PlayerSettings(
      isTurkish: true,
      themeMode: ThemeMode.light,
      primaryColor: const Color(0xFFCC3366),
      accentColor: const Color(0xFF3366CC),
      backgroundColor: const Color(0xFFFFF0E0),
      layout: AppLayout.classic,
      tintLogoWithTheme: true,
    );

    await settings.save();
    final loaded = await PlayerSettings.load();

    expect(loaded.isTurkish, isTrue);
    expect(loaded.themeMode, ThemeMode.light);
    expect(loaded.primaryColor, settings.primaryColor);
    expect(loaded.accentColor, settings.accentColor);
    expect(loaded.backgroundColor, settings.backgroundColor);
    expect(loaded.layout, AppLayout.classic);
    expect(loaded.tintLogoWithTheme, isTrue);
  });

  test('the new spoffline layout is the default and persists selection', () async {
    SharedPreferences.setMockInitialValues({});
    final defaults = PlayerSettings.defaults(isTurkish: false);
    expect(defaults.layout, AppLayout.spoffline);

    final selected = defaults.copyWith(layout: AppLayout.unified);
    await selected.save();
    expect((await PlayerSettings.load()).layout, AppLayout.unified);
  });

  test('migrates the previous classic layout preference', () async {
    SharedPreferences.setMockInitialValues({
      'settings.legacyDesktopLayout': true,
    });
    expect((await PlayerSettings.load()).layout, AppLayout.classic);

    SharedPreferences.setMockInitialValues({
      'settings.legacyDesktopLayout': false,
    });
    expect((await PlayerSettings.load()).layout, AppLayout.spoffline);
  });

  test(
    'switches default palette with theme mode but preserves custom colors',
    () {
      final defaults = PlayerSettings.defaults(isTurkish: false);
      final lightDefaults = defaults.copyWith(themeMode: ThemeMode.light);
      expect(lightDefaults.backgroundColor, const Color(0xFFF5F5F5));
      expect(lightDefaults.primaryColor, const Color(0xFF1DB954));

      final custom = defaults.copyWith(accentColor: const Color(0xFF11AA88));
      final customLight = custom.copyWith(themeMode: ThemeMode.light);
      expect(customLight.accentColor, const Color(0xFF11AA88));
      expect(customLight.backgroundColor, defaults.backgroundColor);
    },
  );

  test('light palette keeps text readable on custom surfaces', () {
    final settings = PlayerSettings.defaults(
      isTurkish: false,
      themeMode: ThemeMode.light,
    );
    final theme = app.buildPlayerTheme(Brightness.light, settings);

    expect(theme.colorScheme.onSurface, Colors.black);
    expect(theme.colorScheme.surfaceContainerHigh, theme.colorScheme.surface);
    expect(theme.textTheme.bodyMedium?.color, Colors.black);
  });

  test('light mode keeps contrast when a dark background is chosen', () {
    final settings = PlayerSettings.defaults(
      isTurkish: false,
      themeMode: ThemeMode.light,
    ).copyWith(backgroundColor: Colors.black);
    final theme = app.buildPlayerTheme(Brightness.light, settings);

    expect(theme.colorScheme.onSurface, Colors.white);
    expect(theme.colorScheme.surfaceContainerHigh, theme.colorScheme.surface);
    expect(theme.textTheme.bodyMedium?.color, Colors.white);
  });
}
