import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spoffline/models/media_track.dart';
import 'package:spoffline/services/local_library.dart';
import 'package:spoffline/services/player_settings.dart';
import 'package:spoffline/services/update_service.dart';
import 'package:url_launcher/url_launcher.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    required this.library,
    required this.settings,
    required this.onSettingsChanged,
    super.key,
  });

  final LocalLibrary library;
  final PlayerSettings settings;
  final Future<void> Function(PlayerSettings) onSettingsChanged;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with WidgetsBindingObserver {
  late final Player _player = Player();
  late final VideoController _videoController = VideoController(_player);
  late final StreamSubscription<bool> _completionSubscription;
  late final StreamSubscription<String> _errorSubscription;
  late final StreamSubscription<Duration> _positionSubscription;

  MediaTrack? _selectedTrack;
  bool _busy = false;
  bool _libraryBusy = false;
  bool _checkingForUpdates = false;
  Duration _lastQueuedPosition = Duration.zero;
  Future<void> _playbackSaveQueue = Future<void>.value();

  static const _skippedUpdateKey = 'updates.skippedVersion';

  String _text(String english, String turkish) =>
      widget.settings.isTurkish ? turkish : english;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _completionSubscription = _player.stream.completed.listen((completed) {
      if (completed && mounted) {
        _playNext();
      }
    });
    _errorSubscription = _player.stream.error.listen((error) {
      if (mounted) {
        _showMessage(_text('Playback error: $error', 'Oynatma hatası: $error'));
      }
    });
    _positionSubscription = _player.stream.position.listen((position) {
      if (_busy || _selectedTrack == null) return;
      final elapsed =
          (position.inMilliseconds - _lastQueuedPosition.inMilliseconds).abs();
      if (elapsed >= const Duration(seconds: 5).inMilliseconds) {
        unawaited(_savePlaybackPosition(position));
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_restoreLastPlayback());
        unawaited(_checkForUpdates());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_savePlaybackPosition(_player.state.position));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_savePlaybackPosition(_player.state.position));
    unawaited(_completionSubscription.cancel());
    unawaited(_errorSubscription.cancel());
    unawaited(_positionSubscription.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _addFiles() async {
    if (_libraryBusy) return;
    setState(() => _libraryBusy = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['mp3', 'mp4'],
      );
      if (files.isEmpty || !mounted) return;

      final paths = files.map((file) {
        final filePath = file.path;
        if (filePath == null) {
          throw const FileSystemException(
            'Could not access the selected file.',
          );
        }
        return filePath;
      });
      final existingPaths = widget.library.tracks
          .map((track) => track.path)
          .toSet();
      final importedTracks = await widget.library.importAndGetTracks(paths);
      final added = importedTracks
          .where((track) => !existingPaths.contains(track.path))
          .length;
      if (!mounted) return;
      setState(() {});
      _showMessage(
        added == 0
            ? _text(
                'Those files are already in your library.',
                'Bu dosyalar zaten kitaplığınızda.',
              )
            : _text('$added file(s) added.', '$added dosya eklendi.'),
      );
      if (importedTracks.isNotEmpty) {
        final trackToPlay = importedTracks.firstWhere(
          (track) => track.kind == MediaKind.audio,
          orElse: () => importedTracks.first,
        );
        await _playTrack(trackToPlay);
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text('Import failed: $error', 'İçe aktarma başarısız: $error'),
        );
      }
    } finally {
      if (mounted) setState(() => _libraryBusy = false);
    }
  }

  Future<void> _scanFolder() async {
    if (_libraryBusy) return;
    setState(() => _libraryBusy = true);
    try {
      final directory = await FilePicker.pickDirectory();
      if (directory == null || !mounted) return;

      final added = await widget.library.scanDirectory(directory.toFilePath());
      if (!mounted) return;
      setState(() {});
      _showMessage(
        added == 0
            ? _text(
                'No new MP3 or MP4 files found.',
                'Yeni MP3 veya MP4 dosyası bulunamadı.',
              )
            : _text('$added file(s) added.', '$added dosya eklendi.'),
      );
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Folder scan failed: $error',
            'Klasör taraması başarısız: $error',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _libraryBusy = false);
    }
  }

  Future<void> _playTrack(MediaTrack track) async {
    final available = await File(track.path).exists();
    if (!mounted) return;
    if (!available) {
      _showMessage(
        _text(
          'This file is no longer available.',
          'Bu dosyaya artık erişilemiyor.',
        ),
      );
      return;
    }

    final previousTrack = _selectedTrack;
    if (previousTrack != null) {
      await _savePlaybackPosition(_player.state.position, track: previousTrack);
    }
    setState(() {
      _selectedTrack = track;
      _busy = true;
    });
    _lastQueuedPosition = Duration.zero;
    try {
      await _queuePlaybackSave(track, Duration.zero);
      await _player.open(Media(track.path));
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text('Playback failed: $error', 'Oynatma başarısız: $error'),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _restoreLastPlayback() async {
    try {
      final checkpoint = widget.library.playbackCheckpoint;
      if (checkpoint == null) return;

      MediaTrack? track;
      for (final savedTrack in widget.library.tracks) {
        if (savedTrack.path == checkpoint.path) {
          track = savedTrack;
          break;
        }
      }
      if (track == null) return;

      final available = await File(track.path).exists();
      if (!mounted) return;
      setState(() {
        _selectedTrack = track;
        _busy = true;
      });
      if (!available) {
        setState(() => _busy = false);
        _showMessage(
          _text(
            'The last-played file is no longer available at its saved location.',
            'Son çalınan dosya kayıtlı konumunda artık bulunamıyor.',
          ),
        );
        return;
      }

      await _player.open(Media(track.path), play: false);
      final duration = _player.state.duration;
      final position =
          duration > Duration.zero && checkpoint.position > duration
          ? duration
          : checkpoint.position;
      if (position > Duration.zero) await _player.seek(position);
      _lastQueuedPosition = position;
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not restore the last-played file: $error',
            'Son çalınan dosya geri yüklenemedi: $error',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePlaybackPosition(
    Duration position, {
    MediaTrack? track,
  }) async {
    final activeTrack = track ?? _selectedTrack;
    if (activeTrack == null || (_busy && track == null)) return;
    await _queuePlaybackSave(activeTrack, position);
  }

  Future<void> _queuePlaybackSave(MediaTrack track, Duration position) async {
    if (_selectedTrack == track) _lastQueuedPosition = position;
    _playbackSaveQueue = _playbackSaveQueue
        .then((_) async {
          await widget.library.savePlaybackState(track, position);
        })
        .catchError((Object error) {
          if (mounted) {
            _showMessage(
              _text(
                'Could not save playback position: $error',
                'Oynatma konumu kaydedilemedi: $error',
              ),
            );
          }
        });
    await _playbackSaveQueue;
  }

  Future<void> _playNext() async {
    final tracks = widget.library.tracks;
    final selectedTrack = _selectedTrack;
    if (selectedTrack == null) return;
    final currentIndex = tracks.indexOf(selectedTrack);
    if (currentIndex >= 0 && currentIndex + 1 < tracks.length) {
      await _playTrack(tracks[currentIndex + 1]);
    }
  }

  Future<void> _playPrevious() async {
    final tracks = widget.library.tracks;
    final selectedTrack = _selectedTrack;
    if (selectedTrack == null) return;
    final currentIndex = tracks.indexOf(selectedTrack);
    if (currentIndex > 0) {
      await _playTrack(tracks[currentIndex - 1]);
    }
  }

  Future<void> _removeTrack(MediaTrack track) async {
    try {
      if (_selectedTrack == track) {
        await _player.stop();
        _selectedTrack = null;
        await _playbackSaveQueue;
        await widget.library.clearPlaybackState();
      }
      await widget.library.remove(track);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text('Could not remove file: $error', 'Dosya kaldırılamadı: $error'),
        );
        setState(() {});
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showOptions() async {
    var settings = widget.settings;
    final options = await showDialog<PlayerSettings>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(_text('Options', 'Ayarlar')),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _text('Language', 'Dil'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('English')),
                  ButtonSegment(value: true, label: Text('Türkçe')),
                ],
                selected: {settings.isTurkish},
                onSelectionChanged: (selection) {
                  setDialogState(
                    () => settings = settings.copyWith(
                      isTurkish: selection.first,
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),
              Text(
                _text('Theme', 'Tema'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(_text('Light', 'Açık')),
                    icon: const Icon(Icons.light_mode_outlined),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(_text('Dark', 'Koyu')),
                    icon: const Icon(Icons.dark_mode_outlined),
                  ),
                ],
                selected: {settings.isDark},
                onSelectionChanged: (selection) {
                  setDialogState(
                    () => settings = settings.copyWith(
                      themeMode: selection.first
                          ? ThemeMode.dark
                          : ThemeMode.light,
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),
              Text(
                _text('Three-color theme', 'Üç renkli tema'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                _text(
                  'Choose HEX colors or adjust RGB sliders.',
                  'HEX renkleri seçin veya RGB kaydırıcılarını ayarlayın.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              _buildColorOption(
                label: _text('Primary', 'Ana renk'),
                color: settings.primaryColor,
                onTap: () async {
                  final color = await _pickThemeColor(
                    settings.primaryColor,
                    _text('Primary color', 'Ana renk'),
                  );
                  if (color != null) {
                    setDialogState(
                      () => settings = settings.copyWith(primaryColor: color),
                    );
                  }
                },
              ),
              _buildColorOption(
                label: _text('Accent', 'Vurgu'),
                color: settings.accentColor,
                onTap: () async {
                  final color = await _pickThemeColor(
                    settings.accentColor,
                    _text('Accent color', 'Vurgu rengi'),
                  );
                  if (color != null) {
                    setDialogState(
                      () => settings = settings.copyWith(accentColor: color),
                    );
                  }
                },
              ),
              _buildColorOption(
                label: _text('Background', 'Arka plan'),
                color: settings.backgroundColor,
                onTap: () async {
                  final color = await _pickThemeColor(
                    settings.backgroundColor,
                    _text('Background color', 'Arka plan rengi'),
                  );
                  if (color != null) {
                    setDialogState(
                      () =>
                          settings = settings.copyWith(backgroundColor: color),
                    );
                  }
                },
              ),
              const SizedBox(height: 16),
              if (Platform.isWindows || Platform.isAndroid)
                OutlinedButton.icon(
                  onPressed: _checkingForUpdates
                      ? null
                      : () {
                          Navigator.pop(context);
                          unawaited(_checkForUpdates(manual: true));
                        },
                  icon: _checkingForUpdates
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.system_update_alt),
                  label: Text(
                    _checkingForUpdates
                        ? _text(
                            'Checking for updates',
                            'Güncellemeler denetleniyor',
                          )
                        : _text('Check for updates', 'Güncellemeleri denetle'),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_text('Cancel', 'İptal')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, settings),
              child: Text(_text('Apply', 'Uygula')),
            ),
          ],
        ),
      ),
    );
    if (options == null || !mounted) return;

    try {
      await widget.onSettingsChanged(options);
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not save settings: $error',
            'Ayarlar kaydedilemedi: $error',
          ),
        );
      }
    }
  }

  Widget _buildColorOption({
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(label),
      trailing: OutlinedButton(
        onPressed: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(backgroundColor: color, radius: 9),
            const SizedBox(width: 8),
            Text(_colorHex(color)),
          ],
        ),
      ),
    );
  }

  Future<Color?> _pickThemeColor(Color initialColor, String title) {
    return showDialog<Color>(
      context: context,
      builder: (context) => _ColorPickerDialog(
        initialColor: initialColor,
        title: title,
        isTurkish: widget.settings.isTurkish,
      ),
    );
  }

  Future<void> _checkForUpdates({bool manual = false}) async {
    if (!Platform.isWindows && !Platform.isAndroid) return;
    if (_checkingForUpdates) return;
    setState(() => _checkingForUpdates = true);

    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final assetName = Platform.isWindows
          ? 'spoffline-windows-setup.exe'
          : 'spoffline-android.apk';
      final update = await UpdateService().checkForUpdate(
        currentVersion: packageInfo.version,
        assetName: assetName,
      );
      if (update == null) {
        if (manual && mounted) {
          _showMessage(
            _text(
              'You are using the latest version.',
              'En güncel sürümü kullanıyorsunuz.',
            ),
          );
        }
        return;
      }
      if (!mounted) return;

      final preferences = await SharedPreferences.getInstance();
      if (!mounted) return;
      if (preferences.getString(_skippedUpdateKey) == update.version) {
        if (manual) {
          _showMessage(
            _text(
              'Version ${update.version} is currently skipped.',
              '${update.version} sürümü şu anda atlanıyor.',
            ),
          );
        }
        return;
      }

      final shouldInstall = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_text('Update available', 'Güncelleme mevcut')),
          content: Text(
            _text(
              'spoffline ${update.version} is available. You are using ${packageInfo.version}. Open the official download to install it? On Android, download the APK and approve the update when prompted.',
              'spoffline ${update.version} sürümü hazır. ${packageInfo.version} sürümünü kullanıyorsunuz. Resmi indirme açılsın mı? Android\'de APK dosyasını indirip istendiğinde güncellemeyi onaylayın.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(_text('Skip this version', 'Bu sürümü atla')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(_text('Install update', 'Güncellemeyi yükle')),
            ),
          ],
        ),
      );
      if (!mounted || shouldInstall == null) return;
      if (!shouldInstall) {
        final saved = await preferences.setString(
          _skippedUpdateKey,
          update.version,
        );
        if (!saved) {
          throw StateError('The skipped update preference could not be saved.');
        }
        return;
      }

      final launched = await launchUrl(
        update.downloadUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showMessage(
          _text(
            'Could not open the update download.',
            'Güncelleme indirme sayfası açılamadı.',
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Update check failed: $error',
            'Güncelleme denetlenemedi: $error',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingForUpdates = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compactHeader = screenWidth < 420;
    final wide = screenWidth >= 900;
    final playerCard = _buildPlayerCard();
    final libraryPanel = _buildLibraryPanel();

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 76,
        titleSpacing: 20,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                Icons.graphic_eq_rounded,
                size: 22,
                color: Theme.of(context).colorScheme.onPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'spoffline',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                if (!compactHeader)
                  Text(
                    _text('LOCAL MEDIA PLAYER', 'YEREL MEDYA OYNATICI'),
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(letterSpacing: 1.1),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: OutlinedButton.icon(
              onPressed: _showOptions,
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: Text(_text('Options', 'Ayarlar')),
            ),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: wide
                ? SingleChildScrollView(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: playerCard),
                        const SizedBox(width: 16),
                        Expanded(flex: 6, child: libraryPanel),
                      ],
                    ),
                  )
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        playerCard,
                        const SizedBox(height: 20),
                        libraryPanel,
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerCard() {
    final track = _selectedTrack;
    return Card(
      color: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.graphic_eq_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  _text('NOW PLAYING', 'ŞİMDİ ÇALIYOR'),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: track?.kind == MediaKind.video
                    ? Video(controller: _videoController)
                    : ColoredBox(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        child: Center(
                          child: Icon(
                            track == null
                                ? Icons.library_music_outlined
                                : Icons.graphic_eq,
                            size: 64,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              track?.title ??
                  _text(
                    'Choose a local file to begin',
                    'Başlamak için yerel bir dosya seçin',
                  ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            if (track != null) ...[
              const SizedBox(height: 4),
              Text(
                track.extension,
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 12),
            _buildSeekBar(),
            _buildVolumeControl(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: _text('Previous', 'Önceki'),
                  onPressed: _selectedTrack == null ? null : _playPrevious,
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                StreamBuilder<bool>(
                  stream: _player.stream.playing,
                  initialData: false,
                  builder: (context, snapshot) {
                    final playing = snapshot.data ?? false;
                    return FilledButton.tonal(
                      onPressed: track == null || _busy
                          ? null
                          : () => _player.playOrPause(),
                      child: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 28,
                            ),
                    );
                  },
                ),
                IconButton(
                  tooltip: _text('Next', 'Sonraki'),
                  onPressed: _selectedTrack == null ? null : _playNext,
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
            if (Platform.isAndroid) ...[
              const SizedBox(height: 8),
              Text(
                _text(
                  'Imported files are copied into app storage and remain available offline.',
                  'İçe aktarılan dosyalar uygulama alanına kopyalanır ve çevrimdışı kullanılabilir.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSeekBar() {
    return StreamBuilder<Duration>(
      stream: _player.stream.position,
      initialData: Duration.zero,
      builder: (context, positionSnapshot) {
        return StreamBuilder<Duration>(
          stream: _player.stream.duration,
          initialData: Duration.zero,
          builder: (context, durationSnapshot) {
            final position = positionSnapshot.data ?? Duration.zero;
            final duration = durationSnapshot.data ?? Duration.zero;
            final max = duration.inMilliseconds.toDouble();
            final value = position.inMilliseconds
                .toDouble()
                .clamp(0, max > 0 ? max : 1)
                .toDouble();

            return Column(
              children: [
                Slider(
                  value: value,
                  max: max > 0 ? max : 1,
                  onChanged: _selectedTrack == null || max == 0
                      ? null
                      : (value) =>
                            _player.seek(Duration(milliseconds: value.round())),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_formatDuration(position)),
                      Text(_formatDuration(duration)),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildVolumeControl() {
    return StreamBuilder<double>(
      stream: _player.stream.volume,
      initialData: 100,
      builder: (context, snapshot) {
        final volume = (snapshot.data ?? 100).clamp(0, 100).toDouble();
        return Row(
          children: [
            const Icon(Icons.volume_down_outlined, size: 20),
            Expanded(
              child: Slider(
                value: volume,
                max: 100,
                onChanged: (value) => _player.setVolume(value),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLibraryPanel() {
    final tracks = widget.library.tracks;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Card(
      color: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _text('Your library', 'Kitaplığınız'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: _text(
                    'Add MP3 or MP4 files',
                    'MP3 veya MP4 dosyaları ekle',
                  ),
                  onPressed: _libraryBusy ? null : _addFiles,
                  icon: _libraryBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add),
                ),
                if (Platform.isWindows) ...[
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: _text('Scan a folder', 'Klasör tara'),
                    onPressed: _libraryBusy ? null : _scanFolder,
                    icon: const Icon(Icons.folder_open),
                  ),
                ],
              ],
            ),
            if (tracks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 36,
                  horizontal: 12,
                ),
                child: Column(
                  children: [
                    const Icon(Icons.queue_music, size: 38),
                    const SizedBox(height: 8),
                    Text(
                      _text('Your library is empty.', 'Kitaplığınız boş.'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _text(
                        'Add local MP3 audio or MP4 video.',
                        'Yerel MP3 ses veya MP4 video ekleyin.',
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _libraryBusy ? null : _addFiles,
                      icon: const Icon(Icons.add),
                      label: Text(_text('Add media', 'Medya ekle')),
                    ),
                  ],
                ),
              )
            else if (wide)
              SizedBox(
                height: 460,
                child: ListView(children: tracks.map(_buildTrackTile).toList()),
              )
            else
              ...tracks.map(_buildTrackTile),
          ],
        ),
      ),
    );
  }

  Widget _buildTrackTile(MediaTrack track) {
    final available = File(track.path).existsSync();
    final selected = track == _selectedTrack;
    return ListTile(
      selected: selected,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(
        track.kind == MediaKind.audio ? Icons.music_note : Icons.movie_outlined,
      ),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        available
            ? track.extension
            : _text('File unavailable', 'Dosya kullanılamıyor'),
      ),
      onTap: () => _playTrack(track),
      trailing: IconButton(
        tooltip: _text('Remove from library', 'Kitaplıktan kaldır'),
        onPressed: () => _removeTrack(track),
        icon: const Icon(Icons.close),
      ),
    );
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = duration.inHours;
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }
}

String _colorHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({
    required this.initialColor,
    required this.title,
    required this.isTurkish,
  });

  final Color initialColor;
  final String title;
  final bool isTurkish;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late final TextEditingController _hexController;
  late Color _color;
  bool _isValidHex = true;

  int get _red => (_color.toARGB32() >> 16) & 0xFF;
  int get _green => (_color.toARGB32() >> 8) & 0xFF;
  int get _blue => _color.toARGB32() & 0xFF;

  @override
  void initState() {
    super.initState();
    _color = widget.initialColor;
    _hexController = TextEditingController(
      text: _colorHex(widget.initialColor).substring(1),
    );
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  void _updateColor(Color color) {
    setState(() {
      _color = color;
      _isValidHex = true;
      _hexController.value = TextEditingValue(
        text: _colorHex(color).substring(1),
        selection: TextSelection.collapsed(offset: _colorHex(color).length - 1),
      );
    });
  }

  void _updateFromHex(String value) {
    final hex = value.trim().replaceFirst('#', '');
    final parsed = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
    setState(() {
      _isValidHex = parsed != null;
      if (parsed != null) _color = Color(0xFF000000 | parsed);
    });
  }

  void _updateChannel(int channel, double value) {
    final components = [_red, _green, _blue];
    components[channel] = value.round();
    _updateColor(
      Color.fromARGB(255, components[0], components[1], components[2]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTurkish = widget.isTurkish;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _hexController,
              decoration: InputDecoration(
                labelText: 'HEX',
                prefixText: '#',
                errorText: _isValidHex
                    ? null
                    : isTurkish
                    ? '6 haneli HEX renk girin'
                    : 'Enter a 6-digit HEX color',
              ),
              maxLength: 6,
              onChanged: _updateFromHex,
            ),
            _buildChannelSlider(label: 'R', value: _red, channel: 0),
            _buildChannelSlider(label: 'G', value: _green, channel: 1),
            _buildChannelSlider(label: 'B', value: _blue, channel: 2),
            const SizedBox(height: 8),
            Container(
              height: 36,
              decoration: BoxDecoration(
                color: _color,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(isTurkish ? 'İptal' : 'Cancel'),
        ),
        FilledButton(
          onPressed: _isValidHex ? () => Navigator.pop(context, _color) : null,
          child: Text(isTurkish ? 'Uygula' : 'Apply'),
        ),
      ],
    );
  }

  Widget _buildChannelSlider({
    required String label,
    required int value,
    required int channel,
  }) {
    return Row(
      children: [
        SizedBox(width: 28, child: Text('$label $value')),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            max: 255,
            divisions: 255,
            onChanged: (value) => _updateChannel(channel, value),
          ),
        ),
      ],
    );
  }
}
