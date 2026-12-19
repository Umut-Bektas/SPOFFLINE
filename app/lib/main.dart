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

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'spoffline',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF67E8C1),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF101513),
        useMaterial3: true,
      ),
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
          return LibraryScreen(library: snapshot.requireData);
        },
      ),
    );
  }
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
