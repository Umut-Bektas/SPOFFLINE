import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spoffline/main.dart' as app;
import 'package:spoffline/services/player_settings.dart';
import 'package:spoffline/services/theme_presets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('persists language, theme mode, and custom theme colors', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = PlayerSettings.defaults(
      isTurkish: true,
      themeMode: ThemeMode.light,
    ).withCustomColors(
      primaryColor: const Color(0xFFCC3366),
      accentColor: const Color(0xFF3366CC),
      backgroundColor: const Color(0xFFFFF0E0),
    ).copyWith(layout: AppLayout.classic, tintLogoWithTheme: true);

    await settings.save();
    final loaded = await PlayerSettings.load();

    expect(loaded.isTurkish, isTrue);
    expect(loaded.themeMode, ThemeMode.light);
    expect(loaded.appearance, AppAppearance.custom);
    expect(loaded.primaryColor, settings.primaryColor);
    expect(loaded.accentColor, settings.accentColor);
    expect(loaded.backgroundColor, settings.backgroundColor);
    expect(loaded.layout, AppLayout.classic);
    expect(loaded.tintLogoWithTheme, isTrue);
  });

  test(
    'the new spoffline layout is the default and persists selection',
    () async {
      SharedPreferences.setMockInitialValues({});
      final defaults = PlayerSettings.defaults(isTurkish: false);
      expect(defaults.layout, AppLayout.spoffline);

      final selected = defaults.copyWith(layout: AppLayout.unified);
      await selected.save();
      expect((await PlayerSettings.load()).layout, AppLayout.unified);
    },
  );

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
    'appearance modes restore defaults and retain the custom palette',
    () {
      final dark = PlayerSettings.defaults(isTurkish: false);
      final light = dark.withAppearance(AppAppearance.light);
      expect(dark.backgroundColor, const Color(0xFF1D211E));
      expect(dark.accentColor, const Color(0xFF91AD94));
      expect(light.backgroundColor, Colors.white);
      expect(light.accentColor, const Color(0xFF708C74));

      final custom = dark.withCustomColors(
        primaryColor: const Color(0xFFCC3366),
        accentColor: const Color(0xFF3366CC),
        backgroundColor: const Color(0xFFFFF0E0),
      );
      expect(custom.appearance, AppAppearance.custom);
      expect(
        custom.withAppearance(AppAppearance.dark).backgroundColor,
        dark.backgroundColor,
      );
      expect(
        custom
            .withAppearance(AppAppearance.dark)
            .withAppearance(AppAppearance.custom)
            .accentColor,
        const Color(0xFF3366CC),
      );
      expect(
        dark.copyWith(accentColor: const Color(0xFF11AA88)).appearance,
        AppAppearance.custom,
      );
    },
  );

  test('saves, loads, and deletes named color presets', () async {
    SharedPreferences.setMockInitialValues({});
    const preset = ThemePreset(
      name: 'Forest',
      primaryColor: Color(0xFF526C57),
      accentColor: Color(0xFF91AD94),
      backgroundColor: Color(0xFF1D211E),
    );

    await ThemePresetStore.save(preset);
    final loaded = await ThemePresetStore.load();
    expect(loaded.single.name, preset.name);
    expect(loaded.single.accentColor, preset.accentColor);
    await expectLater(
      ThemePresetStore.save(preset),
      throwsA(isA<StateError>()),
    );
    await ThemePresetStore.delete(preset.name);
    expect(await ThemePresetStore.load(), isEmpty);
  });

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
