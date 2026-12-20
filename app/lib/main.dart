import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:spoffline/screens/library_screen.dart';
import 'package:spoffline/services/local_library.dart';
import 'package:spoffline/services/player_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const SpofflineApp());
}

class SpofflineApp extends StatefulWidget {
  const SpofflineApp({super.key});

  @override
  State<SpofflineApp> createState() => _SpofflineAppState();
}

class _SpofflineAppState extends State<SpofflineApp> {
  late Future<_StartupData> _startupFuture;
  PlayerSettings? _settings;
  final _defaultSettings = PlayerSettings.defaults(
    isTurkish:
        WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'tr',
  );

  @override
  void initState() {
    super.initState();
    _startupFuture = _loadStartup();
  }

  void _retry() {
    setState(() {
      _startupFuture = _loadStartup();
    });
  }

  Future<void> _saveSettings(PlayerSettings settings) async {
    await settings.save();
    if (mounted) {
      setState(() => _settings = settings);
    }
  }

  Future<_StartupData> _loadStartup() async {
    final settings = await PlayerSettings.load();
    _settings = settings;
    final library = await LocalLibrary.create();
    return _StartupData(library: library, settings: settings);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_StartupData>(
      future: _startupFuture,
      builder: (context, snapshot) {
        final settings =
            _settings ?? snapshot.data?.settings ?? _defaultSettings;
        return MaterialApp(
          title: 'spoffline',
          debugShowCheckedModeBanner: false,
          theme: buildPlayerTheme(Brightness.light, settings),
          darkTheme: buildPlayerTheme(Brightness.dark, settings),
          themeMode: settings.themeMode,
          home: Builder(
            builder: (context) {
              if (snapshot.hasError) {
                return _StartupError(onRetry: _retry);
              }
              if (!snapshot.hasData) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              return LibraryScreen(
                library: snapshot.requireData.library,
                settings: settings,
                onSettingsChanged: _saveSettings,
              );
            },
          ),
        );
      },
    );
  }
}

class _StartupData {
  const _StartupData({required this.library, required this.settings});

  final LocalLibrary library;
  final PlayerSettings settings;
}

ThemeData buildPlayerTheme(Brightness brightness, PlayerSettings settings) {
  final isDark = brightness == Brightness.dark;
  final background = settings.backgroundColor;
  final surfaceTint = isDark ? Colors.white : Colors.black;
  final surfaceTintValue = surfaceTint.toARGB32();
  final surface = Color.alphaBlend(
    Color.fromARGB(
      10,
      (surfaceTintValue >> 16) & 0xFF,
      (surfaceTintValue >> 8) & 0xFF,
      surfaceTintValue & 0xFF,
    ),
    background,
  );
  final surfaceForeground = _onColor(surface);
  final textTheme = ThemeData(
    brightness: brightness,
    useMaterial3: true,
  ).textTheme.apply(
    bodyColor: surfaceForeground,
    displayColor: surfaceForeground,
  );
  final scheme =
      ColorScheme.fromSeed(
        seedColor: settings.primaryColor,
        brightness: brightness,
      ).copyWith(
        primary: settings.primaryColor,
        onPrimary: _onColor(settings.primaryColor),
        secondary: settings.accentColor,
        onSecondary: _onColor(settings.accentColor),
        surface: surface,
        onSurface: surfaceForeground,
        onSurfaceVariant: surfaceForeground,
        surfaceContainerLowest: surface,
        surfaceContainerLow: surface,
        surfaceContainer: surface,
        surfaceContainerHigh: surface,
        surfaceContainerHighest: surface,
      );

  return ThemeData(
    colorScheme: scheme,
    textTheme: textTheme,
    scaffoldBackgroundColor: background,
    cardTheme: CardThemeData(
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    dialogTheme: DialogThemeData(
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: const OutlineInputBorder(borderRadius: BorderRadius.zero),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF465047) : const Color(0xFFCBD1CC),
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: surfaceForeground,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    dividerColor: isDark ? const Color(0xFF303030) : const Color(0xFFE3E3E3),
    useMaterial3: true,
  );
}

Color _onColor(Color color) {
  final luminance = color.computeLuminance();
  final blackContrast = (luminance + 0.05) / 0.05;
  final whiteContrast = 1.05 / (luminance + 0.05);
  return blackContrast >= whiteContrast ? Colors.black : Colors.white;
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 40),
              const SizedBox(height: 12),
              const Text(
                'Could not initialize spoffline.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ),
        ),
      ),
    );
  }
}
