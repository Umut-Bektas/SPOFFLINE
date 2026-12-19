import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:spoffline/screens/library_screen.dart';
import 'package:spoffline/services/local_library.dart';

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
  late Future<LocalLibrary> _libraryFuture;
  ThemeMode _themeMode = ThemeMode.dark;

  @override
  void initState() {
    super.initState();
    _libraryFuture = LocalLibrary.create();
  }

  void _retry() {
    setState(() {
      _libraryFuture = LocalLibrary.create();
    });
  }

  void _toggleTheme() {
    setState(() {
      _themeMode = _themeMode == ThemeMode.dark
          ? ThemeMode.light
          : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'spoffline',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      themeMode: _themeMode,
      home: FutureBuilder<LocalLibrary>(
        future: _libraryFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _StartupError(onRetry: _retry);
          }
          if (!snapshot.hasData) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return LibraryScreen(
            library: snapshot.requireData,
            onToggleTheme: _toggleTheme,
            isDark: _themeMode == ThemeMode.dark,
          );
        },
      ),
    );
  }
}

ThemeData _buildTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final foreground = isDark ? Colors.white : Colors.black;
  final background = isDark
      ? const Color(0xFF090909)
      : const Color(0xFFF5F5F5);
  final scheme = ColorScheme.fromSeed(
    seedColor: foreground,
    brightness: brightness,
  ).copyWith(
    primary: foreground,
    onPrimary: background,
    secondary: foreground,
    onSecondary: background,
    surface: isDark ? const Color(0xFF111111) : Colors.white,
  );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: foreground,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    dividerColor: isDark ? const Color(0xFF303030) : const Color(0xFFE3E3E3),
    useMaterial3: true,
  );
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
                'Could not open the local library.',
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
