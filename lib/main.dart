import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'camera/camera_contract_v1.dart';
import 'camera/lut_presets.dart';
import 'commercial/entitlement_service.dart';
import 'features/camera/mode_selector_sheet.dart';
import 'features/filters/filters_screen.dart';
import 'features/premium/premium_screen.dart';
import 'features/splash/splash_screen.dart';
import 'ui/lumora_theme.dart';
import 'ui/widgets/focus_reticle.dart';
import 'ui/widgets/media_sheet.dart';
import 'ui/widgets/pro_wheel.dart';
import 'ui/widgets/settings_screen.dart';
import 'ui/widgets/shutter_button.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  runApp(const LumoraApp());
}

class LumoraApp extends StatelessWidget {
  const LumoraApp({super.key, this.cameraClient});

  final LumoraCameraClient? cameraClient;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LUMORA',
      debugShowCheckedModeBanner: false,
      theme: buildLumoraTheme(),
      home: LumoraHomePage(
        cameraClient: cameraClient ?? LumoraCameraClient(),
      ),
    );
  }
}

enum _CaptureMode { photo, video, pro }

class LumoraHomePage extends StatefulWidget {
  const LumoraHomePage({super.key, required this.cameraClient});

  final LumoraCameraClient cameraClient;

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
  bool _showIntro = true;
  bool _showProWheel = false;
  bool _mockPreviewActive = false;
  _CaptureMode _mode = _CaptureMode.photo;
  bool _isRecording = false;
  bool _showGrid = true;
  bool _captureRaw = false;
  bool _torchOn = false;

