import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'camera/camera_contract_v1.dart';
import 'camera/lut_presets.dart';
import 'commercial/entitlement_service.dart';
import 'core/components/lumora_components.dart';
import 'core/design/lumora_icons.dart';
import 'core/design/lumora_tokens.dart';
import 'features/camera/mode_selector_sheet.dart';
import 'features/camera/widgets/camera_hud_widgets.dart';
import 'features/filters/filters_screen.dart';
import 'features/home/home_dashboard.dart';
import 'features/premium/premium_screen.dart';
import 'features/splash/splash_screen.dart';
import 'ui/lumora_theme.dart';
import 'ui/widgets/focus_reticle.dart';
import 'ui/widgets/media_sheet.dart';
import 'ui/widgets/pro_wheel.dart';
import 'ui/widgets/settings_screen.dart';
import 'ui/widgets/shutter_button.dart';
import 'ui/widgets/video_player_screen.dart';
import 'ui/widgets/zoom_arc_wheel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  final client = LumoraCameraClient();
  final prefs = await client.getAppPrefs();
  runApp(LumoraApp(cameraClient: client, initialPrefs: prefs));
}

class LumoraApp extends StatelessWidget {
  const LumoraApp({
    super.key,
    this.cameraClient,
    this.initialPrefs = const AppPrefsStatus(),
  });

  final LumoraCameraClient? cameraClient;
  final AppPrefsStatus initialPrefs;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LUMORA',
      debugShowCheckedModeBanner: false,
      theme: buildLumoraTheme(),
      home: LumoraHomePage(
        cameraClient: cameraClient ?? LumoraCameraClient(),
        initialPrefs: initialPrefs,
      ),
    );
  }
}

enum _AppStage { onboarding, home, camera }

enum _CaptureMode { photo, video, pro, portrait, night, macro, slowMo }

class LumoraHomePage extends StatefulWidget {
  const LumoraHomePage({
    super.key,
    required this.cameraClient,
    this.initialPrefs = const AppPrefsStatus(),
  });

  final LumoraCameraClient cameraClient;
  final AppPrefsStatus initialPrefs;

  @override
  State<LumoraHomePage> createState() => _LumoraHomePageState();
}

class _LumoraHomePageState extends State<LumoraHomePage> {
  PlatformInfo? _platformInfo;
  PermissionStatus? _permissions;
  DeviceCapabilityReport? _report;
  PreviewSession? _preview;
  CameraCapability? _selectedCamera;
  String? _error;
  bool _loading = false;
  late _AppStage _stage;
  late AppPrefsStatus _appPrefs;
  LumoraCameraMode? _pendingModeAfterInit;
  bool _showProWheel = false;
  bool _mockPreviewActive = false;
  _CaptureMode _mode = _CaptureMode.photo;
  bool _isRecording = false;
  bool _recordingBusy = false;

  /// True while the system holds the camera and the engine waits to reopen it.
  bool _cameraLost = false;
  bool _showGrid = true;
  bool _captureRaw = false;
  bool _torchOn = false;

  int _selectedVideoBitrate = 16000000;
  int _selectedVideoFps = 30;
  VideoResolution _videoResolution = VideoResolution.fullHd;
  bool _videoUseHevc = false;
  bool _isRecordingPaused = false;
  bool _videoMuted = false;
  bool _proVideoEnabled = false;
  int _selectedLutIndex = 0;
  double _lutIntensity = 1.0;
  int _timerSeconds = 0;
  int _countdownRemaining = 0;
  bool _cleanHudMode = false;
  Timer? _countdownTimer;
  Timer? _recordingTicker;

  double? _isoValue;
  double _shutterNs = 16666666;
  double _focusValue = 0.0;
  double _wbKelvin = 5500.0;
  double _zoom = 1.0;

  Offset? _focusReticleNormalized;
  bool _showFocusReticle = false;
  Timer? _focusReticleTimer;
  String? _statusBanner;
  Timer? _statusBannerTimer;

  bool _focusPeaking = false;
  bool _zebras = false;
  bool _falseColor = false;
  bool _showHistogram = false;
  bool _showLevel = false;
  bool _aeLocked = false;
  bool _stabilization = false;
  bool _hdrEnabled = false;
  double _beautyLevel = 0.0;
  bool _showZoomArc = false;
  double _evValue = 0.0;
  int _frameGuideIndex = 0; // 0: FULL, 1: 16:9, 2: 2.39:1, 3: 4:3
  final ValueNotifier<double> _rollNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<List<double>> _histogramNotifier =
      ValueNotifier<List<double>>(const []);
  final ValueNotifier<double> _audioLevelNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<double> _zoomNotifier = ValueNotifier<double>(1.0);
  final ValueNotifier<int> _recordingSecondsNotifier = ValueNotifier<int>(0);

  ThermalTelemetry _thermal = const ThermalTelemetry(
    level: 'nominal',
    isThrottlingRecommended: false,
  );
  StreamSubscription<ThermalTelemetry>? _telemetrySub;

  final EntitlementService _entitlements = EntitlementService();
  final List<SessionMediaItem> _sessionMedia = [];

  @override
  void initState() {
    super.initState();
    _appPrefs = widget.initialPrefs;
    _stage =
        _appPrefs.onboardingSeen ? _AppStage.home : _AppStage.onboarding;
    unawaited(_loadSavedSessionMedia());
    _telemetrySub = widget.cameraClient.telemetryStream.listen(
      (t) {
        if (!mounted) return;
        _rollNotifier.value = t.rollDeg;
        if (t.histogram != null) {
          _histogramNotifier.value = t.histogram!;
        }
        if (t.audioLevel != null) {
          _audioLevelNotifier.value = t.audioLevel!;
        }
        if (t.cameraState != null) _onCameraState(t.cameraState!);
        if (t.level != _thermal.level ||
            t.isThrottlingRecommended != _thermal.isThrottlingRecommended) {
          setState(() => _thermal = t);
        }
      },
      onError: (_) {},
    );
  }

  void _onCameraState(String state) {
    final lost = state == 'lost';
    if (lost == _cameraLost) return;
    setState(() => _cameraLost = lost);
    // The engine already closed the file; stopping collects and saves it.
    if (lost && _isRecording) unawaited(_toggleRecording());
  }

  Future<void> _loadSavedSessionMedia() async {
    final entries = await widget.cameraClient.listSessionMedia();
    if (!mounted || entries.isEmpty) return;
    final loaded = entries
        .map(
          (e) => SessionMediaItem(
            path: (e['path'] as String?) ?? '',
            originalPath: e['originalPath'] as String?,
            title: (e['title'] as String?) ?? 'PHOTO',
            isVideo: (e['isVideo'] as bool?) ?? false,
            thumbnailPath: e['thumbnailPath'] as String?,
          ),
        )
        .where((item) => item.path.isNotEmpty)
        .toList();
    if (loaded.isEmpty) return;
    setState(() {
      final existingPaths = _sessionMedia.map((m) => m.path).toSet();
      for (final item in loaded) {
        if (!existingPaths.contains(item.path)) {
          _sessionMedia.add(item);
        }
      }
    });
  }

  void _completeOnboarding() {
    HapticFeedback.selectionClick();
    unawaited(widget.cameraClient.setOnboardingSeen(seen: true));
    setState(() => _stage = _AppStage.home);
  }

  void _openCameraFromHome({
    LumoraCameraMode? initialMode,
    int timerSeconds = 0,
  }) {
    HapticFeedback.selectionClick();
    setState(() {
      _stage = _AppStage.camera;
      _pendingModeAfterInit = initialMode;
      _timerSeconds = timerSeconds;
    });
    _initializeCamera();
  }

