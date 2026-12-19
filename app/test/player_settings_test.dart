import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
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
    );

    await settings.save();
    final loaded = await PlayerSettings.load();

    expect(loaded.isTurkish, isTrue);
    expect(loaded.themeMode, ThemeMode.light);
    expect(loaded.primaryColor, settings.primaryColor);
    expect(loaded.accentColor, settings.accentColor);
    expect(loaded.backgroundColor, settings.backgroundColor);
  });

  test(
    'switches default palette with theme mode but preserves custom colors',
    () {
      final defaults = PlayerSettings.defaults(isTurkish: false);
      final lightDefaults = defaults.copyWith(themeMode: ThemeMode.light);
      expect(lightDefaults.backgroundColor, const Color(0xFFF5F5F5));
      expect(lightDefaults.primaryColor, Colors.black);

      final custom = defaults.copyWith(accentColor: const Color(0xFF11AA88));
      final customLight = custom.copyWith(themeMode: ThemeMode.light);
      expect(customLight.accentColor, const Color(0xFF11AA88));
      expect(customLight.backgroundColor, defaults.backgroundColor);
    },
  );
}