  int _selectedVideoBitrate = 16000000;
  int _selectedVideoFps = 30;
  int _selectedLutIndex = 0;
  double _lutIntensity = 1.0;
  int _timerSeconds = 0;
  int _countdownRemaining = 0;
  int _recordingSeconds = 0;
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
  DateTime _lastControlSentAt = DateTime.fromMillisecondsSinceEpoch(0);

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
    _telemetrySub = widget.cameraClient.telemetryStream.listen(
      (t) {
        if (!mounted) return;
        setState(() => _thermal = t);
      },
      onError: (_) {},
    );
  }

  void _enterCameraFromIntro() {
    HapticFeedback.selectionClick();
    setState(() => _showIntro = false);
    _initializeCamera();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _recordingTicker?.cancel();
    _focusReticleTimer?.cancel();
    _statusBannerTimer?.cancel();
    _telemetrySub?.cancel();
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
        _loading = false;
      });
      if (perms.allGranted && defaultCam != null) {
        await _startPreviewFor(defaultCam);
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
      setState(() => _preview = session);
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

  Future<void> _setZoomLevel(double zoom) async {
    HapticFeedback.selectionClick();
    await widget.cameraClient.setZoom(zoom);
    if (!mounted) return;
    setState(() => _zoom = zoom);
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
    if (_mode == _CaptureMode.video) {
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
    try {
      final photo = await widget.cameraClient.capturePhoto(captureRaw: useRaw);
      if (!mounted) return;
      final item = SessionMediaItem(
        path: photo.originalPath,
        title:
            '${useRaw ? 'RAW DNG' : 'PHOTO'} (${photo.width}x${photo.height})',
        isVideo: false,
      );
      setState(() => _sessionMedia.insert(0, item));
      if (!useRaw) {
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

  Future<void> _toggleRecording() async {
    try {
      if (_isRecording) {
        _recordingTicker?.cancel();
        final video = await widget.cameraClient.stopRecording();
        if (!mounted) return;
        final item = SessionMediaItem(
          path: video.path,
          title: 'VIDEO (${video.durationMs} ms)',
          isVideo: true,
        );
        setState(() {
          _isRecording = false;
          _recordingSeconds = 0;
          _sessionMedia.insert(0, item);
        });
        if (video.path.isNotEmpty) {
          unawaited(
            widget.cameraClient
                .saveToGallery(path: video.path, isVideo: true)
                .catchError((_) => ''),
          );
        }
        _showToast('Video saved to Gallery (${video.durationMs} ms)');
      } else {
        final config = VideoRecordingConfig(
          fps: _thermal.isThrottlingRecommended ? 24 : _selectedVideoFps,
          bitrate: _thermal.isThrottlingRecommended
              ? 8000000
              : _selectedVideoBitrate,
        );
        await widget.cameraClient.startRecording(config: config);
        if (!mounted) return;
        setState(() {
          _isRecording = true;
          _recordingSeconds = 0;
        });
        _recordingTicker = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          setState(() => _recordingSeconds += 1);
        });
      }
    } on PlatformException catch (e) {
      _recordingTicker?.cancel();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _recordingSeconds = 0;
      });
      _showToast('Recording error: ${e.message}');
    }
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
    double? iso,
    double? shutterNs,
    double? wbKelvin,
    double? focusDiopters,
  }) {
    setState(() {
      if (iso != null) _isoValue = iso;
      if (shutterNs != null) _shutterNs = shutterNs;
      if (wbKelvin != null) _wbKelvin = wbKelvin;
      if (focusDiopters != null) _focusValue = focusDiopters;
    });
    final now = DateTime.now();
    if (now.difference(_lastControlSentAt).inMilliseconds < 90) {
      return;
    }
    _lastControlSentAt = now;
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
          captureRaw: _captureRaw,
          supportsRaw: cam?.supportsRaw ?? false,
          supports60Fps:
              cam?.targetFpsRanges.any((r) => r[1] >= 60) ?? false,
          selectedFps: _selectedVideoFps,
          selectedBitrate: _selectedVideoBitrate,
          entitlements: _entitlements,
          platformInfo: _platformInfo,
          report: _report,
          onGridChanged: (v) => setState(() => _showGrid = v),
          onRawChanged: (v) => setState(() => _captureRaw = v),
          onVideoPresetChanged: (fps, bitrate) => setState(() {
            _selectedVideoFps = fps;
            _selectedVideoBitrate = bitrate;
          }),
          onEntitlementChanged: (tier) =>
              setState(() => _entitlements.setTier(tier)),
          onExportReport: _exportCompatibilityReport,
        ),
      ),
    );
  }

  String _formatRecordingTime(int seconds) {
    final mins = (seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '00:$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LumoraColors.obsidian,
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: _showIntro
              ? LumoraSplashView(onEnterCamera: _enterCameraFromIntro)
              : _loading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: LumoraColors.gold,
                      ),
                    )
                  : _error != null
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
    );
  }

  Widget _buildTopHudBar() {
    final cam = _selectedCamera;
    final isPro = _entitlements.currentTier == LumoraTier.proStudio;
    final thermalColor = _thermal.isThrottlingRecommended
        ? LumoraColors.crimson
        : LumoraColors.emerald;

    const compactConstraints = BoxConstraints(minWidth: 36, minHeight: 36);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          const Text(
            'LUMORA',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.2,
              color: LumoraColors.textPrimary,
            ),
          ),
          const SizedBox(width: 6),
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
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: isPro ? LumoraColors.gold : LumoraColors.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: thermalColor,
              shape: BoxShape.circle,
            ),
          ),
          const Spacer(),
          if (cam != null && cam.flashSupported)
            IconButton(
              constraints: compactConstraints,
              padding: const EdgeInsets.all(6),
              onPressed: _toggleTorch,
              icon: Icon(
                _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                color: _torchOn ? LumoraColors.gold : LumoraColors.textPrimary,
                size: 20,
              ),
              tooltip: 'Toggle Torch',
            ),
          IconButton(
            constraints: compactConstraints,
            padding: const EdgeInsets.all(6),
            onPressed: _preview == null ? null : _cycleTimer,
            icon: Badge(
              isLabelVisible: _timerSeconds > 0,
              label: Text('${_timerSeconds}s'),
              backgroundColor: LumoraColors.gold,
              textColor: LumoraColors.obsidian,
              child: const Icon(Icons.timer_outlined, size: 20),
            ),
            tooltip: 'Self-Timer',
          ),
          if (cam != null)
            IconButton(
              constraints: compactConstraints,
              padding: const EdgeInsets.all(6),
              onPressed: _preview == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      setState(() => _showProWheel = !_showProWheel);
                    },
              icon: Icon(
                Icons.tune_rounded,
                size: 20,
                color: _showProWheel
                    ? LumoraColors.gold
                    : LumoraColors.textPrimary,
              ),
              tooltip: 'Pro Controls',
            ),
          IconButton(
            constraints: compactConstraints,
            padding: const EdgeInsets.all(6),
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined, size: 20),
            tooltip: 'Settings',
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
    if (cam == null) {
      return const Center(child: Text('No camera hardware detected.'));
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: LumoraColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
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
          : Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: AspectRatio(
                    aspectRatio: _preview!.width / _preview!.height,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (details) {
                            HapticFeedback.selectionClick();
                            final nx = (details.localPosition.dx /
                                    constraints.maxWidth)
                                .clamp(0.0, 1.0);
                            final ny = (details.localPosition.dy /
                                    constraints.maxHeight)
                                .clamp(0.0, 1.0);
                            widget.cameraClient.setFocusPoint(x: nx, y: ny);
                            _focusReticleTimer?.cancel();
                            setState(() {
                              _focusReticleNormalized = Offset(nx, ny);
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
                                Texture(textureId: _preview!.textureId),
                              if (_showGrid)
                                IgnorePointer(
                                  child: CustomPaint(
                                    painter: _RuleOfThirdsPainter(),
                                  ),
                                ),
                              if (_focusReticleNormalized != null)
                                Positioned(
                                  left:
                                      _focusReticleNormalized!.dx *
                                          constraints.maxWidth -
                                      28,
                                  top:
                                      _focusReticleNormalized!.dy *
                                          constraints.maxHeight -
                                      28,
                                  child: IgnorePointer(
                                    child: FocusReticle(
                                      visible: _showFocusReticle,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (_isRecording)
                  Positioned(
                    top: 14,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: LumoraColors.crimson),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.fiber_manual_record,
                              color: LumoraColors.crimson,
                              size: 11,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _formatRecordingTime(_recordingSeconds),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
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
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: LumoraColors.hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final z in const [1.0, 2.0, 3.0])
                            GestureDetector(
                              onTap: () => _setZoomLevel(z),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: (_zoom - z).abs() < 0.1
                                      ? LumoraColors.gold
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  '${z.toInt()}x',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: (_zoom - z).abs() < 0.1
                                        ? LumoraColors.obsidian
                                        : LumoraColors.textPrimary,
                                  ),
                                ),
                              ),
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

  Widget _buildBottomControlDeck() {
    final cam = _selectedCamera;
    final lastItem = _sessionMedia.isNotEmpty ? _sessionMedia.first : null;
    final lastThumbFile = (lastItem != null &&
            !lastItem.isVideo &&
            !lastItem.path.endsWith('.dng'))
        ? File(lastItem.path)
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      color: LumoraColors.obsidian,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_showProWheel && cam != null)
            LumoraProWheel(
              camera: cam,
              previewActive: _preview != null,
              iso: _isoValue ?? (cam.isoRange?[0].toDouble() ?? 100),
              shutterNs: _shutterNs,
              wbKelvin: _wbKelvin,
              focusDiopters: _focusValue,
              onChanged: _onProWheelChanged,
              onResetAuto: () {
                HapticFeedback.selectionClick();
                widget.cameraClient.setManualControls(resetAll: true);
              },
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
                  icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                  tooltip: 'Cinematic Filters',
                ),
              ],
            ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _ModeTab(
                label: 'Photo',
                selected: _mode == _CaptureMode.photo,
                onTap: _isRecording
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() => _mode = _CaptureMode.photo);
                      },
              ),
              _ModeTab(
                label: 'Video',
                selected: _mode == _CaptureMode.video,
                onTap: _isRecording
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() => _mode = _CaptureMode.video);
                      },
              ),
              _ModeTab(
                label: 'Pro',
                selected: _mode == _CaptureMode.pro,
                onTap: _isRecording
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _mode = _CaptureMode.pro;
                          _showProWheel = true;
                        });
                      },
              ),
              _ModeTab(
                label: 'More',
                selected: false,
                onTap: _isRecording
                    ? null
                    : () => showModeSelectorSheet(
                          context,
                          activeMode: _mode == _CaptureMode.video
                              ? LumoraCameraMode.video
                              : (_mode == _CaptureMode.pro
                                  ? LumoraCameraMode.pro
                                  : LumoraCameraMode.photo),
                          onSelectMode: (m) {
                            setState(() {
                              _mode = m == LumoraCameraMode.video
                                  ? _CaptureMode.video
                                  : (m == LumoraCameraMode.pro
                                      ? _CaptureMode.pro
                                      : _CaptureMode.photo);
                            });
                          },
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
                isVideoMode: _mode == _CaptureMode.video,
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

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? LumoraColors.gold : LumoraColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: selected ? 18 : 0,
              height: 2,
              decoration: BoxDecoration(
                color: LumoraColors.gold,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleOfThirdsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..strokeWidth = 0.8;

    for (var i = 1; i <= 2; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