  Future<void> _confirmExitApp() async {
    HapticFeedback.selectionClick();
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: LumoraColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: LumoraColors.hairline),
        ),
        title: const Row(
          children: [
            Icon(
              Icons.power_settings_new_rounded,
              color: LumoraColors.gold,
              size: 22,
            ),
            SizedBox(width: 10),
            Text(
              'Exit LUMORA?',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: LumoraColors.textPrimary,
              ),
            ),
          ],
        ),
        content: const Text(
          'Are you sure you want to close the app?',
          style: TextStyle(
            fontSize: 13.5,
            color: LumoraColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Stay',
              style: TextStyle(color: LumoraColors.textSecondary),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: LumoraColors.gold,
              foregroundColor: LumoraColors.obsidian,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              'Exit',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (shouldExit == true) {
      SystemNavigator.pop();
    }
  }

  Future<void> _returnToHome() async {
    if (_isRecording) {
      _showToast('Stop recording before leaving camera.');
      return;
    }
    HapticFeedback.selectionClick();
    await widget.cameraClient.stopPreview();
    final prefs = await widget.cameraClient.getAppPrefs();
    if (!mounted) return;
    setState(() {
      _preview = null;
      _appPrefs = prefs;
      _stage = _AppStage.home;
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _recordingTicker?.cancel();
    _focusReticleTimer?.cancel();
    _statusBannerTimer?.cancel();
    _telemetrySub?.cancel();
    _rollNotifier.dispose();
    _histogramNotifier.dispose();
    _audioLevelNotifier.dispose();
    _zoomNotifier.dispose();
    _recordingSecondsNotifier.dispose();
    widget.cameraClient.stopPreview();
    super.dispose();
  }

  Future<void> _initializeCamera() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final perms = await widget.cameraClient.requestPermissions();
      final info = await widget.cameraClient.getPlatformInfo();
      final report = await widget.cameraClient.probeCapabilities();
      if (!mounted) return;
      final defaultCam = report.cameras.isNotEmpty
          ? report.cameras.firstWhere(
              (c) => c.facing == 'back',
              orElse: () => report.cameras.first,
            )
          : null;
      setState(() {
        _permissions = perms;
        _platformInfo = info;
        _report = report;
        _selectedCamera = defaultCam;
        _isoValue = defaultCam?.isoRange?[0].toDouble();
        _clampVideoSettings(defaultCam);
        _loading = false;
      });
      if (perms.allGranted && defaultCam != null) {
        await _startPreviewFor(defaultCam);
        final pending = _pendingModeAfterInit;
        _pendingModeAfterInit = null;
        if (pending != null && mounted) {
          await _applyCaptureMode(pending);
        }
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '${e.code}: ${e.message ?? 'Platform error'}';
        _loading = false;
      });
    } on MissingPluginException catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            'Native camera bridge unavailable on this platform: ${e.message}';
        _loading = false;
      });
    }
  }

  Future<void> _startPreviewFor(CameraCapability cam) async {
    try {
      final session = await widget.cameraClient.startPreview(
        cameraId: cam.cameraId,
      );
      if (!mounted) return;
      setState(() {
        _preview = session;
        _cameraLost = false;
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _error = '${e.code}: ${e.message ?? 'Preview error'}');
    } on MissingPluginException catch (e) {
      if (!mounted) return;
      setState(
        () => _error =
            'Native camera bridge unavailable. Please rebuild & reinstall the app (${e.message}).',
      );
    }
  }

  Future<void> _togglePreview() async {
    final cam = _selectedCamera;
    if (cam == null) return;
    if (_preview != null) {
      await widget.cameraClient.stopPreview();
      if (!mounted) return;
      setState(() => _preview = null);
    } else {
      await _startPreviewFor(cam);
    }
  }

  Future<void> _switchCamera() async {
    final cameras = _report?.cameras ?? const [];
    if (cameras.length < 2 || _selectedCamera == null) return;
    HapticFeedback.selectionClick();
    final idx = cameras.indexWhere(
      (c) => c.cameraId == _selectedCamera!.cameraId,
    );
    final nextCam = cameras[(idx + 1) % cameras.length];
    final wasPreviewing = _preview != null;
    if (wasPreviewing) {
      await widget.cameraClient.stopPreview();
    }
    if (!mounted) return;
    setState(() {
      _selectedCamera = nextCam;
      _preview = null;
      _torchOn = false;
      _zoom = 1.0;
      _isoValue = nextCam.isoRange?[0].toDouble();
      _clampVideoSettings(nextCam);
    });
    if (wasPreviewing) {
      await _startPreviewFor(nextCam);
    }
  }

  Future<void> _toggleTorch() async {
    if (!(_selectedCamera?.flashSupported ?? false)) return;
    HapticFeedback.selectionClick();
    final next = !_torchOn;
    await widget.cameraClient.setFlashMode(next ? 'torch' : 'off');
    if (!mounted) return;
    setState(() => _torchOn = next);
  }

  double _maxHardwareZoom() {
    return (_selectedCamera?.maxZoom ?? 8.0).clamp(1.0, 50.0);
  }

  List<double> _buildZoomStops(double maxZoom) {
    final stops = <double>[1.0];
    if (maxZoom >= 2.0) stops.add(2.0);
    if (maxZoom >= 5.0) stops.add(5.0);
    if (maxZoom >= 10.0) stops.add(10.0);
    if (maxZoom >= 20.0) {
      stops.add(maxZoom.roundToDouble());
    } else if (maxZoom > stops.last + 0.5) {
      stops.add(double.parse(maxZoom.toStringAsFixed(1)));
    }
    return stops;
  }

  Future<void> _setZoomLevel(double zoom) async {
    HapticFeedback.selectionClick();
    final clamped = zoom.clamp(1.0, _maxHardwareZoom());
    _zoomNotifier.value = clamped;
    await widget.cameraClient.setZoom(clamped);
    if (!mounted) return;
    setState(() => _zoom = clamped);
  }

  void _onArcZoomChanged(double zoom) {
    final clamped = zoom.clamp(1.0, _maxHardwareZoom());
    _zoom = clamped;
    _zoomNotifier.value = clamped;
    widget.cameraClient.setZoom(clamped);
  }

  Future<void> _syncAssists() async {
    await widget.cameraClient.setAssists(
      focusPeaking: _focusPeaking,
      zebras: _zebras,
      falseColor: _falseColor,
      histogram: _showHistogram,
    );
  }

  Future<void> _toggleFocusPeaking() async {
    HapticFeedback.selectionClick();
    setState(() => _focusPeaking = !_focusPeaking);
    await _syncAssists();
  }

  Future<void> _toggleZebras() async {
    HapticFeedback.selectionClick();
    setState(() => _zebras = !_zebras);
    await _syncAssists();
  }

  Future<void> _toggleFalseColor() async {
    HapticFeedback.selectionClick();
    setState(() => _falseColor = !_falseColor);
    await _syncAssists();
  }

  Future<void> _toggleHistogram() async {
    HapticFeedback.selectionClick();
    setState(() => _showHistogram = !_showHistogram);
    await _syncAssists();
  }

  Future<void> _cycleBeautyLevel() async {
    HapticFeedback.selectionClick();
    final next = _beautyLevel == 0.0
        ? 0.35
        : (_beautyLevel < 0.6
            ? 0.65
            : (_beautyLevel < 0.9 ? 1.0 : 0.0));
    setState(() => _beautyLevel = next);
    await widget.cameraClient.setBeautyLevel(next);
    _showToast(
      next == 0.0
          ? 'Beauty OFF'
          : 'Beauty ${(next * 100).round()}% (Skin-Aware GPU)',
    );
  }

  Future<void> _toggleStabilization() async {
    HapticFeedback.selectionClick();
    final next = !_stabilization;
    setState(() => _stabilization = next);
    await widget.cameraClient.setStabilization(next);
  }

  void _toggleLevel() {
    HapticFeedback.selectionClick();
    setState(() => _showLevel = !_showLevel);
  }

  Future<void> _toggleAeLock() async {
    HapticFeedback.selectionClick();
    final next = !_aeLocked;
    setState(() => _aeLocked = next);
    await widget.cameraClient.setExposureLock(next);
  }

  Future<void> _cycleFrameGuide() async {
    HapticFeedback.selectionClick();
    final next = (_frameGuideIndex + 1) % 4;
    setState(() => _frameGuideIndex = next);
    final aspect = switch (next) {
      1 => 9.0 / 16.0,
      2 => 1.0 / 2.39,
      3 => 3.0 / 4.0,
      _ => 0.0,
    };
    await widget.cameraClient.setFrameAspect(aspect);
  }

  Future<void> _applyCaptureMode(LumoraCameraMode m) async {
    final prev = _mode;
    final next = switch (m) {
      LumoraCameraMode.video => _CaptureMode.video,
      LumoraCameraMode.pro => _CaptureMode.pro,
      LumoraCameraMode.portrait => _CaptureMode.portrait,
      LumoraCameraMode.night => _CaptureMode.night,
      LumoraCameraMode.macro => _CaptureMode.macro,
      LumoraCameraMode.slowMo => _CaptureMode.slowMo,
      _ => _CaptureMode.photo,
    };
    setState(() {
      _mode = next;
      _showProWheel = next == _CaptureMode.pro ||
          ((next == _CaptureMode.video || next == _CaptureMode.slowMo) &&
              _proVideoEnabled);
    });

    await widget.cameraClient.setPortraitBokeh(next == _CaptureMode.portrait);
    if (next == _CaptureMode.night) {
      await widget.cameraClient.setExposureEv(1.0);
      _showToast('Night Mode: Low-light + C++17 Denoise');
    } else if (prev == _CaptureMode.night) {
      await widget.cameraClient.setExposureEv(0.0);
    }

    if (next == _CaptureMode.macro) {
      final minFocus = _selectedCamera?.minimumFocusDistanceDiopters ?? 0.0;
      if (minFocus > 0) {
        await widget.cameraClient.setManualControls(
          focusDistanceDiopters: minFocus * 0.85,
        );
        _showToast('Macro Close-Focus locked');
      }
    } else if (prev == _CaptureMode.macro) {
      await widget.cameraClient.setManualControls(resetAll: true);
    }

    if (next == _CaptureMode.slowMo) {
      _showToast('Slow Motion: 60fps High-Speed Video');
    } else if (next == _CaptureMode.portrait) {
      _showToast('Portrait Bokeh: Tap subject to focus');
    }
  }

  Future<void> _selectLut(int index) async {
    HapticFeedback.selectionClick();
    final preset = lumoraLutPresets[index];
    setState(() {
      _selectedLutIndex = index;
      _lutIntensity = preset.cubeText == null ? 0.0 : 1.0;
    });
    await widget.cameraClient.setLut(
      cubeText: preset.cubeText,
      intensity: _lutIntensity,
    );
  }

  void _cycleTimer() {
    HapticFeedback.selectionClick();
    setState(() {
      _timerSeconds = _timerSeconds == 0 ? 3 : (_timerSeconds == 3 ? 10 : 0);
    });
  }

  Future<void> _onShutterPressed() async {
    if (_mode == _CaptureMode.video || _mode == _CaptureMode.slowMo) {
      await _toggleRecording();
      return;
    }
    if (_timerSeconds == 0) {
      await _capturePhoto();
      return;
    }
    _countdownTimer?.cancel();
    setState(() => _countdownRemaining = _timerSeconds);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_countdownRemaining <= 1) {
        timer.cancel();
        setState(() => _countdownRemaining = 0);
        _capturePhoto();
      } else {
        setState(() => _countdownRemaining -= 1);
      }
    });
  }

  Future<void> _capturePhoto() async {
    final useRaw = _captureRaw && (_selectedCamera?.supportsRaw ?? false);
    final useNightBurst = _mode == _CaptureMode.night && !useRaw;
    final useHdrBurst = _hdrEnabled && !useRaw && !useNightBurst &&
        (_mode == _CaptureMode.photo || _mode == _CaptureMode.pro);
    try {
      final CapturedPhoto photo;
      if (useNightBurst) {
        photo = await widget.cameraClient.captureBurst(mode: 'night', count: 3);
      } else if (useHdrBurst) {
        photo = await widget.cameraClient.captureBurst(mode: 'hdr', count: 3);
      } else {
        photo = await widget.cameraClient.capturePhoto(captureRaw: useRaw);
      }
      if (!mounted) return;
      final label = useNightBurst
          ? 'NIGHT'
          : (useHdrBurst
              ? 'HDR'
              : (photo.rawPath != null
                  ? 'RAW+JPG'
                  : (useRaw ? 'RAW DNG' : 'PHOTO')));
      final item = SessionMediaItem(
        path: photo.originalPath,
        originalPath: photo.rawPath ?? photo.originalPath,
        title: '$label (${photo.width}x${photo.height})',
        isVideo: false,
      );
      setState(() => _sessionMedia.insert(0, item));
      if (!photo.originalPath.endsWith('.dng')) {
        unawaited(
          widget.cameraClient
              .saveToGallery(path: photo.originalPath, isVideo: false)
              .catchError((_) => ''),
        );
      }
      _showToast(
        'Saved ${useRaw ? 'RAW DNG' : 'Photo'} to Gallery (${photo.width}x${photo.height})',
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      _showToast('Capture failed: ${e.message}');
    }
  }

  Future<SessionMediaItem?> _enhanceWithRecipe(
    String originalPath,
    ImageEditRecipe recipe,
    String? cubeText,
  ) async {
    try {
      final processed = await widget.cameraClient.processPhoto(
        originalPath: originalPath,
        recipe: recipe,
        cubeText: cubeText,
      );
      if (!mounted) return null;
      final item = SessionMediaItem(
        path: processed.processedPath,
        originalPath: processed.originalPath,
        title: 'ENHANCED (${processed.width}x${processed.height})',
        isVideo: false,
        histogram: processed.histogram,
      );
      setState(() => _sessionMedia.insert(0, item));
      _showToast('Enhanced copy saved with sidecar recipe.');
      return item;
    } on PlatformException catch (e) {
      if (!mounted) return null;
      _showToast('Enhance failed: ${e.message}');
      return null;
    }
  }

  VideoRecordingConfig _resolveVideoConfig(CameraCapability? cam) {
    final hot = _thermal.isThrottlingRecommended;
    if (_mode == _CaptureMode.slowMo) {
      return VideoRecordingConfig(
        fps: 60,
        bitrate: 24000000,
        muted: _videoMuted,
        useHevc: _useHevcFor(cam, VideoResolution.fullHd, 60),
      );
    }
    final resolution =
        hot ? VideoResolution.fullHd : _activeVideoResolution(cam);
    final rates = cam?.videoFrameRates(resolution) ?? const [30];
    final fps = hot
        ? rates.first
        : (rates.contains(_selectedVideoFps) ? _selectedVideoFps : rates.last);
    if (hot) {
      _showToast('Phone is hot: recording 1080p $fps fps to protect it');
    }
    return VideoRecordingConfig(
      width: resolution.width,
      height: resolution.height,
      fps: fps,
      bitrate: hot ? 8000000 : _selectedVideoBitrate,
      muted: _videoMuted,
      useHevc: _useHevcFor(cam, resolution, fps),
    );
  }

  /// The chosen resolution, or 1080p where this camera or mode cannot record it.
  VideoResolution _activeVideoResolution(CameraCapability? cam) =>
      _mode != _CaptureMode.slowMo &&
              (cam?.videoResolutions.contains(_videoResolution) ?? false)
          ? _videoResolution
          : VideoResolution.fullHd;

  List<int> _videoBitrateOptions(CameraCapability? cam) {
    final max = cam?.maxVideoBitrate(_activeVideoResolution(cam));
    const options = [16000000, 28000000, 50000000];
    final allowed = options.where((b) => max == null || b <= max).toList();
    return allowed.isEmpty ? [max!] : allowed;
  }

  /// HEVC when chosen, or when it is the only codec that can handle the format.
  bool _useHevcFor(CameraCapability? cam, VideoResolution resolution, int fps) {
    if (cam == null) return false;
    final hevc = cam.supportsVideo(resolution, fps, codecHevc: true);
    final avc = cam.supportsVideo(resolution, fps, codecHevc: false);
    return hevc && (_videoUseHevc || !avc);
  }

  /// Keeps frame rate and bitrate valid after the camera or resolution changes.
  void _clampVideoSettings(CameraCapability? cam) {
    final rates =
        cam?.videoFrameRates(_activeVideoResolution(cam)) ?? const [30];
    if (!rates.contains(_selectedVideoFps)) {
      _selectedVideoFps = rates.contains(30) ? 30 : rates.last;
    }
    final maxBitrate = _videoBitrateOptions(cam).last;
    if (_selectedVideoBitrate > maxBitrate) _selectedVideoBitrate = maxBitrate;
  }

  Future<void> _toggleRecording() async {
    if (_recordingBusy) return;
    _recordingBusy = true;
    try {
      if (_isRecording) {
        _recordingTicker?.cancel();
        final video = await widget.cameraClient.stopRecording();
        if (!mounted) return;
        final item = SessionMediaItem(
          path: video.path,
          title: 'VIDEO (${video.durationMs} ms)',
          isVideo: true,
          thumbnailPath: video.thumbnailPath,
        );
        setState(() {
          _isRecording = false;
          _isRecordingPaused = false;
          _sessionMedia.insert(0, item);
        });
        _recordingSecondsNotifier.value = 0;
        if (video.path.isNotEmpty) {
          unawaited(
            widget.cameraClient
                .saveToGallery(path: video.path, isVideo: true)
                .catchError((_) => ''),
          );
        }
        final spec = video.specLabel;
        _showToast(
          spec == null
              ? 'Video saved to Gallery (${video.durationMs} ms)'
              : 'Saved to Gallery: $spec',
        );
      } else {
        final config = _resolveVideoConfig(_selectedCamera);
        await widget.cameraClient.startRecording(config: config);
        if (!mounted) return;
        setState(() {
          _isRecording = true;
          _isRecordingPaused = false;
        });
        _recordingSecondsNotifier.value = 0;
        _recordingTicker = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted || _isRecordingPaused) return;
          _recordingSecondsNotifier.value += 1;
        });
      }
    } on PlatformException catch (e) {
      _recordingTicker?.cancel();
      if (!mounted) return;
      _recordingSecondsNotifier.value = 0;
      setState(() {
        _isRecording = false;
        _isRecordingPaused = false;
      });
      _showToast('Recording error: ${e.message}');
    } finally {
      _recordingBusy = false;
    }
    // The camera can disappear while the start request is still in flight.
    if (mounted && _cameraLost && _isRecording) await _toggleRecording();
  }

  Future<void> _togglePauseRecording() async {
    if (!_isRecording) return;
    HapticFeedback.selectionClick();
    final next = !_isRecordingPaused;
    if (next) {
      await widget.cameraClient.pauseRecording();
    } else {
      await widget.cameraClient.resumeRecording();
    }
    if (!mounted) return;
    setState(() => _isRecordingPaused = next);
  }

  void _cycleVideoResolution(CameraCapability? cam) {
    if (_isRecording || cam == null || _mode == _CaptureMode.slowMo) return;
    final options = cam.videoResolutions;
    if (options.length < 2) {
      _showToast('This camera records up to 1080p');
      return;
    }
    HapticFeedback.selectionClick();
    final idx = options.indexOf(_activeVideoResolution(cam));
    final next = options[(idx + 1) % options.length];
    setState(() {
      _videoResolution = next;
      // Larger frames need more data to stay clean; the user can still lower it.
      final recommended = switch (next) {
        VideoResolution.ultraHd => 50000000,
        VideoResolution.quadHd => 28000000,
        VideoResolution.fullHd => 16000000,
      };
      if (_selectedVideoBitrate < recommended) {
        _selectedVideoBitrate = recommended;
      }
      _clampVideoSettings(cam);
    });
    _showToast('Resolution: ${next.label}');
  }

  void _toggleVideoCodec(CameraCapability? cam) {
    if (_isRecording || cam == null) return;
    final resolution = _activeVideoResolution(cam);
    final fps = _mode == _CaptureMode.slowMo ? 60 : _selectedVideoFps;
    final target = !_useHevcFor(cam, resolution, fps);
    if (!cam.supportsVideo(resolution, fps, codecHevc: target)) {
      _showToast(
        '${target ? 'HEVC' : 'H.264'} unavailable at this resolution and FPS',
      );
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _videoUseHevc = target);
    _showToast(_videoUseHevc ? 'Codec: HEVC (H.265)' : 'Codec: H.264 (AVC)');
  }

  void _cycleVideoFps(CameraCapability? cam) {
    if (_isRecording || _mode == _CaptureMode.slowMo) return;
    HapticFeedback.selectionClick();
    final options =
        cam?.videoFrameRates(_activeVideoResolution(cam)) ?? const [30];
    final idx = options.indexOf(_selectedVideoFps);
    final next = options[(idx + 1) % options.length];
    setState(() => _selectedVideoFps = next);
    _showToast('Video: $next FPS');
  }

  void _cycleVideoBitrate(CameraCapability? cam) {
    if (_isRecording) return;
    HapticFeedback.selectionClick();
    final options = _videoBitrateOptions(cam);
    final idx = options.indexOf(_selectedVideoBitrate);
    final next = options[(idx + 1) % options.length];
    setState(() => _selectedVideoBitrate = next);
    final label = switch (next) {
      50000000 => '50 Mbps Pro',
      28000000 => '28 Mbps High',
      16000000 => '16 Mbps Standard',
      _ => '${next ~/ 1000000} Mbps',
    };
    _showToast('Bitrate: $label');
  }

  Future<void> _toggleVideoMute() async {
    HapticFeedback.selectionClick();
    final next = !_videoMuted;
    setState(() => _videoMuted = next);
    if (_isRecording) {
      await widget.cameraClient.setRecordingMuted(next);
    }
    _showToast(next ? 'Mic muted' : 'Mic active');
  }

  void _toggleProVideo() {
    HapticFeedback.selectionClick();
    setState(() {
      _proVideoEnabled = !_proVideoEnabled;
      _showProWheel = _proVideoEnabled;
    });
  }

  Widget _buildProVideoHud(CameraCapability? cam) {
    final activeFps = _mode == _CaptureMode.slowMo ? 60 : _selectedVideoFps;
    final bitrateMbps = _selectedVideoBitrate ~/ 1000000;
    final resolution = _activeVideoResolution(cam);
    final canChangeResolution = (cam?.videoResolutions.length ?? 1) > 1;
    final codecLabel = _useHevcFor(cam, resolution, activeFps)
        ? 'HEVC'
        : 'H.264';
    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isRecording) ...[
                LumoraVideoHudPill(
                  icon: _isRecordingPaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  label: _isRecordingPaused ? 'RESUME' : 'PAUSE',
                  active: _isRecordingPaused,
                  onTap: _togglePauseRecording,
                ),
                const SizedBox(width: 6),
              ],
              LumoraVideoHudPill(
                icon: Icons.aspect_ratio_rounded,
                label: resolution.label,
                active: resolution != VideoResolution.fullHd,
                locked: _isRecording ||
                    !canChangeResolution ||
                    _mode == _CaptureMode.slowMo,
                onTap: () => _cycleVideoResolution(cam),
              ),
              const SizedBox(width: 6),
              LumoraVideoHudPill(
                icon: Icons.speed_rounded,
                label: '${activeFps}FPS',
                active: activeFps != 30,
                locked: _isRecording || _mode == _CaptureMode.slowMo,
                onTap: () => _cycleVideoFps(cam),
              ),
              const SizedBox(width: 6),
              LumoraVideoHudPill(
                icon: Icons.high_quality_rounded,
                label: '${bitrateMbps}M',
                active: bitrateMbps > 16,
                locked: _isRecording,
                onTap: () => _cycleVideoBitrate(cam),
              ),
              const SizedBox(width: 6),
              LumoraVideoHudPill(
                icon: Icons.movie_creation_outlined,
                label: codecLabel,
                active: codecLabel == 'HEVC',
                locked: _isRecording || !(cam?.supportsHevc ?? false),
                onTap: () => _toggleVideoCodec(cam),
              ),
              const SizedBox(width: 6),
              LumoraVideoHudPill(
                icon: _videoMuted
                    ? Icons.mic_off_rounded
                    : Icons.mic_rounded,
                label: _videoMuted ? 'MUTE' : 'MIC',
                active: !_videoMuted,
                danger: _videoMuted,
                onTap: _toggleVideoMute,
              ),
              const SizedBox(width: 6),
              LumoraVideoHudPill(
                icon: Icons.video_stable_rounded,
                label: 'STAB',
                active: _stabilization,
                onTap: _toggleStabilization,
              ),
              const SizedBox(width: 6),
              LumoraVideoHudPill(
                icon: Icons.tune_rounded,
                label: 'PRO',
                active: _proVideoEnabled && _showProWheel,
                onTap: _toggleProVideo,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveMediaToGallery(SessionMediaItem item) async {
    try {
      await widget.cameraClient.saveToGallery(
        path: item.path,
        isVideo: item.isVideo,
      );
      if (!mounted) return;
      _showToast('Saved to device Gallery.');
    } on PlatformException catch (e) {
      if (!mounted) return;
      _showToast('Save failed: ${e.message}');
    }
  }

  Future<void> _exportCompatibilityReport() async {
    if (_platformInfo == null || _report == null) return;
    final json = CompatibilityReportExporter.toPrettyJson(
      platformInfo: _platformInfo!,
      report: _report!,
    );
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    _showToast('Device compatibility JSON copied to clipboard.');
  }

  void _showToast(String message) {
    _statusBannerTimer?.cancel();
    setState(() => _statusBanner = message);
    _statusBannerTimer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      setState(() => _statusBanner = null);
    });
  }

  void _onProWheelChanged({
    double? ev,
    double? iso,
    double? shutterNs,
    double? wbKelvin,
    double? focusDiopters,
  }) {
    if (ev != null) {
      _evValue = ev;
      widget.cameraClient.setExposureEv(ev);
      return;
    }
    if (iso != null) _isoValue = iso;
    if (shutterNs != null) _shutterNs = shutterNs;
    if (wbKelvin != null) _wbKelvin = wbKelvin;
    if (focusDiopters != null) _focusValue = focusDiopters;
    widget.cameraClient.setManualControls(
      iso: iso?.round(),
      exposureTimeNs: shutterNs?.round(),
      focusDistanceDiopters: focusDiopters,
      wbKelvin: wbKelvin,
    );
  }

  void _openSettings() {
    final cam = _selectedCamera;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LumoraSettingsScreen(
          gridEnabled: _showGrid,
          focusPeakingEnabled: _focusPeaking,
          zebrasEnabled: _zebras,
          levelEnabled: _showLevel,
          captureRaw: _captureRaw,
          supportsRaw: cam?.supportsRaw ?? false,
          supports60Fps:
              cam?.supports60FpsVideo ?? false,
          selectedFps: _selectedVideoFps,
          selectedBitrate: _selectedVideoBitrate,
          entitlements: _entitlements,
          platformInfo: _platformInfo,
          report: _report,
          onGridChanged: (v) => setState(() => _showGrid = v),
          onFocusPeakingChanged: (v) {
            setState(() => _focusPeaking = v);
            widget.cameraClient.setAssists(
              focusPeaking: v,
              zebras: _zebras,
            );
          },
          onZebrasChanged: (v) {
            setState(() => _zebras = v);
            widget.cameraClient.setAssists(
              focusPeaking: _focusPeaking,
              zebras: v,
            );
          },
          onLevelChanged: (v) => setState(() => _showLevel = v),
          onRawChanged: (v) => setState(() => _captureRaw = v),
          onVideoPresetChanged: (fps, bitrate) => setState(() {
            _selectedVideoFps = fps;
            _selectedVideoBitrate = bitrate;
            _clampVideoSettings(cam);
          }),
          onEntitlementChanged: (tier) =>
              setState(() => _entitlements.setTier(tier)),
          onExportReport: _exportCompatibilityReport,
        ),
      ),
    );
  }

  String _formatShutterShort(double ns) {
    if (ns <= 0) return 'AUTO';
    final sec = ns / 1e9;
    if (sec >= 1.0) return '${sec.toStringAsFixed(1)}s';
    final denom = (1.0 / sec).round().clamp(1, 8000);
    return '1/$denom';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: _buildStageRoot(context),
    );
  }

  Widget _buildStageRoot(BuildContext context) {
    if (_stage == _AppStage.onboarding) {
      return PopScope(
        key: const ValueKey('stage_onboarding'),
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmExitApp();
        },
        child: Scaffold(
          backgroundColor: LumoraColors.obsidian,
          body: LumoraSplashView(onEnterCamera: _completeOnboarding),
        ),
      );
    }
    if (_stage == _AppStage.home) {
      final photoCount = _sessionMedia.where((m) => !m.isVideo).length;
      final videoCount = _sessionMedia.where((m) => m.isVideo).length;
      return PopScope(
        key: const ValueKey('stage_home'),
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmExitApp();
        },
        child: LumoraHomeDashboard(
        isPro: _entitlements.currentTier == LumoraTier.proStudio,
        storageTotalBytes: _appPrefs.storageTotalBytes,
        storageUsedBytes: _appPrefs.storageUsedBytes,
        photoCount: photoCount,
        videoCount: videoCount,
        sessionMedia: _sessionMedia,
        selectedLutIndex: _selectedLutIndex,
        onSelectLutAndOpen: (idx) {
          _selectLut(idx);
          _openCameraFromHome();
        },
        onOpenCamera: () => _openCameraFromHome(),
        onOpenMode: (mode) => _openCameraFromHome(initialMode: mode),
        onOpenTimerCamera: () => _openCameraFromHome(timerSeconds: 3),
        onOpenGallery: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LumoraGalleryScreen(
              items: _sessionMedia,
              onSaveToGallery: _saveMediaToGallery,
              onEnhanceWithRecipe: _enhanceWithRecipe,
              onPlayVideo: (item) => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LumoraVideoPlayerScreen(
                    cameraClient: widget.cameraClient,
                    videoPath: item.path,
                    title: item.title,
                    onSaveToGallery: () => _saveMediaToGallery(item),
                  ),
                ),
              ),
            ),
          ),
        ),
        onOpenFilters: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LumoraFiltersScreen(
              initialPresetIndex: _selectedLutIndex,
              initialIntensity: _lutIntensity,
              onApplyPreset: (idx, intensity) {
                setState(() {
                  _selectedLutIndex = idx;
                  _lutIntensity = intensity;
                });
                _selectLut(idx);
                _openCameraFromHome();
              },
            ),
          ),
        ),
        onOpenSettings: _openSettings,
        onOpenPremium: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LumoraPremiumScreen(
              entitlements: _entitlements,
              onTierChanged: (tier) =>
                  setState(() => _entitlements.setTier(tier)),
            ),
          ),
        ),
        onOpenModeSheet: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LumoraModeSelectorScreen(
              activeMode: LumoraCameraMode.photo,
              supportsMacro:
                  (_selectedCamera?.minimumFocusDistanceDiopters ?? 0.0) > 0.0,
              supportsSlowMo: _selectedCamera?.supports60FpsVideo ??
                  false,
              onSelectMode: (m) => _openCameraFromHome(initialMode: m),
            ),
          ),
        ),
      ),
      );
    }

    return PopScope(
      key: const ValueKey('stage_camera'),
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _returnToHome();
        }
      },
      child: Scaffold(
        backgroundColor: LumoraColors.obsidian,
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          child: _error != null
                ? Center(
                    child: Container(
                      margin: const EdgeInsets.all(24),
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: LumoraColors.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: LumoraColors.hairline),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.videocam_off_outlined,
                            color: LumoraColors.textSecondary,
                            size: 40,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: const TextStyle(
                              fontSize: 13,
                              color: LumoraColors.textSecondary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 18),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: LumoraColors.accentBlue,
                              foregroundColor: LumoraColors.textPrimary,
                            ),
                            onPressed: _initializeCamera,
                            child: const Text('Retry'),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _error = null;
                                _mockPreviewActive = true;
                                _selectedCamera ??= const CameraCapability(
                                  cameraId: 'mock_0',
                                  facing: 'back',
                                  hardwareLevel: 'level_3',
                                  supportsManualSensor: true,
                                  supportsManualPostProcessing: true,
                                  supportsRaw: true,
                                  supportsLogicalMultiCamera: false,
                                  flashSupported: true,
                                  isoRange: [50, 3200],
                                  exposureTimeRangeNs: [1000000, 66666666],
                                  minimumFocusDistanceDiopters: 10.0,
                                  targetFpsRanges: [
                                    [30, 30],
                                    [60, 60],
                                  ],
                                );
                                _preview = const PreviewSession(
                                  textureId: -1,
                                  width: 1080,
                                  height: 1920,
                                );
                              });
                            },
                            child: const Text('Open UI Prototype Preview'),
                          ),
                        ],
                      ),
                    ),
                  )
                : Column(
                    children: [
                      _buildTopHudBar(),
                      if (_permissions != null && !_permissions!.allGranted)
                        _buildPermissionBanner(),
                      Expanded(child: _buildViewfinderStage()),
                      _buildBottomControlDeck(),
                    ],
                  ),
        ),
      ),
      ),
    );
  }

  Widget _buildTopHudBar() {
    final cam = _selectedCamera;
    final isPro = _entitlements.currentTier == LumoraTier.proStudio;
    final thermalColor = _thermal.isThrottlingRecommended
        ? LumoraColors.crimson
        : LumoraColors.emerald;

    const compactConstraints = BoxConstraints.tightFor(width: 30, height: 32);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Row(
        children: [
          IconButton(
            constraints: compactConstraints,
            padding: EdgeInsets.zero,
            onPressed: _isRecording ? null : _returnToHome,
            icon: const Icon(
              LumoraIcons.back,
              size: 17,
              color: LumoraColors.textPrimary,
            ),
            tooltip: 'Home',
          ),
          const Text(
            'LUMORA',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
              color: LumoraColors.textPrimary,
            ),
          ),
          const SizedBox(width: 5),
          GestureDetector(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => LumoraPremiumScreen(
                  entitlements: _entitlements,
                  onTierChanged: (tier) =>
                      setState(() => _entitlements.setTier(tier)),
                ),
              ),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color:
                    isPro ? LumoraColors.goldSoft : LumoraColors.surfaceElevated,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isPro ? LumoraColors.gold : LumoraColors.hairline,
                ),
              ),
              child: Text(
                isPro ? 'PRO' : 'FREE',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: isPro ? LumoraColors.gold : LumoraColors.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: thermalColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (cam != null && cam.flashSupported)
                      IconButton(
                        constraints: compactConstraints,
                        padding: EdgeInsets.zero,
                        onPressed: _toggleTorch,
                        icon: Icon(
                          _torchOn
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                          color: _torchOn
                              ? LumoraColors.gold
                              : LumoraColors.textPrimary,
                          size: 19,
                        ),
                        tooltip: 'Toggle Torch',
                      ),
                    IconButton(
                      constraints: compactConstraints,
                      padding: EdgeInsets.zero,
                      onPressed: _preview == null ? null : _cycleTimer,
                      icon: Badge(
                        isLabelVisible: _timerSeconds > 0,
                        label: Text('${_timerSeconds}s'),
                        backgroundColor: LumoraColors.gold,
                        textColor: LumoraColors.obsidian,
                        child: const Icon(LumoraIcons.timer, size: 19),
                      ),
                      tooltip: 'Self-Timer',
                    ),
                    if (cam != null)
                      IconButton(
                        constraints: compactConstraints,
                        padding: EdgeInsets.zero,
                        onPressed: _preview == null
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _showProWheel = !_showProWheel;
                                  if (_mode == _CaptureMode.video ||
                                      _mode == _CaptureMode.slowMo) {
                                    _proVideoEnabled = _showProWheel;
                                  }
                                });
                              },
                        icon: Icon(
                          Icons.tune_rounded,
                          size: 19,
                          color: _showProWheel
                              ? LumoraColors.gold
                              : LumoraColors.textPrimary,
                        ),
                        tooltip: 'Pro Controls',
                      ),
                    IconButton(
                      constraints: compactConstraints,
                      padding: EdgeInsets.zero,
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _cleanHudMode = !_cleanHudMode);
                      },
                      icon: Icon(
                        _cleanHudMode
                            ? LumoraIcons.cleanHudOff
                            : LumoraIcons.cleanHud,
                        size: 19,
                        color: _cleanHudMode
                            ? LumoraColors.gold
                            : LumoraColors.textPrimary,
                      ),
                      tooltip: 'Clean HUD',
                    ),
                    IconButton(
                      constraints: compactConstraints,
                      padding: EdgeInsets.zero,
                      onPressed: _openSettings,
                      icon: const Icon(LumoraIcons.settings, size: 19),
                      tooltip: 'Settings',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionBanner() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: LumoraColors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: LumoraColors.gold),
      ),
      child: Row(
        children: [
          const Icon(Icons.videocam_off, color: LumoraColors.gold, size: 20),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Camera & Microphone access required.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: _initializeCamera,
            child: const Text('Grant'),
          ),
        ],
      ),
    );
  }

  Widget _buildViewfinderStage() {
    final cam = _selectedCamera;
    if (_loading || (_preview == null && cam == null)) {
      return const ColoredBox(
        color: Color(0xFF06080D),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.camera_outlined,
                color: LumoraColors.gold,
                size: 38,
              ),
              SizedBox(height: 12),
              Text(
                'INITIALIZING OPTICS',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.2,
                  color: LumoraColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (cam == null) {
      return const Center(child: Text('No camera hardware detected.'));
    }

    return ColoredBox(
      color: Colors.black,
      child: _preview == null
          ? Center(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: LumoraColors.accentBlue,
                  foregroundColor: LumoraColors.textPrimary,
                ),
                onPressed: _togglePreview,
                icon: const Icon(Icons.videocam_rounded),
                label: Text('Start Preview (${cam.facing.toUpperCase()})'),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final viewW = constraints.maxWidth;
                final viewH = constraints.maxHeight;
                final previewW = _preview!.width.toDouble();
                final previewH = _preview!.height.toDouble();
                final scale = (viewW / previewW) > (viewH / previewH)
                    ? (viewW / previewW)
                    : (viewH / previewH);
                final scaledW = previewW * scale;
                final scaledH = previewH * scale;
                final cropX = (scaledW - viewW) / 2.0;
                final cropY = (scaledH - viewH) / 2.0;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (details) {
                        HapticFeedback.selectionClick();
                        final tapX = details.localPosition.dx;
                        final tapY = details.localPosition.dy;
                        final sensorX =
                            ((tapX + cropX) / scaledW).clamp(0.0, 1.0);
                        final sensorY =
                            ((tapY + cropY) / scaledH).clamp(0.0, 1.0);
                        widget.cameraClient.setFocusPoint(
                          x: sensorX,
                          y: sensorY,
                        );
                        _focusReticleTimer?.cancel();
                        setState(() {
                          _focusReticleNormalized = Offset(
                            (tapX / viewW).clamp(0.0, 1.0),
                            (tapY / viewH).clamp(0.0, 1.0),
                          );
                          _showFocusReticle = true;
                        });
                        _focusReticleTimer = Timer(
                          const Duration(milliseconds: 1200),
                          () {
                            if (!mounted) return;
                            setState(() => _showFocusReticle = false);
                          },
                        );
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_mockPreviewActive)
                            Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xFF1A2236),
                                    Color(0xFF0D111A),
                                  ],
                                ),
                              ),
                              child: const Center(
                                child: Text(
                                  'LUMORA UI PROTOTYPE PREVIEW',
                                  style: TextStyle(
                                    fontSize: 12,
                                    letterSpacing: 2.0,
                                    color: LumoraColors.textSecondary,
                                  ),
                                ),
                              ),
                            )
                          else
                            ClipRect(
                              child: FittedBox(
                                fit: BoxFit.cover,
                                child: SizedBox(
                                  width: previewW,
                                  height: previewH,
                                  child: RepaintBoundary(
                                    child: Texture(
                                      textureId: _preview!.textureId,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_cameraLost && _preview != null)
                            const ColoredBox(
                              color: Colors.black54,
                              child: Center(
                                child: Text(
                                  'Reconnecting camera…',
                                  style: TextStyle(
                                    color: LumoraColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          if (_frameGuideIndex != 0)
                            IgnorePointer(
                              child: CustomPaint(
                                painter: LumoraFrameGuidePainter(
                                  guideIndex: _frameGuideIndex,
                                ),
                              ),
                            ),
                          if (_showGrid)
                            const IgnorePointer(
                              child: CustomPaint(
                                painter: LumoraRuleOfThirdsPainter(),
                              ),
                            ),
                          if (_showLevel)
                            IgnorePointer(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: LumoraHorizonLevelPainter(
                                    rollListenable: _rollNotifier,
                                  ),
                                ),
                              ),
                            ),
                          if (_focusReticleNormalized != null)
                            Positioned(
                              left: _focusReticleNormalized!.dx * viewW - 28,
                              top: _focusReticleNormalized!.dy * viewH - 28,
                              child: IgnorePointer(
                                child: FocusReticle(
                                  visible: _showFocusReticle,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Pro Assists Strip (Focus Peaking, Zebras, Horizon Level, AE Lock, Frame Guides)
                    Positioned(
                      top: 10,
                      left: 12,
                      right: 12,
                      child: AnimatedOpacity(
                        duration: LumoraTokens.durationNormal,
                        curve: LumoraTokens.curveStandard,
                        opacity: _cleanHudMode ? 0.0 : 1.0,
                        child: IgnorePointer(
                          ignoring: _cleanHudMode,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Center(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: LumoraGlassPanel(
                                    color: LumoraTokens.glassDark,
                                    borderColor: LumoraTokens.glassBorder,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 4,
                                    ),
                                    radius: 18,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                LumoraAssistPill(
                                  label: 'PEAK',
                                  active: _focusPeaking,
                                  onTap: _toggleFocusPeaking,
                                ),
                                const SizedBox(width: 4),
                                LumoraAssistPill(
                                  label: 'ZEBRA',
                                  active: _zebras,
                                  onTap: _toggleZebras,
                                ),
                                const SizedBox(width: 4),
                                LumoraAssistPill(
                                  label: 'FALSE',
                                  active: _falseColor,
                                  onTap: _toggleFalseColor,
                                ),
                                const SizedBox(width: 4),
                                LumoraAssistPill(
                                  label: 'HIST',
                                  active: _showHistogram,
                                  onTap: _toggleHistogram,
                                ),
                                const SizedBox(width: 4),
                                LumoraAssistPill(
                                  label: 'LEVEL',
                                  active: _showLevel,
                                  onTap: _toggleLevel,
                                ),
                                const SizedBox(width: 4),
                                LumoraAssistPill(
                                  label: 'AE-L',
                                  active: _aeLocked,
                                  onTap: _toggleAeLock,
                                ),
                                const SizedBox(width: 4),
                                LumoraAssistPill(
                                  label: _beautyLevel > 0
                                      ? 'BEAUTY ${(_beautyLevel * 100).round()}%'
                                      : 'BEAUTY',
                                  active: _beautyLevel > 0,
                                  onTap: _cycleBeautyLevel,
                                ),
                                const SizedBox(width: 4),
                                LumoraAssistPill(
                                  label: 'HDR',
                                  active: _hdrEnabled,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _hdrEnabled = !_hdrEnabled);
                                    _showToast(
                                      _hdrEnabled
                                          ? 'HDR 3-Frame Bracketing ON'
                                          : 'HDR OFF',
                                    );
                                  },
                                ),
                                const SizedBox(width: 4),
                                LumoraAssistPill(
                                  label: 'STAB',
                                  active: _stabilization,
                                  onTap: _toggleStabilization,
                                ),
                                const SizedBox(width: 4),
                                LumoraAssistPill(
                                  label: switch (_frameGuideIndex) {
                                    1 => '16:9',
                                    2 => '2.39:1',
                                    3 => '4:3',
                                    _ => 'FULL',
                                  },
                                  active: _frameGuideIndex != 0,
                                  onTap: _cycleFrameGuide,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                              if (_showProWheel && !_isRecording) ...[
                                const SizedBox(height: 6),
                                LumoraGlassPanel(
                                  color: LumoraTokens.glassDark,
                                  borderColor: LumoraTokens.glassBorder,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  radius: 14,
                                  child: Text(
                                    'ISO ${_isoValue?.round() ?? 'AUTO'}  ·  ${_formatShutterShort(_shutterNs)}  ·  ${_wbKelvin.round()}K  ·  EV ${_evValue >= 0 ? '+' : ''}${_evValue.toStringAsFixed(1)}',
                                    style: LumoraTokens.telemetryValue,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_showHistogram)
                      Positioned(
                        top: 52,
                        left: 12,
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: Container(
                              width: 112,
                              height: 48,
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              child: CustomPaint(
                                painter: LumoraLiveHistogramPainter(
                                  binsListenable: _histogramNotifier,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                if (_isRecording)
                  Positioned(
                    top: 52,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: RepaintBoundary(
                        child: LumoraRecordingIndicator(
                          secondsListenable: _recordingSecondsNotifier,
                          specLabel: _videoMuted
                              ? 'MUTED'
                              : (_isRecordingPaused
                                  ? 'PAUSED'
                                  : '${_mode == _CaptureMode.slowMo ? 60 : _selectedVideoFps}fps · ${_selectedVideoBitrate ~/ 1000000}M'),
                          isDangerBadge: _videoMuted,
                          trailing: LumoraAudioVuMeter(
                            levelListenable: _audioLevelNotifier,
                          ),
                        ),
                      ),
                    ),
                  ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _statusBanner != null
                      ? Align(
                          key: ValueKey<String>(_statusBanner!),
                          alignment: Alignment.topCenter,
                          child: IgnorePointer(
                            child: Container(
                              margin: const EdgeInsets.only(top: 12),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: LumoraColors.gold),
                              ),
                              child: Text(
                                _statusBanner!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: LumoraColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: _countdownRemaining > 0
                      ? Center(
                          key: ValueKey<int>(_countdownRemaining),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 28,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(color: LumoraColors.gold),
                            ),
                            child: Text(
                              '$_countdownRemaining',
                              style: const TextStyle(
                                fontSize: 52,
                                fontWeight: FontWeight.w700,
                                color: LumoraColors.gold,
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                Positioned(
                  bottom: 12,
                  left: 0,
                  right: 0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_mode == _CaptureMode.video ||
                          _mode == _CaptureMode.slowMo)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _buildProVideoHud(cam),
                        ),
                      if (_showZoomArc)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: LumoraZoomArcWheel(
                            zoom: _zoom,
                            maxZoom: _maxHardwareZoom(),
                            onZoomChanged: _onArcZoomChanged,
                          ),
                        ),
                      Center(
                        child: LumoraGlassPanel(
                          color: LumoraTokens.glassDark,
                          borderColor: LumoraTokens.glassBorder,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          radius: 20,
                          child: ValueListenableBuilder<double>(
                            valueListenable: _zoomNotifier,
                            builder: (context, activeZoom, _) {
                              final stops = _buildZoomStops(_maxHardwareZoom());
                              return Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final z in stops)
                                    GestureDetector(
                                      onTap: () => _setZoomLevel(z),
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 160),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: (activeZoom - z).abs() < 0.15
                                              ? LumoraColors.gold
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        child: Text(
                                          '${z.toInt()}x',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: (activeZoom - z).abs() < 0.15
                                                ? LumoraColors.obsidian
                                                : LumoraColors.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  GestureDetector(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(
                                        () => _showZoomArc = !_showZoomArc,
                                      );
                                    },
                                    child: Container(
                                      margin: const EdgeInsets.only(left: 2),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _showZoomArc
                                            ? LumoraColors.gold
                                                .withValues(alpha: 0.22)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(
                                        Icons.straighten_rounded,
                                        size: 14,
                                        color: _showZoomArc
                                            ? LumoraColors.gold
                                            : LumoraColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
              },
            ),
    );
  }

  Widget _buildBottomControlDeck() {
    final cam = _selectedCamera;
    final lastItem = _sessionMedia.isNotEmpty ? _sessionMedia.first : null;
    final lastThumbPath = lastItem == null
        ? null
        : (lastItem.isVideo ? lastItem.thumbnailPath : lastItem.path);
    final lastThumbFile = (lastThumbPath != null &&
            !lastThumbPath.endsWith('.dng'))
        ? File(lastThumbPath)
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      color: LumoraColors.obsidian,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            child: (_showProWheel && cam != null)
                ? LumoraProWheel(
                    camera: cam,
                    previewActive: _preview != null,
                    ev: _evValue,
                    iso: _isoValue ?? (cam.isoRange?[0].toDouble() ?? 100),
                    shutterNs: _shutterNs,
                    wbKelvin: _wbKelvin,
                    focusDiopters: _focusValue,
                    onChanged: _onProWheelChanged,
                    onResetAuto: () {
                      HapticFeedback.selectionClick();
                      widget.cameraClient.setManualControls(resetAll: true);
                    },
                  )
                : const SizedBox(width: double.infinity),
          ),
          if (_entitlements.isFeatureEnabled(LumoraFeature.cubeLut3d))
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 30,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: lumoraLutPresets.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, i) {
                        final selected = _selectedLutIndex == i;
                        return GestureDetector(
                          onTap:
                              _preview == null ? null : () => _selectLut(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? LumoraColors.goldSoft
                                  : LumoraColors.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: selected
                                    ? LumoraColors.gold
                                    : LumoraColors.hairline,
                              ),
                            ),
                            child: Text(
                              lumoraLutPresets[i].name,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: selected
                                    ? LumoraColors.gold
                                    : LumoraColors.textSecondary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: const EdgeInsets.all(4),
                  onPressed: _preview == null
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => LumoraFiltersScreen(
                                initialPresetIndex: _selectedLutIndex,
                                initialIntensity: _lutIntensity,
                                onApplyPreset: (idx, intensity) {
                                  setState(() => _lutIntensity = intensity);
                                  _selectLut(idx);
                                },
                              ),
                            ),
                          ),
                  icon: const Icon(LumoraIcons.lut, size: 18),
                  tooltip: 'Cinematic Filters',
                ),
              ],
            ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              LumoraModeTab(
                label: 'Photo',
                selected: _mode == _CaptureMode.photo,
                onTap: _isRecording
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        _applyCaptureMode(LumoraCameraMode.photo);
                      },
              ),
              LumoraModeTab(
                label: 'Video',
                selected: _mode == _CaptureMode.video,
                onTap: _isRecording
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        _applyCaptureMode(LumoraCameraMode.video);
                      },
              ),
              LumoraModeTab(
                label: 'Pro',
                selected: _mode == _CaptureMode.pro,
                onTap: _isRecording
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        _applyCaptureMode(LumoraCameraMode.pro);
                      },
              ),
              LumoraModeTab(
                label: switch (_mode) {
                  _CaptureMode.portrait => 'Portrait',
                  _CaptureMode.night => 'Night',
                  _CaptureMode.macro => 'Macro',
                  _CaptureMode.slowMo => 'Slow-Mo',
                  _ => 'More',
                },
                selected: _mode == _CaptureMode.portrait ||
                    _mode == _CaptureMode.night ||
                    _mode == _CaptureMode.macro ||
                    _mode == _CaptureMode.slowMo,
                onTap: _isRecording
                    ? null
                    : () => showModeSelectorSheet(
                          context,
                          activeMode: switch (_mode) {
                            _CaptureMode.video => LumoraCameraMode.video,
                            _CaptureMode.pro => LumoraCameraMode.pro,
                            _CaptureMode.portrait => LumoraCameraMode.portrait,
                            _CaptureMode.night => LumoraCameraMode.night,
                            _CaptureMode.macro => LumoraCameraMode.macro,
                            _CaptureMode.slowMo => LumoraCameraMode.slowMo,
                            _ => LumoraCameraMode.photo,
                          },
                          supportsMacro:
                              (cam?.minimumFocusDistanceDiopters ?? 0.0) > 0.0,
                          supportsSlowMo: cam?.supports60FpsVideo ??
                              false,
                          onSelectMode: _applyCaptureMode,
                        ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                key: const Key('media_library_button'),
                onTap: () => showLumoraMediaSheet(
                  context,
                  items: _sessionMedia,
                  onSaveToGallery: _saveMediaToGallery,
                  onEnhanceWithRecipe: _enhanceWithRecipe,
                  onPlayVideo: (item) => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LumoraVideoPlayerScreen(
                        cameraClient: widget.cameraClient,
                        videoPath: item.path,
                        title: item.title,
                        onSaveToGallery: () => _saveMediaToGallery(item),
                      ),
                    ),
                  ),
                ),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: LumoraColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: LumoraColors.hairline),
                    image: (lastThumbFile != null && lastThumbFile.existsSync())
                        ? DecorationImage(
                            image: FileImage(lastThumbFile),
                            fit: BoxFit.cover,
                          )
                        : null,
                  ),
                  child: (lastThumbFile != null && lastThumbFile.existsSync())
                      ? null
                      : Icon(
                          (lastItem != null && lastItem.isVideo)
                              ? Icons.videocam_rounded
                              : Icons.photo_library_outlined,
                          color: (lastItem != null && lastItem.isVideo)
                              ? LumoraColors.gold
                              : LumoraColors.textSecondary,
                          size: 22,
                        ),
                ),
              ),
              LumoraShutterButton(
                isVideoMode: _mode == _CaptureMode.video ||
                    _mode == _CaptureMode.slowMo,
                isRecording: _isRecording,
                enabled: _preview != null,
                onTap: _onShutterPressed,
              ),
              IconButton.filledTonal(
                style: IconButton.styleFrom(
                  backgroundColor: LumoraColors.surfaceElevated,
                  foregroundColor: LumoraColors.textPrimary,
                  fixedSize: const Size(48, 48),
                ),
                onPressed: (_isRecording || (_report?.cameras.length ?? 0) < 2)
                    ? null
                    : _switchCamera,
                icon: const Icon(Icons.cameraswitch_rounded, size: 22),
                tooltip: 'Switch Camera',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

