import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart'
    show
        FilteringTextInputFormatter,
        KeyDownEvent,
        KeyEventResult,
        LogicalKeyboardKey,
        MethodChannel,
        PlatformException,
        rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spoffline/models/media_playlist.dart';
import 'package:spoffline/models/media_track.dart';
import 'package:spoffline/services/local_library.dart';
import 'package:spoffline/services/player_settings.dart'
    show AppLayout, PlayerSettings;
import 'package:spoffline/services/update_service.dart';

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

class UpdateInstallException implements Exception {
  const UpdateInstallException(this.cause);

  final Object cause;
}

class _LibraryScreenState extends State<LibraryScreen>
    with WidgetsBindingObserver {
  static const _androidUpdateChannel = MethodChannel(
    'dev.spoffline/update',
  );

  late final Player _player = Player();
  late final VideoController _videoController = VideoController(_player);
  late final StreamSubscription<bool> _completionSubscription;
  late final StreamSubscription<String> _errorSubscription;
  late final StreamSubscription<Duration> _positionSubscription;

  MediaTrack? _selectedTrack;
  bool _busy = false;
  bool _libraryBusy = false;
  bool _checkingForUpdates = false;
  bool _downloadingUpdate = false;
  int _updateDownloadBytes = 0;
  int? _updateDownloadTotalBytes;
  UpdateDownloadCancellation? _updateDownloadCancellation;
  bool _desktopSidebarExpanded = true;
  MediaKind _desktopMediaKind = MediaKind.audio;
  String? _desktopPlaylistId;
  _SpofflinePage _spofflinePage = _SpofflinePage.home;
  final TextEditingController _spofflineSearchController =
      TextEditingController();
  String _spofflineSearch = '';
  bool _spofflinePlaylistFromManager = false;
  bool _spofflineSidebarExpanded = true;
  bool _spofflinePlayerPanelExpanded = true;
  bool _spofflineVideoFullscreen = false;
  bool _spofflineListView = false;
  Timer? _spofflineVolumeTimer;
  double _spofflineLastVolume = 80;
  Duration _lastQueuedPosition = Duration.zero;
  Future<void> _playbackSaveQueue = Future<void>.value();

  static const _skippedUpdateKey = 'updates.skippedVersion';

  String _text(String english, String turkish) =>
      widget.settings.isTurkish ? turkish : english;

  String _updateErrorDetails(Object error) {
    if (error is! PlatformException) return error.toString();
    return switch (error.code) {
      'INSTALL_PERMISSION_REQUIRED' => _text(
        'Allow installs from spoffline in Android settings, then try again.',
        'Android ayarlarında spoffline için uygulama yükleme iznini açıp tekrar deneyin.',
      ),
      'INSTALLER_UNAVAILABLE' => _text(
        'No Android package installer is available.',
        'Android paket yükleyicisi bulunamadı.',
      ),
      'INVALID_APK' => _text(
        'The downloaded APK could not be opened.',
        'İndirilen APK açılamadı.',
      ),
      _ => error.message ?? error.code,
    };
  }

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
    _spofflineSearchController.dispose();
    _spofflineVolumeTimer?.cancel();
    _updateDownloadCancellation?.cancel();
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
      _desktopMediaKind = track.kind;
      final selectedPlaylist = _desktopPlaylist(_desktopPlaylistId);
      if (selectedPlaylist != null &&
          (selectedPlaylist.kind != track.kind ||
              !selectedPlaylist.trackPaths.contains(track.path))) {
        _desktopPlaylistId = null;
      }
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
      final restoredTrack = track;
      if (restoredTrack == null) return;

      final available = await File(restoredTrack.path).exists();
      if (!mounted) return;
      setState(() {
        _selectedTrack = restoredTrack;
        _desktopMediaKind = restoredTrack.kind;
        _desktopPlaylistId = null;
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

      await _player.open(Media(restoredTrack.path), play: false);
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
    final tracks = _playbackQueue;
    final selectedTrack = _selectedTrack;
    if (selectedTrack == null) return;
    final currentIndex = tracks.indexOf(selectedTrack);
    if (currentIndex >= 0 && currentIndex + 1 < tracks.length) {
      await _playTrack(tracks[currentIndex + 1]);
    }
  }

  Future<void> _playPrevious() async {
    final tracks = _playbackQueue;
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
              if (Platform.isWindows || Platform.isAndroid) ...[
                Text(
                  _text('App layout', 'Uygulama düzeni'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                SegmentedButton<AppLayout>(
                  segments: [
                    ButtonSegment(
                      value: AppLayout.classic,
                      icon: const Icon(Icons.view_sidebar_outlined),
                      label: Text(_text('Classic', 'Klasik')),
                    ),
                    if (Platform.isWindows)
                      ButtonSegment(
                        value: AppLayout.unified,
                        icon: const Icon(Icons.dashboard_outlined),
                        label: Text(_text('Unified', 'Birleşik')),
                      ),
                    ButtonSegment(
                      value: AppLayout.spoffline,
                      icon: const Icon(Icons.graphic_eq_rounded),
                      label: Text('spoffline'),
                    ),
                  ],
                  selected: {settings.layout},
                  onSelectionChanged: (selection) {
                    setDialogState(
                      () => settings = settings.copyWith(layout: selection.first),
                    );
                  },
                ),
                if (Platform.isWindows) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _text('Tint app logo', 'Uygulama logosunu boya'),
                    ),
                    value: settings.tintLogoWithTheme,
                    onChanged: (value) {
                      setDialogState(
                        () => settings = settings.copyWith(
                          tintLogoWithTheme: value,
                        ),
                      );
                    },
                  ),
                  const Divider(),
                ],
              ],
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
                  'Choose HEX colors, use RGB sliders, or enter RGB values.',
                  'HEX renk seçin, RGB kaydırıcılarını kullanın veya RGB girin.',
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
                        ? _downloadingUpdate
                              ? _text(
                                  'Downloading update',
                                  'Güncelleme indiriliyor',
                                )
                              : _text(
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
        allowRgbEntry: Platform.isWindows || Platform.isAndroid,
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
              'spoffline ${update.version} is available. You are using ${packageInfo.version}. Download and install it now? Android will ask you to approve the installation; Windows will install it without opening the setup wizard.',
              'spoffline ${update.version} sürümü hazır. ${packageInfo.version} sürümünü kullanıyorsunuz. İndirip yüklemek istiyor musunuz? Android kurulum için onayınızı ister; Windows sihirbaz açmadan günceller.',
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

      await _downloadAndInstallUpdate(update);
    } on UpdateDownloadCancelledException {
      if (mounted) {
        _showMessage(
          _text(
            'Update download cancelled.',
            'Güncelleme indirme iptal edildi.',
          ),
        );
      }
    } on PlatformUpdateUnavailableException catch (error) {
      if (manual && mounted) {
        _showMessage(
          _text(
            'Version ${error.version} has no update for this device.',
            '${error.version} sürümünde bu cihaz için güncelleme yok.',
          ),
        );
      }
    } on UpdateInstallException catch (error) {
      if (mounted) {
        final details = _updateErrorDetails(error.cause);
        _showMessage(
          _text(
            'Update could not be downloaded or installed: $details',
            'Güncelleme indirilemedi veya yüklenemedi: $details',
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

  Future<void> _downloadAndInstallUpdate(UpdateInfo update) async {
    final cancellation = UpdateDownloadCancellation();
    _updateDownloadCancellation = cancellation;
    setState(() {
      _downloadingUpdate = true;
      _updateDownloadBytes = 0;
      _updateDownloadTotalBytes = null;
    });

    StateSetter? updateProgressDialog;
    var progressDialogOpen = true;
    final progressDialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          updateProgressDialog = setDialogState;
          final totalBytes = _updateDownloadTotalBytes;
          final progress = totalBytes == null || totalBytes <= 0
              ? null
              : _updateDownloadBytes / totalBytes;
          final byteUnit = _text('bytes', 'bayt');
          return AlertDialog(
            title: Text(_text('Downloading update', 'Güncelleme indiriliyor')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: progress),
                const SizedBox(height: 12),
                Text(
                  totalBytes == null
                      ? '$_updateDownloadBytes $byteUnit'
                      : '$_updateDownloadBytes / $totalBytes $byteUnit',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  cancellation.cancel();
                  progressDialogOpen = false;
                  Navigator.pop(dialogContext);
                },
                child: Text(_text('Cancel download', 'İndirmeyi iptal et')),
              ),
            ],
          );
        },
      ),
    );

    try {
      final temporaryDirectory = await getTemporaryDirectory();
      final downloadedFile = await UpdateService().downloadUpdate(
        update: update,
        destinationDirectory: temporaryDirectory,
        cancellation: cancellation,
        onProgress: (downloadedBytes, totalBytes) {
          _updateDownloadBytes = downloadedBytes;
          _updateDownloadTotalBytes = totalBytes;
          updateProgressDialog?.call(() {});
        },
      );
      if (!mounted) return;

      if (progressDialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
        progressDialogOpen = false;
      }
      await progressDialog;

      if (Platform.isWindows) {
        final helperScript = await rootBundle.loadString(
          'assets/windows/apply_update.ps1',
        );
        final helperFile = File(
          '${temporaryDirectory.path}${Platform.pathSeparator}spoffline-apply-update.ps1',
        );
        await helperFile.writeAsString(helperScript, flush: true);
        await Process.start(
          'powershell.exe',
          [
            '-NoProfile',
            '-NonInteractive',
            '-ExecutionPolicy',
            'Bypass',
            '-WindowStyle',
            'Hidden',
            '-File',
            helperFile.path,
            '-InstallerPath',
            downloadedFile.path,
            '-ApplicationPath',
            Platform.resolvedExecutable,
            '-IsTurkish',
            widget.settings.isTurkish.toString(),
          ],
          mode: ProcessStartMode.detached,
          workingDirectory: downloadedFile.parent.path,
        );
        exit(0);
      }

      await _androidUpdateChannel.invokeMethod<void>(
        'installApk',
        {'path': downloadedFile.path},
      );
    } on UpdateDownloadCancelledException {
      if (progressDialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        progressDialogOpen = false;
      }
      await progressDialog;
      rethrow;
    } catch (error) {
      if (progressDialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        progressDialogOpen = false;
      }
      await progressDialog;
      throw UpdateInstallException(error);
    } finally {
      _updateDownloadCancellation = null;
      if (mounted) {
        setState(() {
          _downloadingUpdate = false;
          _updateDownloadBytes = 0;
          _updateDownloadTotalBytes = null;
        });
      }
    }
  }

  Future<String?> _promptForName({
    required String title,
    required String label,
    String initialValue = '',
  }) => showDialog<String>(
    context: context,
    builder: (context) => _TextInputDialog(
      title: title,
      label: label,
      initialValue: initialValue,
      isTurkish: widget.settings.isTurkish,
    ),
  );

  Future<void> _createPlaylist({
    bool openInEditor = false,
    bool fromPlaylistManager = false,
  }) async {
    final name = await _promptForName(
      title: _text('New playlist', 'Yeni çalma listesi'),
      label: _text('Playlist name', 'Çalma listesi adı'),
    );
    if (name == null || !mounted) return;
    try {
      final playlist = await widget.library.createPlaylist(
        name: name,
        kind: _desktopMediaKind,
      );
      setState(() {
        _desktopPlaylistId = playlist.id;
        if (openInEditor) {
          _spofflinePlaylistFromManager = fromPlaylistManager;
          _spofflinePage = _SpofflinePage.playlist;
        }
      });
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not create playlist: $error',
            'Çalma listesi oluşturulamadı: $error',
          ),
        );
      }
    }
  }

  Future<void> _renamePlaylist(MediaPlaylist playlist) async {
    final name = await _promptForName(
      title: _text('Rename playlist', 'Çalma listesini yeniden adlandır'),
      label: _text('Playlist name', 'Çalma listesi adı'),
      initialValue: playlist.name,
    );
    if (name == null || !mounted) return;
    try {
      await widget.library.renamePlaylist(playlist.id, name);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not rename playlist: $error',
            'Çalma listesi yeniden adlandırılamadı: $error',
          ),
        );
      }
    }
  }

  Future<void> _choosePlaylistIcon(MediaPlaylist playlist) async {
    try {
      final selection = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'gif', 'webp'],
      );
      if (selection.isEmpty) return;
      final imagePath = selection.single.path;
      if (imagePath == null) {
        throw const FileSystemException(
          'Could not access the selected image.',
        );
      }
      await widget.library.setPlaylistIconFromPath(playlist.id, imagePath);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not update playlist image: $error',
            'Çalma listesi görseli güncellenemedi: $error',
          ),
        );
      }
    }
  }

  Future<void> _deletePlaylist(MediaPlaylist playlist) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_text('Delete playlist?', 'Çalma listesi silinsin mi?')),
        content: Text(
          _text(
            'This removes "${playlist.name}" but keeps its media files.',
            '"${playlist.name}" silinir ancak medya dosyaları korunur.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_text('Cancel', 'İptal')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_text('Delete', 'Sil')),
          ),
        ],
      ),
    );
    if (shouldDelete != true || !mounted) return;
    try {
      await widget.library.deletePlaylist(playlist.id);
      if (mounted) {
        setState(() {
          if (_desktopPlaylistId == playlist.id) _desktopPlaylistId = null;
        });
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not delete playlist: $error',
            'Çalma listesi silinemedi: $error',
          ),
        );
      }
    }
  }

  Future<void> _renameTrack(MediaTrack track) async {
    final title = await _promptForName(
      title: _text('Rename item', 'Öğeyi yeniden adlandır'),
      label: _text('Item name', 'Öğe adı'),
      initialValue: track.title,
    );
    if (title == null || !mounted) return;
    try {
      final renamed = await widget.library.renameTrack(track, title);
      if (!mounted) return;
      setState(() {
        if (_selectedTrack?.path == renamed.path) _selectedTrack = renamed;
      });
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not rename item: $error',
            'Öğe yeniden adlandırılamadı: $error',
          ),
        );
      }
    }
  }

  Future<void> _addTrackToPlaylist(MediaTrack track) async {
    final matchingPlaylists = widget.library.playlists
        .where((playlist) => playlist.kind == track.kind)
        .toList();
    if (matchingPlaylists.isEmpty) {
      _showMessage(
        _text(
          'Create a ${track.kind == MediaKind.audio ? 'music' : 'video'} playlist first.',
          'Önce bir ${track.kind == MediaKind.audio ? 'müzik' : 'video'} çalma listesi oluşturun.',
        ),
      );
      return;
    }
    final playlistId = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(_text('Add to playlist', 'Çalma listesine ekle')),
        children: matchingPlaylists
            .map(
              (playlist) => SimpleDialogOption(
                onPressed: () => Navigator.pop(context, playlist.id),
                child: Text(playlist.name),
              ),
            )
            .toList(),
      ),
    );
    if (playlistId == null || !mounted) return;
    try {
      await widget.library.addTrackToPlaylist(playlistId, track);
      if (mounted) {
        _showMessage(
          _text('Added to playlist.', 'Çalma listesine eklendi.'),
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not add item to playlist: $error',
            'Öğe çalma listesine eklenemedi: $error',
          ),
        );
      }
    }
  }

  Future<void> _removeTrackFromSelectedPlaylist(MediaTrack track) async {
    final playlistId = _desktopPlaylistId;
    if (playlistId == null) return;
    try {
      await widget.library.removeTrackFromPlaylist(playlistId, track.path);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not remove item from playlist: $error',
            'Öğe çalma listesinden kaldırılamadı: $error',
          ),
        );
      }
    }
  }

  MediaPlaylist? _desktopPlaylist(String? playlistId) {
    if (playlistId == null) return null;
    for (final playlist in widget.library.playlists) {
      if (playlist.id == playlistId) return playlist;
    }
    return null;
  }

  List<MediaTrack> get _playbackQueue {
    if (!Platform.isWindows && !Platform.isAndroid) {
      return widget.library.tracks;
    }
    final playlist = _desktopPlaylist(_desktopPlaylistId);
    return widget.library.tracks.where((track) {
      if (track.kind != _desktopMediaKind) return false;
      return playlist == null || playlist.trackPaths.contains(track.path);
    }).toList();
  }

  Widget _buildSpofflineWorkspace() {
    final compact = MediaQuery.sizeOf(context).width <= 768;
    final footerHeight = compact ? 62.0 : 68.0;
    final bottomNavHeight = compact ? 58.0 : 0.0;
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape &&
            _spofflineVideoFullscreen) {
          setState(() => _spofflineVideoFullscreen = false);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              if (compact)
                Column(
                  children: [
                    Expanded(child: _buildSpofflineMain(compact: true)),
                    _buildSpofflinePlayerBar(compact: true),
                    _buildSpofflineBottomNavigation(),
                  ],
                )
              else
                Column(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          _buildSpofflineSidebar(),
                          Expanded(
                            child: _buildSpofflineMain(compact: false),
                          ),
                          _buildSpofflinePlayerPanel(),
                        ],
                      ),
                    ),
                    _buildSpofflinePlayerBar(compact: false),
                  ],
                ),
              if (_spofflineVideoFullscreen)
                Positioned.fill(
                  bottom: footerHeight + bottomNavHeight,
                  child: _buildSpofflineFullscreenStage(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpofflineSidebar() {
    final colors = Theme.of(context).colorScheme;
    final expanded = _spofflineSidebarExpanded;
    final width = expanded ? 240.0 : 64.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      width: width,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(right: BorderSide(color: colors.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(expanded ? 20 : 8, 16, 8, 18),
            child: Row(
              children: [
                if (expanded) ...[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: colors.primary.withValues(alpha: 0.45),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'spoffline',
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                IconButton(
                  tooltip: expanded
                      ? _text('Collapse sidebar', 'Kenar çubuğunu daralt')
                      : _text('Expand sidebar', 'Kenar çubuğunu genişlet'),
                  onPressed: () => setState(
                    () => _spofflineSidebarExpanded = !expanded,
                  ),
                  icon: Icon(
                    expanded
                        ? Icons.keyboard_double_arrow_left
                        : Icons.keyboard_double_arrow_right,
                  ),
                ),
              ],
            ),
          ),
          _buildSpofflineNavItem(
            page: _SpofflinePage.home,
            icon: Icons.home_outlined,
            label: _text('Home', 'Ana sayfa'),
            expanded: expanded,
          ),
          _buildSpofflineNavItem(
            page: _SpofflinePage.playlists,
            icon: Icons.queue_music_outlined,
            label: _text('Playlists', 'Çalma listeleri'),
            expanded: expanded,
          ),
          _buildSpofflineNavItem(
            page: _SpofflinePage.settings,
            icon: Icons.settings_outlined,
            label: _text('Settings', 'Ayarlar'),
            expanded: expanded,
          ),
          if (expanded) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _text('PLAYLISTS', 'ÇALMA LİSTELERİ'),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: _text('New playlist', 'Yeni çalma listesi'),
                    onPressed: () => unawaited(
                      _createPlaylist(
                        openInEditor: true,
                        fromPlaylistManager: false,
                      ),
                    ),
                    icon: const Icon(Icons.add, size: 20),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                children: widget.library.playlists
                    .map(_buildSpofflineSidebarPlaylist)
                    .toList(),
              ),
            ),
          ] else
            const Spacer(),
        ],
      ),
    );
  }

  Widget _buildSpofflineNavItem({
    required _SpofflinePage page,
    required IconData icon,
    required String label,
    required bool expanded,
  }) {
    final colors = Theme.of(context).colorScheme;
    final selected = _spofflinePage == page ||
        (page == _SpofflinePage.home &&
            _spofflinePage == _SpofflinePage.playlist);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 8, vertical: 2),
      child: Tooltip(
        message: label,
        child: Material(
          color: selected ? colors.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => _showSpofflinePage(page),
            child: SizedBox(
              height: 44,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 0),
                child: Row(
                  mainAxisAlignment: expanded
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.center,
                  children: [
                    Icon(
                      icon,
                      size: 20,
                      color: selected
                          ? colors.onPrimaryContainer
                          : colors.onSurfaceVariant,
                    ),
                    if (expanded) ...[
                      const SizedBox(width: 12),
                      Text(
                        label,
                        style: TextStyle(
                          color: selected
                              ? colors.onPrimaryContainer
                              : colors.onSurfaceVariant,
                          fontWeight: selected ? FontWeight.w600 : null,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpofflineSidebarPlaylist(MediaPlaylist playlist) {
    final colors = Theme.of(context).colorScheme;
    final selected = _spofflinePage == _SpofflinePage.playlist &&
        playlist.id == _desktopPlaylistId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _openSpofflinePlaylist(playlist),
          child: SizedBox(
            height: 42,
            child: Row(
              children: [
                SizedBox(
                  width: 38,
                  child: Center(child: _buildPlaylistArtwork(playlist, 25)),
                ),
                Expanded(
                  child: Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: selected
                          ? colors.onPrimaryContainer
                          : colors.onSurfaceVariant,
                    ),
                  ),
                ),
                PopupMenuButton<_PlaylistMenuAction>(
                  tooltip: _text('Playlist options', 'Çalma listesi ayarları'),
                  onSelected: (action) =>
                      _handleSpofflinePlaylistAction(action, playlist),
                  itemBuilder: _buildPlaylistMenuItems,
                  iconSize: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlaylistArtwork(MediaPlaylist playlist, double size) {
    final iconPath = playlist.iconPath;
    final customIcon = iconPath != null && File(iconPath).existsSync();
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: SizedBox(
        width: size,
        height: size,
        child: customIcon
            ? Image.file(
                File(iconPath),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Icon(
                  playlist.kind == MediaKind.audio
                      ? Icons.queue_music
                      : Icons.video_library_outlined,
                ),
              )
            : ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Icon(
                  playlist.kind == MediaKind.audio
                      ? Icons.queue_music
                      : Icons.video_library_outlined,
                ),
              ),
      ),
    );
  }

  List<PopupMenuEntry<_PlaylistMenuAction>> _buildPlaylistMenuItems(
    BuildContext context,
  ) => [
    PopupMenuItem(
      value: _PlaylistMenuAction.rename,
      child: Text(_text('Rename', 'Yeniden adlandır')),
    ),
    PopupMenuItem(
      value: _PlaylistMenuAction.changeIcon,
      child: Text(_text('Change image', 'Görseli değiştir')),
    ),
    PopupMenuItem(
      value: _PlaylistMenuAction.delete,
      child: Text(_text('Delete', 'Sil')),
    ),
  ];

  void _handleSpofflinePlaylistAction(
    _PlaylistMenuAction action,
    MediaPlaylist playlist,
  ) {
    switch (action) {
      case _PlaylistMenuAction.rename:
        unawaited(_renamePlaylist(playlist));
        break;
      case _PlaylistMenuAction.changeIcon:
        unawaited(_choosePlaylistIcon(playlist));
        break;
      case _PlaylistMenuAction.delete:
        unawaited(_deletePlaylist(playlist));
        break;
    }
  }

  void _showSpofflinePage(_SpofflinePage page) {
    setState(() {
      _spofflinePage = page;
      _spofflineVideoFullscreen = false;
      if (page == _SpofflinePage.home) {
        _spofflineSearchController.clear();
        _spofflineSearch = '';
      }
    });
  }

  void _openSpofflinePlaylist(
    MediaPlaylist playlist, {
    bool fromPlaylistManager = false,
  }) {
    setState(() {
      _desktopMediaKind = playlist.kind;
      _desktopPlaylistId = playlist.id;
      _spofflinePlaylistFromManager = fromPlaylistManager;
      _spofflinePage = _SpofflinePage.playlist;
      _spofflineSearch = '';
      _spofflineSearchController.clear();
    });
  }

  Widget _buildSpofflineMain({required bool compact}) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        _buildSpofflineTopBar(compact: compact),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: switch (_spofflinePage) {
              _SpofflinePage.home => _buildSpofflineHome(
                key: const ValueKey('home'),
                compact: compact,
              ),
              _SpofflinePage.playlists => _buildSpofflinePlaylistsPage(
                key: const ValueKey('playlists'),
                compact: compact,
              ),
              _SpofflinePage.playlist => _buildSpofflinePlaylistPage(
                key: ValueKey('playlist:$_desktopPlaylistId'),
                compact: compact,
              ),
              _SpofflinePage.settings => _buildSpofflineSettingsPage(
                key: const ValueKey('settings'),
                compact: compact,
              ),
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSpofflineTopBar({required bool compact}) {
    final colors = Theme.of(context).colorScheme;
    final searchField = TextField(
      controller: _spofflineSearchController,
      onChanged: (value) => setState(() => _spofflineSearch = value.trim()),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: _text(
          _spofflinePage == _SpofflinePage.playlists
              ? 'Search playlists...'
              : 'Search tracks, videos, playlists...',
          _spofflinePage == _SpofflinePage.playlists
              ? 'Çalma listelerinde ara...'
              : 'Parça, video ve çalma listelerinde ara...',
        ),
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: colors.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
      ),
    );
    final modeSwitch = SegmentedButton<MediaKind>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: MediaKind.audio,
          icon: const Icon(Icons.music_note_rounded, size: 18),
          label: Text(_text('Audio', 'Ses')),
        ),
        ButtonSegment(
          value: MediaKind.video,
          icon: const Icon(Icons.movie_outlined, size: 18),
          label: Text(_text('Video', 'Video')),
        ),
      ],
      selected: {_desktopMediaKind},
      onSelectionChanged: (selection) {
        setState(() {
          _desktopMediaKind = selection.first;
          if (_desktopPlaylist(_desktopPlaylistId)?.kind !=
              _desktopMediaKind) {
            _desktopPlaylistId = null;
          }
          _spofflineVideoFullscreen = false;
        });
      },
    );
    final viewSwitch = IconButton(
      tooltip: _spofflineListView
          ? _text('Grid view', 'Izgara görünümü')
          : _text('List view', 'Liste görünümü'),
      onPressed: () => setState(() => _spofflineListView = !_spofflineListView),
      icon: Icon(_spofflineListView ? Icons.grid_view : Icons.view_list),
    );
    final addButton = IconButton.filledTonal(
      tooltip: _text('Add media', 'Medya ekle'),
      onPressed: _libraryBusy ? null : _addFiles,
      icon: _libraryBusy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.add),
    );

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      padding: EdgeInsets.fromLTRB(compact ? 14 : 22, 12, compact ? 14 : 22, 12),
      child: compact
          ? Column(
              children: [
                Row(
                  children: [
                    addButton,
                    const SizedBox(width: 8),
                    Expanded(child: searchField),
                    viewSwitch,
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(width: double.infinity, child: modeSwitch),
              ],
            )
          : Row(
              children: [
                addButton,
                if (Platform.isWindows) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: _text('Scan a folder', 'Klasör tara'),
                    onPressed: _libraryBusy ? null : _scanFolder,
                    icon: const Icon(Icons.folder_open_outlined),
                  ),
                ],
                const SizedBox(width: 12),
                Expanded(child: searchField),
                const SizedBox(width: 12),
                viewSwitch,
                const SizedBox(width: 6),
                modeSwitch,
              ],
            ),
    );
  }

  Widget _buildSpofflineHome({
    required Key key,
    required bool compact,
  }) {
    final query = _spofflineSearch.toLowerCase();
    final playlists = widget.library.playlists.where((playlist) {
      return playlist.kind == _desktopMediaKind &&
          (query.isEmpty || playlist.name.toLowerCase().contains(query));
    }).toList();
    final tracks = widget.library.tracks.where((track) {
      return track.kind == _desktopMediaKind &&
          (query.isEmpty || track.title.toLowerCase().contains(query));
    }).toList();
    final noResults =
        _spofflineSearch.isNotEmpty && playlists.isEmpty && tracks.isEmpty;
    return Column(
      key: key,
      children: [
        Expanded(
          child: noResults
              ? _buildSpofflineEmptyState(
                  icon: _spofflineSearch.isNotEmpty
                      ? Icons.search_off
                      : _desktopMediaKind == MediaKind.audio
                      ? Icons.library_music_outlined
                      : Icons.video_library_outlined,
                  title: _spofflineSearch.isNotEmpty
                      ? _text('No matching items', 'Eşleşen öğe yok')
                      : _text(
                          'Your library is empty',
                          'Kitaplığınız boş',
                        ),
                  message: _spofflineSearch.isNotEmpty
                      ? _text(
                          'Try another search or add local media.',
                          'Başka bir arama deneyin veya yerel medya ekleyin.',
                        )
                      : _text(
                          'Add local MP3 audio or MP4 video to get started.',
                          'Başlamak için yerel MP3 ses veya MP4 video ekleyin.',
                        ),
                  action: _spofflineSearch.isEmpty
                      ? FilledButton.icon(
                          onPressed: _libraryBusy ? null : _addFiles,
                          icon: const Icon(Icons.add),
                          label: Text(_text('Add media', 'Medya ekle')),
                        )
                      : null,
                )
              : SingleChildScrollView(
                  padding: EdgeInsets.all(compact ? 16 : 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_desktopMediaKind == MediaKind.video &&
                          !_spofflineVideoFullscreen) ...[
                        _buildSpofflineVideoStage(compact: compact),
                        const SizedBox(height: 24),
                      ],
                      _buildSpofflineSectionHeading(
                        _text('Playlists', 'Çalma listeleri'),
                        trailing: TextButton.icon(
                          onPressed: () =>
                              _showSpofflinePage(_SpofflinePage.playlists),
                          icon: const Icon(Icons.arrow_forward, size: 17),
                          label: Text(_text('See all', 'Tümünü gör')),
                        ),
                      ),
                      if (playlists.isEmpty)
                        _buildSpofflineInlineEmpty(
                          _text(
                            'No playlists yet. Create one to organize your media.',
                            'Henüz çalma listesi yok. Medyalarınızı düzenlemek için oluşturun.',
                          ),
                        )
                      else if (_spofflineListView)
                        ...playlists.map(
                          (playlist) =>
                              _buildSpofflinePlaylistListItem(playlist),
                        )
                      else
                        _buildSpofflineCardGrid(
                          children: playlists
                              .map(_buildSpofflinePlaylistCard)
                              .toList(),
                          compact: compact,
                        ),
                      const SizedBox(height: 24),
                      _buildSpofflineSectionHeading(
                        _desktopMediaKind == MediaKind.audio
                            ? _text('Your music', 'Müziğiniz')
                            : _text('Your videos', 'Videolarınız'),
                        trailing: Text(
                          '${tracks.length} ${_text('items', 'öğe')}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (tracks.isEmpty)
                        _buildSpofflineEmptyState(
                          icon: _desktopMediaKind == MediaKind.audio
                              ? Icons.library_music_outlined
                              : Icons.video_library_outlined,
                          title: _desktopMediaKind == MediaKind.audio
                              ? _text('Your library is empty', 'Kitaplığınız boş')
                              : _text('No videos yet', 'Henüz video yok'),
                          message: _text(
                            'Add local MP3 audio or MP4 video to get started.',
                            'Başlamak için yerel MP3 ses veya MP4 video ekleyin.',
                          ),
                          action: FilledButton.icon(
                            onPressed: _libraryBusy ? null : _addFiles,
                            icon: const Icon(Icons.add),
                            label: Text(_text('Add media', 'Medya ekle')),
                          ),
                        )
                      else if (_spofflineListView)
                        ...tracks.map(_buildTrackTile)
                      else
                        _buildSpofflineCardGrid(
                          children: tracks
                              .map(
                                (track) => _buildSpofflineMediaCard(
                                  track,
                                  compact: compact,
                                ),
                              )
                              .toList(),
                          compact: compact,
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildSpofflineSectionHeading(
    String title, {
    Widget? trailing,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (trailing != null) trailing,
      ],
    ),
  );

  Widget _buildSpofflineCardGrid({
    required List<Widget> children,
    required bool compact,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final preferredWidth = compact ? 164.0 : 210.0;
      final columns = math.max(
        1,
        ((constraints.maxWidth + 12) / (preferredWidth + 12)).floor(),
      );
      final cardWidth =
          (constraints.maxWidth - 12 * (columns - 1)) / columns;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: children
            .map((child) => SizedBox(width: cardWidth, child: child))
            .toList(),
      );
    },
  );

  Widget _buildSpofflinePlaylistListItem(MediaPlaylist playlist) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: _buildPlaylistArtwork(playlist, 42),
        title: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${playlist.trackPaths.length} ${_text('items', 'öğe')}',
        ),
        onTap: () => _openSpofflinePlaylist(playlist),
        trailing: IconButton(
          tooltip: _text('Open playlist', 'Çalma listesini aç'),
          onPressed: () => _openSpofflinePlaylist(playlist),
          icon: Icon(Icons.play_arrow_rounded, color: colors.primary),
        ),
      ),
    );
  }

  Widget _buildSpofflinePlaylistCard(MediaPlaylist playlist) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openSpofflinePlaylist(playlist),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: playlist.iconPath != null &&
                              File(playlist.iconPath!).existsSync()
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(9),
                              child: Image.file(
                                File(playlist.iconPath!),
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Icon(
                                      playlist.kind == MediaKind.audio
                                          ? Icons.queue_music
                                          : Icons.video_library_outlined,
                                      size: 44,
                                      color: colors.primary,
                                    ),
                              ),
                            )
                          : Icon(
                              playlist.kind == MediaKind.audio
                                  ? Icons.queue_music
                                  : Icons.video_library_outlined,
                              size: 44,
                              color: colors.primary,
                            ),
                    ),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.play_circle_fill_rounded,
                          size: 34,
                          color: colors.primary,
                          shadows: [
                            Shadow(
                              color: Colors.black.withValues(alpha: 0.5),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${playlist.trackPaths.length} ${_text('items', 'öğe')}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<_PlaylistMenuAction>(
                    tooltip: _text('Playlist options', 'Çalma listesi ayarları'),
                    onSelected: (action) =>
                        _handleSpofflinePlaylistAction(action, playlist),
                    itemBuilder: _buildPlaylistMenuItems,
                    iconSize: 20,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpofflineMediaCard(
    MediaTrack track, {
    required bool compact,
  }) {
    final colors = Theme.of(context).colorScheme;
    final selected = _selectedTrack?.path == track.path;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _playTrack(track),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: track.kind == MediaKind.video ? 16 / 9 : 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected
                        ? colors.primaryContainer
                        : colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: colors.primary.withValues(alpha: 0.3),
                              blurRadius: 14,
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    track.kind == MediaKind.audio
                        ? Icons.graphic_eq_rounded
                        : Icons.movie_outlined,
                    size: compact ? 34 : 42,
                    color: colors.primary,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                track.extension,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpofflineVideoStage({required bool compact}) {
    final colors = Theme.of(context).colorScheme;
    final videoTracks = widget.library.tracks
        .where((track) => track.kind == MediaKind.video)
        .toList();
    final selectedTrack = _selectedTrack;
    final selectedVideo = selectedTrack?.kind == MediaKind.video &&
        videoTracks.any((track) => track.path == selectedTrack?.path);
    final stageHeight = compact ? 210.0 : 340.0;
    return SizedBox(
      height: stageHeight,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: Colors.black,
              child: selectedVideo && !_spofflineVideoFullscreen
                  ? Video(controller: _videoController)
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.video_library_outlined,
                            size: 44,
                            color: Colors.white54,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            videoTracks.isEmpty
                                ? _text(
                                    'Add MP4 videos to your library.',
                                    'Kitaplığınıza MP4 video ekleyin.',
                                  )
                                : _text(
                                    'Select a video below to play.',
                                    'Oynatmak için aşağıdan video seçin.',
                                  ),
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
            ),
            if (selectedVideo)
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filledTonal(
                  tooltip: _text('Fullscreen', 'Tam ekran'),
                  onPressed: () =>
                      setState(() => _spofflineVideoFullscreen = true),
                  icon: const Icon(Icons.fullscreen),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpofflineFullscreenStage() {
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Video(controller: _videoController),
          Positioned(
            top: 12,
            right: 12,
            child: IconButton.filledTonal(
              tooltip: _text('Exit fullscreen', 'Tam ekrandan çık'),
              onPressed: () =>
                  setState(() => _spofflineVideoFullscreen = false),
              icon: const Icon(Icons.fullscreen_exit),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpofflinePlaylistsPage({
    required Key key,
    required bool compact,
  }) {
    final query = _spofflineSearch.toLowerCase();
    final playlists = widget.library.playlists
        .where((playlist) => playlist.name.toLowerCase().contains(query))
        .toList();
    return SingleChildScrollView(
      key: key,
      padding: EdgeInsets.all(compact ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSpofflineSectionHeading(
            _text('Playlists', 'Çalma listeleri'),
            trailing: FilledButton.icon(
              onPressed: () => unawaited(
                _createPlaylist(
                  openInEditor: true,
                  fromPlaylistManager: true,
                ),
              ),
              icon: const Icon(Icons.add, size: 18),
              label: Text(_text('New playlist', 'Yeni çalma listesi')),
            ),
          ),
          if (playlists.isEmpty)
            _buildSpofflineEmptyState(
              icon: Icons.queue_music_outlined,
              title: query.isEmpty
                  ? _text('No playlists yet', 'Henüz çalma listesi yok')
                  : _text(
                      'No playlists match your search',
                      'Aramanızla eşleşen liste yok',
                    ),
              message: query.isEmpty
                  ? _text(
                      'Create a playlist to organize your music and videos.',
                      'Müzik ve videolarınızı düzenlemek için çalma listesi oluşturun.',
                    )
                  : _text(
                      'Try a different name.',
                      'Başka bir ad deneyin.',
                    ),
              action: query.isEmpty
                  ? FilledButton.icon(
                      onPressed: () => unawaited(
                        _createPlaylist(
                          openInEditor: true,
                          fromPlaylistManager: true,
                        ),
                      ),
                      icon: const Icon(Icons.add),
                      label: Text(_text('New playlist', 'Yeni çalma listesi')),
                    )
                  : null,
            )
          else
            _buildSpofflineCardGrid(
              compact: compact,
              children: playlists
                  .map((playlist) => _buildSpofflinePlaylistManagerCard(
                        playlist,
                        compact: compact,
                      ))
                  .toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildSpofflinePlaylistManagerCard(
    MediaPlaylist playlist, {
    required bool compact,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _buildPlaylistArtwork(playlist, compact ? 42 : 48),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${playlist.trackPaths.length} ${_text('items', 'öğe')} · '
                        '${playlist.kind == MediaKind.audio ? _text('Music', 'Müzik') : _text('Videos', 'Videolar')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _openSpofflinePlaylist(
                    playlist,
                    fromPlaylistManager: true,
                  ),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(_text('Open', 'Aç')),
                ),
                IconButton(
                  tooltip: _text('Rename', 'Yeniden adlandır'),
                  onPressed: () => unawaited(_renamePlaylist(playlist)),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: _text('Change image', 'Görseli değiştir'),
                  onPressed: () => unawaited(_choosePlaylistIcon(playlist)),
                  icon: const Icon(Icons.image_outlined),
                ),
                IconButton(
                  tooltip: _text('Delete', 'Sil'),
                  onPressed: () => unawaited(_deletePlaylist(playlist)),
                  color: colors.error,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpofflinePlaylistPage({
    required Key key,
    required bool compact,
  }) {
    final playlist = _desktopPlaylist(_desktopPlaylistId);
    if (playlist == null) {
      return Center(
        key: key,
        child: FilledButton(
          onPressed: () => _showSpofflinePage(_SpofflinePage.home),
          child: Text(_text('Back to library', 'Kitaplığa dön')),
        ),
      );
    }

    final query = _spofflineSearch.toLowerCase();
    final tracks = widget.library.tracks
        .where(
          (track) =>
              playlist.trackPaths.contains(track.path) &&
              (query.isEmpty || track.title.toLowerCase().contains(query)),
        )
        .toList();
    final isVideoPlaylist = playlist.kind == MediaKind.video;
    return Column(
      key: key,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(compact ? 16 : 24, 14, compact ? 16 : 24, 12),
          child: Row(
            children: [
              IconButton(
                tooltip: _text('Back', 'Geri'),
                onPressed: () => _showSpofflinePage(
                  _spofflinePlaylistFromManager
                      ? _SpofflinePage.playlists
                      : _SpofflinePage.home,
                ),
                icon: const Icon(Icons.arrow_back),
              ),
              _buildPlaylistArtwork(playlist, 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${playlist.trackPaths.length} ${_text('items', 'öğe')}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (!compact)
                FilledButton.tonalIcon(
                  onPressed: () => _addTrackToSpofflinePlaylist(playlist),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(_text('Add media', 'Medya ekle')),
                )
              else
                IconButton.filledTonal(
                  tooltip: _text('Add media', 'Medya ekle'),
                  onPressed: () => _addTrackToSpofflinePlaylist(playlist),
                  icon: const Icon(Icons.add),
                ),
              PopupMenuButton<_PlaylistMenuAction>(
                tooltip: _text('Playlist options', 'Çalma listesi ayarları'),
                onSelected: (action) =>
                    _handleSpofflinePlaylistAction(action, playlist),
                itemBuilder: _buildPlaylistMenuItems,
              ),
            ],
          ),
        ),
        Expanded(
          child: tracks.isEmpty
              ? _buildSpofflineEmptyState(
                  icon: isVideoPlaylist
                      ? Icons.video_library_outlined
                      : Icons.queue_music_outlined,
                  title: query.isNotEmpty
                      ? _text('No matching items', 'Eşleşen öğe yok')
                      : _text('This playlist is empty', 'Bu çalma listesi boş'),
                  message: query.isNotEmpty
                      ? _text(
                          'Try a different search.',
                          'Başka bir arama deneyin.',
                        )
                      : _text(
                          'Add media from your library to get started.',
                          'Başlamak için kitaplığınızdan medya ekleyin.',
                        ),
                  action: query.isEmpty
                      ? OutlinedButton.icon(
                          onPressed: () =>
                              _addTrackToSpofflinePlaylist(playlist),
                          icon: const Icon(Icons.add),
                          label: Text(_text('Add media', 'Medya ekle')),
                        )
                      : null,
                )
              : ListView(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 12 : 24,
                    0,
                    compact ? 12 : 24,
                    16,
                  ),
                  children: tracks.map(_buildTrackTile).toList(),
                ),
        ),
      ],
    );
  }

  Future<void> _addTrackToSpofflinePlaylist(MediaPlaylist playlist) async {
    final availableTracks = widget.library.tracks
        .where(
          (track) =>
              track.kind == playlist.kind &&
              !playlist.trackPaths.contains(track.path),
        )
        .toList();
    if (availableTracks.isEmpty) {
      _showMessage(
        _text(
          'There are no more matching items in your library.',
          'Kitaplığınızda eklenecek başka uygun öğe yok.',
        ),
      );
      return;
    }
    final track = await showDialog<MediaTrack>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(_text('Add media', 'Medya ekle')),
        children: availableTracks
            .map(
              (item) => SimpleDialogOption(
                onPressed: () => Navigator.pop(context, item),
                child: Row(
                  children: [
                    Icon(
                      item.kind == MediaKind.audio
                          ? Icons.music_note
                          : Icons.movie_outlined,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
    if (track == null || !mounted) return;
    try {
      await widget.library.addTrackToPlaylist(playlist.id, track);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) {
        _showMessage(
          _text(
            'Could not add item to playlist: $error',
            'Öğe çalma listesine eklenemedi: $error',
          ),
        );
      }
    }
  }

  Widget _buildSpofflineSettingsPage({
    required Key key,
    required bool compact,
  }) {
    final settings = widget.settings;
    final colors = Theme.of(context).colorScheme;
    final layoutSegments = [
      ButtonSegment(
        value: AppLayout.classic,
        icon: const Icon(Icons.view_sidebar_outlined),
        label: Text(_text('Classic', 'Klasik')),
      ),
      if (Platform.isWindows)
        ButtonSegment(
          value: AppLayout.unified,
          icon: const Icon(Icons.dashboard_outlined),
          label: Text(_text('Unified', 'Birleşik')),
        ),
      const ButtonSegment(
        value: AppLayout.spoffline,
        icon: Icon(Icons.graphic_eq_rounded),
        label: Text('spoffline'),
      ),
    ];
    return SingleChildScrollView(
      key: key,
      padding: EdgeInsets.all(compact ? 16 : 24),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _text('Settings', 'Ayarlar'),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              _buildSpofflineSettingsCard(
                title: _text('Layout', 'Düzen'),
                children: [
                  Text(
                    _text(
                      'Choose how your library is organized.',
                      'Kitaplığınızın düzenini seçin.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<AppLayout>(
                    showSelectedIcon: false,
                    segments: layoutSegments,
                    selected: {settings.layout},
                    onSelectionChanged: (selection) => unawaited(
                      _saveSpofflineSettings(
                        settings.copyWith(layout: selection.first),
                      ),
                    ),
                  ),
                  if (Platform.isWindows)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _text('Tint app logo', 'Uygulama logosunu boya'),
                      ),
                      value: settings.tintLogoWithTheme,
                      onChanged: (value) => unawaited(
                        _saveSpofflineSettings(
                          settings.copyWith(tintLogoWithTheme: value),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _buildSpofflineSettingsCard(
                title: _text('Preferences', 'Tercihler'),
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
                    onSelectionChanged: (selection) => unawaited(
                      _saveSpofflineSettings(
                        settings.copyWith(isTurkish: selection.first),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _text('Appearance', 'Görünüm'),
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
                    onSelectionChanged: (selection) => unawaited(
                      _saveSpofflineSettings(
                        settings.copyWith(
                          themeMode: selection.first
                              ? ThemeMode.dark
                              : ThemeMode.light,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildSpofflineSettingsCard(
                title: _text('Three-color theme', 'Üç renkli tema'),
                children: [
                  Text(
                    _text(
                      'Customize the primary, accent, and background colors.',
                      'Ana, vurgu ve arka plan renklerini özelleştirin.',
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
                      if (color != null && mounted) {
                        await _saveSpofflineSettings(
                          settings.copyWith(primaryColor: color),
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
                      if (color != null && mounted) {
                        await _saveSpofflineSettings(
                          settings.copyWith(accentColor: color),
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
                        _text('Background color', 'Arka plan'),
                      );
                      if (color != null && mounted) {
                        await _saveSpofflineSettings(
                          settings.copyWith(backgroundColor: color),
                        );
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildSpofflineSettingsCard(
                title: _text('Updates', 'Güncellemeler'),
                children: [
                  Text(
                    _text(
                      'Check for a newer version of spoffline.',
                      'spoffline için yeni sürüm olup olmadığını denetleyin.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _checkingForUpdates
                        ? null
                        : () => unawaited(_checkForUpdates(manual: true)),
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
                          : _text(
                              'Check for updates',
                              'Güncellemeleri denetle',
                            ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpofflineSettingsCard({
    required String title,
    required List<Widget> children,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }

  Future<void> _saveSpofflineSettings(PlayerSettings settings) async {
    try {
      await widget.onSettingsChanged(settings);
      if (mounted) setState(() {});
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

  Widget _buildSpofflineEmptyState({
    required IconData icon,
    required String title,
    required String message,
    Widget? action,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 44,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (action != null) ...[const SizedBox(height: 14), action],
          ],
        ),
      ),
    );
  }

  Widget _buildSpofflineInlineEmpty(String message) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 4, 2, 12),
    child: Text(message, style: Theme.of(context).textTheme.bodySmall),
  );

  Widget _buildSpofflineBottomNavigation() {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 58,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildSpofflineBottomNavItem(
            _SpofflinePage.home,
            Icons.home_outlined,
            _text('Home', 'Ana sayfa'),
          ),
          _buildSpofflineBottomNavItem(
            _SpofflinePage.playlists,
            Icons.queue_music_outlined,
            _text('Playlists', 'Çalma listeleri'),
          ),
          _buildSpofflineBottomNavItem(
            _SpofflinePage.settings,
            Icons.settings_outlined,
            _text('Settings', 'Ayarlar'),
          ),
        ],
      ),
    );
  }

  Widget _buildSpofflineBottomNavItem(
    _SpofflinePage page,
    IconData icon,
    String label,
  ) {
    final selected = _spofflinePage == page ||
        (page == _SpofflinePage.home &&
            _spofflinePage == _SpofflinePage.playlist);
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => _showSpofflinePage(page),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 21,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpofflinePlayerPanel() {
    final colors = Theme.of(context).colorScheme;
    final track = _selectedTrack;
    final expanded = _spofflinePlayerPanelExpanded;
    final panelWidth = expanded ? 260.0 : 48.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      width: panelWidth,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(left: BorderSide(color: colors.outlineVariant)),
      ),
      child: InkWell(
        onTap: expanded
            ? null
            : () => setState(() => _spofflinePlayerPanelExpanded = true),
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  if (expanded)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 18),
                        child: Text(
                          _text('Now Playing', 'Şimdi çalıyor'),
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: expanded
                        ? _text('Collapse player panel', 'Oynatıcı panelini daralt')
                        : _text('Expand player panel', 'Oynatıcı panelini genişlet'),
                    onPressed: () => setState(
                      () => _spofflinePlayerPanelExpanded = !expanded,
                    ),
                    icon: Icon(
                      expanded
                          ? Icons.keyboard_double_arrow_right
                          : Icons.keyboard_double_arrow_left,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
            if (expanded) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: ColoredBox(
                      color: colors.surfaceContainerHighest,
                      child: Icon(
                        track?.kind == MediaKind.video
                            ? Icons.movie_outlined
                            : Icons.graphic_eq_rounded,
                        size: 68,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      track?.title ?? _text('Not playing', 'Oynatılmıyor'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track?.extension ?? _text('Local library', 'Yerel kitaplık'),
                      maxLines: 1,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              StreamBuilder<bool>(
                stream: _player.stream.playing,
                initialData: false,
                builder: (context, snapshot) => Padding(
                  padding: const EdgeInsets.all(18),
                  child: _SpofflineVisualizer(isPlaying: snapshot.data ?? false),
                ),
              ),
            ] else ...[
              const Spacer(),
              StreamBuilder<bool>(
                stream: _player.stream.playing,
                initialData: false,
                builder: (context, snapshot) => _SpofflineVisualizer(
                  isPlaying: snapshot.data ?? false,
                  vertical: true,
                ),
              ),
              const Spacer(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSpofflinePlayerBar({required bool compact}) {
    final colors = Theme.of(context).colorScheme;
    final track = _selectedTrack;
    final isVideo = track?.kind == MediaKind.video;
    final height = compact ? 62.0 : 68.0;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 20),
      child: Row(
        children: [
          SizedBox(
            width: compact ? 142 : 230,
            child: Row(
              children: [
                Container(
                  width: compact ? 36 : 42,
                  height: compact ? 36 : 42,
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    isVideo
                        ? Icons.movie_outlined
                        : Icons.graphic_eq_rounded,
                    color: colors.primary,
                    size: compact ? 20 : 23,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track?.title ?? _text('Not playing', 'Oynatılmıyor'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        track?.extension ?? _text('spoffline', 'spoffline'),
                        maxLines: 1,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (compact)
            const Spacer()
          else
            Expanded(
              child: isVideo
                  ? Center(
                      child: Text(
                        _text(
                          'Use the video controls above',
                          'Yukarıdaki video kontrollerini kullanın',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              tooltip: _text('Previous', 'Önceki'),
                              onPressed: track == null ? null : _playPrevious,
                              icon: const Icon(Icons.skip_previous_rounded),
                            ),
                            StreamBuilder<bool>(
                              stream: _player.stream.playing,
                              initialData: false,
                              builder: (context, snapshot) {
                                final playing = snapshot.data ?? false;
                                return IconButton(
                                  tooltip: playing
                                      ? _text('Pause', 'Duraklat')
                                      : _text('Play', 'Oynat'),
                                  onPressed: track == null || _busy
                                      ? null
                                      : () => _player.playOrPause(),
                                  color: colors.primary,
                                  iconSize: 28,
                                  icon: AnimatedRotation(
                                    turns: playing ? 0.5 : 0,
                                    duration: const Duration(milliseconds: 180),
                                    child: Icon(
                                      playing
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                    ),
                                  ),
                                );
                              },
                            ),
                            IconButton(
                              tooltip: _text('Next', 'Sonraki'),
                              onPressed: track == null ? null : _playNext,
                              icon: const Icon(Icons.skip_next_rounded),
                            ),
                          ],
                        ),
                        SizedBox(
                          height: 19,
                          child: _buildSpofflineSeekBar(),
                        ),
                      ],
                    ),
          if (compact)
            StreamBuilder<bool>(
              stream: _player.stream.playing,
              initialData: false,
              builder: (context, snapshot) => IconButton(
                tooltip: snapshot.data ?? false
                    ? _text('Pause', 'Duraklat')
                    : _text('Play', 'Oynat'),
                onPressed: track == null || _busy || isVideo
                    ? null
                    : () => _player.playOrPause(),
                color: colors.primary,
                icon: Icon(
                  snapshot.data ?? false
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 28,
                ),
              ),
            )
          else if (!isVideo)
            SizedBox(
              width: 170,
              child: Row(
                children: [
                  IconButton(
                    tooltip: _player.state.volume == 0
                        ? _text('Unmute', 'Sesi aç')
                        : _text('Mute', 'Sessize al'),
                    onPressed: _toggleSpofflineMute,
                    icon: Icon(
                      _player.state.volume == 0
                          ? Icons.volume_off_outlined
                          : Icons.volume_up_outlined,
                      size: 19,
                    ),
                  ),
                  Expanded(
                    child: StreamBuilder<double>(
                      stream: _player.stream.volume,
                      initialData: 100,
                      builder: (context, snapshot) => Slider(
                        value: (snapshot.data ?? 100).clamp(0, 100).toDouble(),
                        max: 100,
                        onChanged: (value) {
                          _spofflineVolumeTimer?.cancel();
                          _player.setVolume(value);
                          if (value > 0) _spofflineLastVolume = value;
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (compact && !isVideo) ...[
            IconButton(
              tooltip: _text('Previous', 'Önceki'),
              onPressed: track == null ? null : _playPrevious,
              icon: const Icon(Icons.skip_previous_rounded, size: 20),
            ),
            IconButton(
              tooltip: _text('Next', 'Sonraki'),
              onPressed: track == null ? null : _playNext,
              icon: const Icon(Icons.skip_next_rounded, size: 20),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSpofflineSeekBar() {
    return StreamBuilder<Duration>(
      stream: _player.stream.position,
      initialData: Duration.zero,
      builder: (context, positionSnapshot) => StreamBuilder<Duration>(
        stream: _player.stream.duration,
        initialData: Duration.zero,
        builder: (context, durationSnapshot) {
          final position = positionSnapshot.data ?? Duration.zero;
          final duration = durationSnapshot.data ?? Duration.zero;
          final max = math.max(1, duration.inMilliseconds).toDouble();
          return Row(
            children: [
              SizedBox(
                width: 38,
                child: Text(
                  _formatDuration(position),
                  style: Theme.of(context).textTheme.labelSmall,
                  textAlign: TextAlign.right,
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(trackHeight: 2),
                  child: Slider(
                    value: position.inMilliseconds
                        .toDouble()
                        .clamp(0, max)
                        .toDouble(),
                    max: max,
                    onChanged: trackCanSeek
                        ? (value) => _player.seek(
                            Duration(milliseconds: value.round()),
                          )
                        : null,
                  ),
                ),
              ),
              SizedBox(
                width: 38,
                child: Text(
                  _formatDuration(duration),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  bool get trackCanSeek =>
      _selectedTrack != null && _player.state.duration > Duration.zero;

  void _toggleSpofflineMute() {
    final currentVolume = _player.state.volume;
    final targetVolume = currentVolume <= 0 ? _spofflineLastVolume : 0.0;
    if (currentVolume > 0) _spofflineLastVolume = currentVolume;
    _spofflineVolumeTimer?.cancel();
    final startedAt = DateTime.now();
    _spofflineVolumeTimer = Timer.periodic(
      const Duration(milliseconds: 16),
      (timer) {
        final progress =
            DateTime.now().difference(startedAt).inMilliseconds / 220;
        final eased = (1 - math.pow(1 - progress.clamp(0, 1), 3)).toDouble();
        _player.setVolume(
          currentVolume + (targetVolume - currentVolume) * eased,
        );
        if (progress >= 1) {
          _player.setVolume(targetVolume);
          timer.cancel();
          _spofflineVolumeTimer = null;
        }
      },
    );
  }

  Widget _buildDesktopWorkspace() {
    final colors = Theme.of(context).colorScheme;
    final selectedPlaylist = _desktopPlaylist(_desktopPlaylistId);
    final visibleTracks = widget.library.tracks.where((track) {
      if (track.kind != _desktopMediaKind) return false;
      return selectedPlaylist == null ||
          selectedPlaylist.trackPaths.contains(track.path);
    }).toList();
    final viewKey =
        '${_desktopMediaKind.name}:${selectedPlaylist?.id ?? 'library'}';

    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  _buildDesktopHeader(colors),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: animation.drive(
                            Tween<Offset>(
                              begin: const Offset(0.035, 0),
                              end: Offset.zero,
                            ).chain(
                              CurveTween(curve: Curves.easeOutCubic),
                            ),
                          ),
                          child: child,
                        ),
                      ),
                      child: _buildDesktopMediaView(
                        key: ValueKey(viewKey),
                        playlist: selectedPlaylist,
                        tracks: visibleTracks,
                      ),
                    ),
                  ),
                  if (_desktopMediaKind == MediaKind.audio)
                    _buildDesktopPlayerBar(colors),
                ],
              ),
            ),
            _buildDesktopSidebar(colors),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopHeader(ColorScheme colors) {
    final selectedPlaylist = _desktopPlaylist(_desktopPlaylistId);
    final title = selectedPlaylist?.name ??
        (_desktopMediaKind == MediaKind.audio
            ? _text('Music', 'Müzik')
            : _text('Videos', 'Videolar'));
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
      child: Row(
        children: [
          _buildDesktopBrandIcon(colors),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            tooltip: _text('Add MP3 or MP4 files', 'MP3 veya MP4 ekle'),
            onPressed: _libraryBusy ? null : _addFiles,
            icon: _libraryBusy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add),
          ),
          IconButton(
            tooltip: _text('Scan a folder', 'Klasör tara'),
            onPressed: _libraryBusy ? null : _scanFolder,
            icon: const Icon(Icons.folder_open_outlined),
          ),
          IconButton(
            tooltip: _text('Options', 'Ayarlar'),
            onPressed: _showOptions,
            icon: const Icon(Icons.tune_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _buildDesktopBrandIcon(ColorScheme colors) {
    final tinted = widget.settings.tintLogoWithTheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: tinted ? colors.primary : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        Icons.graphic_eq_rounded,
        size: 23,
        color: tinted ? colors.onPrimary : colors.onSurface,
      ),
    );
  }

  Widget _buildDesktopSidebar(ColorScheme colors) {
    final width = _desktopSidebarExpanded ? 264.0 : 72.0;
    final matchingPlaylists = widget.library.playlists
        .where((playlist) => playlist.kind == _desktopMediaKind)
        .toList();
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeInOut,
      width: width,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(left: BorderSide(color: colors.outlineVariant)),
      ),
      child: Column(
        children: [
          Align(
            alignment: _desktopSidebarExpanded
                ? Alignment.centerRight
                : Alignment.center,
            child: IconButton(
              tooltip: _desktopSidebarExpanded
                  ? _text('Collapse library', 'Kitaplığı daralt')
                  : _text('Expand library', 'Kitaplığı genişlet'),
              onPressed: () => setState(
                () => _desktopSidebarExpanded = !_desktopSidebarExpanded,
              ),
              icon: Icon(
                _desktopSidebarExpanded
                    ? Icons.keyboard_double_arrow_right
                    : Icons.keyboard_double_arrow_left,
              ),
            ),
          ),
          _buildDesktopCategory(
            kind: MediaKind.audio,
            icon: Icons.music_note_rounded,
            label: _text('Music', 'Müzik'),
          ),
          _buildDesktopCategory(
            kind: MediaKind.video,
            icon: Icons.movie_outlined,
            label: _text('MP4 videos', 'MP4 videolar'),
          ),
          if (_desktopSidebarExpanded) ...[
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _text('PLAYLISTS', 'ÇALMA LİSTELERİ'),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: _text(
                      'Create playlist',
                      'Çalma listesi oluştur',
                    ),
                    onPressed: _createPlaylist,
                    icon: const Icon(Icons.add, size: 20),
                  ),
                ],
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: IconButton(
                tooltip: _text('Create playlist', 'Çalma listesi oluştur'),
                onPressed: _createPlaylist,
                icon: const Icon(Icons.add),
              ),
            ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                _desktopSidebarExpanded ? 8 : 10,
                0,
                _desktopSidebarExpanded ? 8 : 10,
                12,
              ),
              children: matchingPlaylists
                  .map((playlist) => _buildDesktopPlaylistItem(playlist))
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopCategory({
    required MediaKind kind,
    required IconData icon,
    required String label,
  }) {
    final selected = _desktopMediaKind == kind && _desktopPlaylistId == null;
    final colors = Theme.of(context).colorScheme;
    final child = _desktopSidebarExpanded
        ? Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(label, maxLines: 1)),
              if (kind == MediaKind.video)
                Text(
                  '${widget.library.tracks.where((track) => track.kind == kind).length}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
            ],
          )
        : Icon(icon, size: 21);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _desktopSidebarExpanded ? 8 : 10,
        vertical: 2,
      ),
      child: Tooltip(
        message: label,
        child: Material(
          color: selected ? colors.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() {
              _desktopMediaKind = kind;
              _desktopPlaylistId = null;
            }),
            child: SizedBox(
              height: 46,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: _desktopSidebarExpanded ? 12 : 0,
                ),
                child: Center(
                  child: DefaultTextStyle(
                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                      color: selected
                          ? colors.onPrimaryContainer
                          : colors.onSurface,
                      fontWeight: selected ? FontWeight.w600 : null,
                    ),
                    child: IconTheme(
                      data: IconThemeData(
                        color: selected
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                      ),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopPlaylistItem(MediaPlaylist playlist) {
    final selected = playlist.id == _desktopPlaylistId;
    final colors = Theme.of(context).colorScheme;
    final customIcon = playlist.iconPath != null &&
        File(playlist.iconPath!).existsSync();
    final icon = ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: SizedBox(
        width: 34,
        height: 34,
        child: customIcon
            ? Image.file(
                File(playlist.iconPath!),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Icon(
                  playlist.kind == MediaKind.audio
                      ? Icons.queue_music
                      : Icons.video_library_outlined,
                ),
              )
            : Icon(
                playlist.kind == MediaKind.audio
                    ? Icons.queue_music
                    : Icons.video_library_outlined,
              ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _desktopPlaylistId = playlist.id),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                SizedBox(width: 54, child: Center(child: icon)),
                if (_desktopSidebarExpanded) ...[
                  Expanded(
                    child: Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: selected
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  PopupMenuButton<_PlaylistMenuAction>(
                    tooltip: _text('Playlist options', 'Çalma listesi ayarları'),
                    onSelected: (action) {
                      switch (action) {
                        case _PlaylistMenuAction.rename:
                          unawaited(_renamePlaylist(playlist));
                          break;
                        case _PlaylistMenuAction.changeIcon:
                          unawaited(_choosePlaylistIcon(playlist));
                          break;
                        case _PlaylistMenuAction.delete:
                          unawaited(_deletePlaylist(playlist));
                          break;
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: _PlaylistMenuAction.rename,
                        child: Text(_text('Rename', 'Yeniden adlandır')),
                      ),
                      PopupMenuItem(
                        value: _PlaylistMenuAction.changeIcon,
                        child: Text(_text('Change icon', 'Simgeyi değiştir')),
                      ),
                      PopupMenuItem(
                        value: _PlaylistMenuAction.delete,
                        child: Text(_text('Delete', 'Sil')),
                      ),
                    ],
                    icon: const Icon(Icons.more_vert, size: 18),
                  ),
                  const SizedBox(width: 4),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopMediaView({
    required Key key,
    required MediaPlaylist? playlist,
    required List<MediaTrack> tracks,
  }) {
    final title = playlist?.name ??
        (_desktopMediaKind == MediaKind.audio
            ? _text('Your music', 'Müziğiniz')
            : _text('Your videos', 'Videolarınız'));
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                _text(
                  '${tracks.length} ${tracks.length == 1 ? 'item' : 'items'}',
                  '${tracks.length} öğe',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Expanded(
          child: _desktopMediaKind == MediaKind.video
              ? _buildDesktopVideoBrowser(playlist: playlist, tracks: tracks)
              : tracks.isEmpty
              ? Center(
                  child: Text(
                    playlist == null
                        ? _text(
                            'Add MP3 files to start your music library.',
                            'Müzik kitaplığınız için MP3 dosyaları ekleyin.',
                          )
                        : _text(
                            'This playlist is empty. Add tracks from the menu.',
                            'Bu çalma listesi boş. Menüden parçalar ekleyin.',
                          ),
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  itemCount: tracks.length,
                  itemBuilder: (context, index) =>
                      _buildDesktopTrackRow(tracks[index]),
                ),
        ),
      ],
    );
  }

  Widget _buildDesktopVideoBrowser({
    required MediaPlaylist? playlist,
    required List<MediaTrack> tracks,
  }) {
    final selectedTrack = _selectedTrack;
    final selectedVideo =
        selectedTrack != null &&
        selectedTrack.kind == MediaKind.video &&
        tracks.any((track) => track.path == selectedTrack.path);
    final colors = Theme.of(context).colorScheme;
    final listWidth = MediaQuery.sizeOf(context).width < 1100 ? 220.0 : 260.0;
    final emptyMessage = playlist == null
        ? _text(
            'No videos yet. Add MP4 files to your library.',
            'Henüz video yok. Kitaplığınıza MP4 dosyaları ekleyin.',
          )
        : _text('This playlist is empty.', 'Bu çalma listesi boş.');

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ColoredBox(
                color: Colors.black,
                child: selectedVideo
                    ? Video(controller: _videoController)
                    : Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.video_library_outlined,
                              size: 48,
                              color: Colors.white54,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              tracks.isEmpty
                                  ? emptyMessage
                                  : _text(
                                      'Select a video from the list.',
                                      'Listeden bir video seçin.',
                                    ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: listWidth,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            playlist == null
                                ? _text('Video library', 'Video kitaplığı')
                                : _text(
                                    'Playlist videos',
                                    'Çalma listesi videoları',
                                  ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        Text(
                          '${tracks.length}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: colors.outlineVariant),
                  Expanded(
                    child: tracks.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                emptyMessage,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(8),
                            itemCount: tracks.length,
                            itemBuilder: (context, index) =>
                                _buildDesktopTrackRow(tracks[index]),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopTrackRow(MediaTrack track) {
    final selected = track.path == _selectedTrack?.path;
    final playlist = _desktopPlaylist(_desktopPlaylistId);
    final available = File(track.path).existsSync();
    final colors = Theme.of(context).colorScheme;
    if (track.kind == MediaKind.video) {
      final itemColor = selected ? colors.error : colors.onSurfaceVariant;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Material(
          color: selected ? colors.error.withValues(alpha: 0.06) : null,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _playTrack(track),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.movie_creation_outlined,
                    size: 24,
                    color: itemColor,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: selected ? colors.error : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          available
                              ? track.extension
                              : _text('File unavailable', 'Dosya kullanılamıyor'),
                          maxLines: 1,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: selected ? colors.error : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<_TrackMenuAction>(
                    tooltip: _text('Video options', 'Video seçenekleri'),
                    onSelected: (action) =>
                        _handleTrackMenuAction(action, track),
                    itemBuilder: (context) => _trackMenuItems(track, playlist),
                  ),
                  IconButton(
                    tooltip: _text('Remove from library', 'Kitaplıktan kaldır'),
                    onPressed: () => _removeTrack(track),
                    color: itemColor,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: selected ? colors.primaryContainer.withValues(alpha: 0.45) : null,
      borderRadius: BorderRadius.circular(10),
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(
          track.kind == MediaKind.audio
              ? Icons.music_note_rounded
              : Icons.movie_outlined,
        ),
        title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          available
              ? track.extension
              : _text('File unavailable', 'Dosya kullanılamıyor'),
          maxLines: 1,
        ),
        onTap: () => _playTrack(track),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected)
              Icon(
                Icons.volume_up_rounded,
                size: 18,
                color: colors.primary,
              ),
            PopupMenuButton<_TrackMenuAction>(
              tooltip: _text('Song options', 'Şarkı seçenekleri'),
              onSelected: (action) => _handleTrackMenuAction(action, track),
              itemBuilder: (context) => _trackMenuItems(track, playlist),
            ),
          ],
        ),
      ),
    );
  }

  List<PopupMenuEntry<_TrackMenuAction>> _trackMenuItems(
    MediaTrack track,
    MediaPlaylist? playlist,
  ) => [
    PopupMenuItem(
      value: _TrackMenuAction.rename,
      child: Text(_text('Rename item', 'Öğeyi yeniden adlandır')),
    ),
    PopupMenuItem(
      value: _TrackMenuAction.addToPlaylist,
      child: Text(_text('Add to playlist', 'Çalma listesine ekle')),
    ),
    if (playlist?.trackPaths.contains(track.path) ?? false)
      PopupMenuItem(
        value: _TrackMenuAction.removeFromPlaylist,
        child: Text(_text('Remove from playlist', 'Çalma listesinden kaldır')),
      ),
    PopupMenuItem(
      value: _TrackMenuAction.removeFromLibrary,
      child: Text(_text('Remove from library', 'Kitaplıktan kaldır')),
    ),
  ];

  void _handleTrackMenuAction(_TrackMenuAction action, MediaTrack track) {
    switch (action) {
      case _TrackMenuAction.rename:
        unawaited(_renameTrack(track));
        break;
      case _TrackMenuAction.addToPlaylist:
        unawaited(_addTrackToPlaylist(track));
        break;
      case _TrackMenuAction.removeFromPlaylist:
        unawaited(_removeTrackFromSelectedPlaylist(track));
        break;
      case _TrackMenuAction.removeFromLibrary:
        unawaited(_removeTrack(track));
        break;
    }
  }

  Widget _buildDesktopPlayerBar(ColorScheme colors) {
    final track = _selectedTrack;
    final compact = MediaQuery.sizeOf(context).width < 1100;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
      child: Row(
        children: [
          SizedBox(
            width: compact ? 170 : 220,
            child: Row(
              children: [
                Icon(
                  track?.kind == MediaKind.video
                      ? Icons.movie_outlined
                      : Icons.graphic_eq_rounded,
                  color: colors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track?.title ?? _text('Not playing', 'Oynatılmıyor'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (track != null)
                        Text(
                          track.extension,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _text('Previous', 'Önceki'),
            onPressed: track == null ? null : _playPrevious,
            icon: const Icon(Icons.skip_previous_rounded),
          ),
          StreamBuilder<bool>(
            stream: _player.stream.playing,
            initialData: false,
            builder: (context, snapshot) {
              final playing = snapshot.data ?? false;
              return IconButton.filledTonal(
                tooltip: playing
                    ? _text('Pause', 'Duraklat')
                    : _text('Play', 'Oynat'),
                onPressed: track == null || _busy
                    ? null
                    : () => _player.playOrPause(),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
              );
            },
          ),
          IconButton(
            tooltip: _text('Next', 'Sonraki'),
            onPressed: track == null ? null : _playNext,
            icon: const Icon(Icons.skip_next_rounded),
          ),
          const SizedBox(width: 16),
          Expanded(child: _buildSeekBar()),
          if (!compact) ...[
            const SizedBox(width: 20),
            SizedBox(width: 140, child: _buildVolumeControl()),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.settings.layout == AppLayout.spoffline &&
        (Platform.isWindows || Platform.isAndroid)) {
      return _buildSpofflineWorkspace();
    }
    if (Platform.isWindows && widget.settings.layout == AppLayout.unified) {
      return _buildDesktopWorkspace();
    }

    final screenWidth = MediaQuery.sizeOf(context).width;
    final compactHeader = screenWidth < 420;
    final sidebarWidth = Platform.isWindows
        ? (_desktopSidebarExpanded ? 264.0 : 72.0)
        : 0.0;
    final wide = screenWidth - sidebarWidth >= 900;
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
                color: !Platform.isWindows || widget.settings.tintLogoWithTheme
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                Icons.graphic_eq_rounded,
                size: 22,
                color: !Platform.isWindows || widget.settings.tintLogoWithTheme
                    ? Theme.of(context).colorScheme.onPrimary
                    : Theme.of(context).colorScheme.onSurface,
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
      body: Row(
        children: [
          Expanded(
            child: Center(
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
            ),
          if (Platform.isWindows)
            _buildDesktopSidebar(Theme.of(context).colorScheme),
        ],
      ),
    );
  }

  Widget _buildPlayerCard() {
    final track = _selectedTrack;
    final useBuiltInVideoControls = track?.kind == MediaKind.video;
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
            if (!useBuiltInVideoControls) ...[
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
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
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
            ],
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
    final hasMediaNavigation = Platform.isWindows || Platform.isAndroid;
    final selectedPlaylist = hasMediaNavigation
        ? _desktopPlaylist(_desktopPlaylistId)
        : null;
    final tracks = hasMediaNavigation
        ? widget.library.tracks.where((track) {
            if (track.kind != _desktopMediaKind) return false;
            return selectedPlaylist == null ||
                selectedPlaylist.trackPaths.contains(track.path);
          }).toList()
        : widget.library.tracks;
    final sidebarWidth = Platform.isWindows
        ? (_desktopSidebarExpanded ? 264.0 : 72.0)
        : 0.0;
    final wide = MediaQuery.sizeOf(context).width - sidebarWidth >= 900;
    final title = selectedPlaylist?.name ??
        (hasMediaNavigation
            ? _desktopMediaKind == MediaKind.audio
                  ? _text('Music library', 'Müzik kitaplığı')
                  : _text('Video library', 'Video kitaplığı')
            : _text('Your library', 'Kitaplığınız'));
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
                    title,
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
            if (Platform.isAndroid) _buildMobileLibraryFilters(),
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
                      selectedPlaylist != null
                          ? _text(
                              'This playlist is empty.',
                              'Bu çalma listesi boş.',
                            )
                          : _text(
                            hasMediaNavigation
                                ? _desktopMediaKind == MediaKind.video
                                      ? 'No videos in your library.'
                                      : 'No music in your library.'
                                : 'Your library is empty.',
                            hasMediaNavigation
                                ? _desktopMediaKind == MediaKind.video
                                      ? 'Kitaplığınızda video yok.'
                                      : 'Kitaplığınızda müzik yok.'
                                : 'Kitaplığınız boş.',
                            ),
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

  Widget _buildMobileLibraryFilters() {
    final colors = Theme.of(context).colorScheme;
    final playlists = widget.library.playlists
        .where((playlist) => playlist.kind == _desktopMediaKind)
        .toList();
    final selectedPlaylist = _desktopPlaylist(_desktopPlaylistId);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<MediaKind>(
            segments: [
              ButtonSegment(
                value: MediaKind.audio,
                icon: const Icon(Icons.music_note_rounded),
                label: Text(_text('Music', 'Müzik')),
              ),
              ButtonSegment(
                value: MediaKind.video,
                icon: const Icon(Icons.movie_outlined),
                label: Text(_text('Videos', 'Videolar')),
              ),
            ],
            selected: {_desktopMediaKind},
            onSelectionChanged: (selection) {
              setState(() {
                _desktopMediaKind = selection.first;
                if (_desktopPlaylist(_desktopPlaylistId)?.kind !=
                    _desktopMediaKind) {
                  _desktopPlaylistId = null;
                }
              });
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        avatar: Icon(
                          _desktopMediaKind == MediaKind.audio
                              ? Icons.library_music_outlined
                              : Icons.video_library_outlined,
                          size: 18,
                        ),
                        label: Text(_text('Library', 'Kitaplık')),
                        selected: selectedPlaylist == null,
                        onSelected: (_) =>
                            setState(() => _desktopPlaylistId = null),
                      ),
                      ...playlists.map((playlist) {
                        final hasCustomIcon =
                            playlist.iconPath != null &&
                            File(playlist.iconPath!).existsSync();
                        return Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            avatar: hasCustomIcon
                                ? ClipOval(
                                    child: Image.file(
                                      File(playlist.iconPath!),
                                      width: 20,
                                      height: 20,
                                      fit: BoxFit.cover,
                                      errorBuilder:
                                          (context, error, stackTrace) => Icon(
                                            playlist.kind == MediaKind.audio
                                                ? Icons.queue_music
                                                : Icons.video_library_outlined,
                                            size: 18,
                                          ),
                                    ),
                                  )
                                : Icon(
                                    playlist.kind == MediaKind.audio
                                        ? Icons.queue_music
                                        : Icons.video_library_outlined,
                                    size: 18,
                                  ),
                            label: Text(
                              playlist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            selected: playlist.id == _desktopPlaylistId,
                            onSelected: (_) => setState(() {
                              _desktopMediaKind = playlist.kind;
                              _desktopPlaylistId = playlist.id;
                            }),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: _text('Create playlist', 'Çalma listesi oluştur'),
                onPressed: _createPlaylist,
                icon: const Icon(Icons.add_circle_outline),
              ),
              if (selectedPlaylist != null)
                PopupMenuButton<_PlaylistMenuAction>(
                  tooltip: _text('Playlist options', 'Çalma listesi ayarları'),
                  onSelected: (action) {
                    switch (action) {
                      case _PlaylistMenuAction.rename:
                        unawaited(_renamePlaylist(selectedPlaylist));
                        break;
                      case _PlaylistMenuAction.changeIcon:
                        unawaited(_choosePlaylistIcon(selectedPlaylist));
                        break;
                      case _PlaylistMenuAction.delete:
                        unawaited(_deletePlaylist(selectedPlaylist));
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _PlaylistMenuAction.rename,
                      child: Text(_text('Rename', 'Yeniden adlandır')),
                    ),
                    PopupMenuItem(
                      value: _PlaylistMenuAction.changeIcon,
                      child: Text(_text('Change image', 'Görseli değiştir')),
                    ),
                    PopupMenuItem(
                      value: _PlaylistMenuAction.delete,
                      child: Text(_text('Delete', 'Sil')),
                    ),
                  ],
                  icon: Icon(Icons.more_vert, color: colors.onSurface),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTrackTile(MediaTrack track) {
    if (Platform.isWindows) return _buildDesktopTrackRow(track);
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
      trailing: PopupMenuButton<_TrackMenuAction>(
        tooltip: _text('Item options', 'Öğe seçenekleri'),
        onSelected: (action) => _handleTrackMenuAction(action, track),
        itemBuilder: (context) => _trackMenuItems(
          track,
          Platform.isAndroid ? _desktopPlaylist(_desktopPlaylistId) : null,
        ),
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

enum _SpofflinePage { home, playlists, playlist, settings }

class _SpofflineVisualizer extends StatefulWidget {
  const _SpofflineVisualizer({
    required this.isPlaying,
    this.vertical = false,
  });

  final bool isPlaying;
  final bool vertical;

  @override
  State<_SpofflineVisualizer> createState() => _SpofflineVisualizerState();
}

class _SpofflineVisualizerState extends State<_SpofflineVisualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _SpofflineVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying == oldWidget.isPlaying) return;
    if (widget.isPlaying) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final bars = List<Widget>.generate(8, (index) {
          final phase = _controller.value * math.pi * 2 + index * 0.83;
          final level = widget.isPlaying ? math.sin(phase).abs() : 0.18;
          if (widget.vertical) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 4 + 16 * level,
                height: 4,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.55 + 0.45 * level),
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: widget.isPlaying
                      ? [
                          BoxShadow(
                            color: color.withValues(alpha: 0.35),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
              ),
            );
          }
          return Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                height: 6 + 26 * level,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.55 + 0.45 * level),
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: widget.isPlaying
                      ? [
                          BoxShadow(
                            color: color.withValues(alpha: 0.35),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          );
        });
        return widget.vertical
            ? SizedBox(
                height: 136,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: bars,
                ),
              )
            : SizedBox(
                height: 36,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: bars,
                ),
              );
      },
    );
  }
}

enum _PlaylistMenuAction { rename, changeIcon, delete }

enum _TrackMenuAction {
  rename,
  addToPlaylist,
  removeFromPlaylist,
  removeFromLibrary,
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.label,
    required this.initialValue,
    required this.isTurkish,
  });

  final String title;
  final String label;
  final String initialValue;
  final bool isTurkish;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _controller;
  bool _showEmptyNameError = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_controller.text.trim().isEmpty) {
      setState(() => _showEmptyNameError = true);
      return;
    }
    Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: _showEmptyNameError
            ? (widget.isTurkish
                  ? 'Bu alan boş bırakılamaz'
                  : 'This field cannot be empty')
            : null,
      ),
      onChanged: (value) {
        if (value.trim().isNotEmpty && _showEmptyNameError) {
          setState(() => _showEmptyNameError = false);
        }
      },
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.isTurkish ? 'İptal' : 'Cancel'),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(widget.isTurkish ? 'Kaydet' : 'Save'),
      ),
    ],
  );
}

String _colorHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({
    required this.initialColor,
    required this.title,
    required this.isTurkish,
    required this.allowRgbEntry,
  });

  final Color initialColor;
  final String title;
  final bool isTurkish;
  final bool allowRgbEntry;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late final TextEditingController _hexController;
  late final List<TextEditingController> _rgbControllers;
  late Color _color;
  bool _isValidHex = true;
  bool _isValidRgb = true;
  bool _useRgbFields = false;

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
    _rgbControllers = [
      TextEditingController(text: '$_red'),
      TextEditingController(text: '$_green'),
      TextEditingController(text: '$_blue'),
    ];
  }

  @override
  void dispose() {
    _hexController.dispose();
    for (final controller in _rgbControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _updateColor(Color color) {
    setState(() {
      _color = color;
      _isValidHex = true;
      _isValidRgb = true;
      _hexController.value = TextEditingValue(
        text: _colorHex(color).substring(1),
        selection: TextSelection.collapsed(offset: _colorHex(color).length - 1),
      );
      _setRgbControllerValues();
    });
  }

  void _updateFromHex(String value) {
    final hex = value.trim().replaceFirst('#', '');
    final parsed = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
    setState(() {
      _isValidHex = parsed != null;
      if (parsed != null) {
        _color = Color(0xFF000000 | parsed);
        _isValidRgb = true;
        _setRgbControllerValues();
      }
    });
  }

  void _updateFromRgb(int channel, String value) {
    final parsed = int.tryParse(value);
    setState(() {
      _isValidRgb = parsed != null && parsed >= 0 && parsed <= 255;
      if (!_isValidRgb) return;
      final components = [_red, _green, _blue];
      components[channel] = parsed!;
      _color = Color.fromARGB(255, components[0], components[1], components[2]);
      _isValidHex = true;
      final hex = _colorHex(_color).substring(1);
      _hexController.value = TextEditingValue(
        text: hex,
        selection: TextSelection.collapsed(offset: hex.length),
      );
      for (var index = 0; index < _rgbControllers.length; index++) {
        if (index == channel) continue;
        final text = '${components[index]}';
        _rgbControllers[index].value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    });
  }

  void _setRgbControllerValues() {
    final values = [_red, _green, _blue];
    for (var index = 0; index < values.length; index++) {
      final text = '${values[index]}';
      _rgbControllers[index].value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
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
            if (widget.allowRgbEntry) ...[
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(isTurkish ? 'Kaydırıcılar' : 'Sliders'),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(isTurkish ? 'RGB kodu' : 'RGB values'),
                  ),
                ],
                selected: {_useRgbFields},
                onSelectionChanged: (selection) =>
                    setState(() => _useRgbFields = selection.first),
              ),
              const SizedBox(height: 8),
            ],
            if (widget.allowRgbEntry && _useRgbFields)
              Row(
                children: [
                  _buildRgbField('R', 0),
                  const SizedBox(width: 8),
                  _buildRgbField('G', 1),
                  const SizedBox(width: 8),
                  _buildRgbField('B', 2),
                ],
              )
            else ...[
              _buildChannelSlider(label: 'R', value: _red, channel: 0),
              _buildChannelSlider(label: 'G', value: _green, channel: 1),
              _buildChannelSlider(label: 'B', value: _blue, channel: 2),
            ],
            if (!_isValidRgb)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  isTurkish
                      ? 'RGB değerleri 0 ile 255 arasında olmalı'
                      : 'RGB values must be between 0 and 255',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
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
          onPressed: _isValidHex && _isValidRgb
              ? () => Navigator.pop(context, _color)
              : null,
          child: Text(isTurkish ? 'Uygula' : 'Apply'),
        ),
      ],
    );
  }

  Widget _buildRgbField(String label, int channel) => Expanded(
    child: TextField(
      controller: _rgbControllers[channel],
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      maxLength: 3,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        errorText: _isValidRgb ? null : '0-255',
      ),
      onChanged: (value) => _updateFromRgb(channel, value),
    ),
  );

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
