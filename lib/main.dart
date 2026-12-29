import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/design/lumora_icons.dart';
import 'camera/camera_contract_v1.dart';
import 'camera/lut_presets.dart';
import 'commercial/entitlement_service.dart';
import 'core/components/lumora_components.dart';
import 'core/design/lumora_tokens.dart';
import 'features/beauty/beauty_panel.dart';
import 'features/beauty/beauty_settings.dart';
import 'features/beauty/photo_frames.dart';
import 'features/camera/camera_mode.dart';
import 'features/camera/widgets/camera_controls.dart';
import 'features/camera/widgets/camera_hud_widgets.dart';
import 'features/camera/widgets/mode_carousel.dart';
import 'features/gallery/gallery_screen.dart';
import 'features/gallery/session_media.dart';
import 'features/home/home_dashboard.dart';
import 'features/looks/look_widgets.dart';
import 'features/looks/looks_screen.dart';
import 'features/premium/premium_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/splash/splash_screen.dart';
import 'ui/widgets/focus_reticle.dart';
import 'ui/widgets/pro_wheel.dart';
import 'ui/widgets/shutter_button.dart';
import 'ui/widgets/video_player_screen.dart';
import 'ui/widgets/zoom_arc_wheel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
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
      // Camera controls have a fixed place, so very large text is held back a little.
      builder: (context, child) =>
          MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child!),
      home: LumoraHomePage(
        cameraClient: cameraClient ?? LumoraCameraClient(),
        initialPrefs: initialPrefs,
      ),
    );
  }
}

enum _AppStage { onboarding, home, camera }

/// The one group of camera controls that is open.
enum _Panel { none, beauty, looks, video, pro, zoom, tools }

/// Frames offered in the camera, as width / height. Zero is the full picture.
const _frames = [
  ('9:16', 0.0),
  ('3:4', 3 / 4),
  ('1:1', 1.0),
  ('Cine', 1 / 2.39),
];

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
  bool _switching = false;
  int _flips = 0;
  late AppPrefsStatus _appPrefs = widget.initialPrefs;
  late _AppStage _stage = _appPrefs.onboardingSeen
      ? _AppStage.home
      : _AppStage.onboarding;
  LumoraCameraMode _mode = LumoraCameraMode.photo;
  _Panel _panel = _Panel.none;

  /// The mode the camera engine was last set up for.
  LumoraCameraMode _engineMode = LumoraCameraMode.photo;

  bool _isRecording = false;
  bool _recordingBusy = false;
  bool _capturing = false;

  /// The short dark blink that confirms a photo.
  bool _blink = false;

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
  int _selectedLutIndex = 0;
  double _lutIntensity = 1.0;
  int _timerSeconds = 0;
  int _countdownRemaining = 0;
  bool _cleanView = false;
  Timer? _countdownTimer;
  Timer? _recordingTicker;

  double? _isoValue;
  double _shutterNs = 16666666;
  double _focusValue = 0.0;
  double _wbKelvin = 5500.0;

  /// Manual exposure, focus or white balance was changed and not reset yet.
  bool _manualTouched = false;
  int _manualResets = 0;

  /// Where the finger tapped, in viewfinder pixels.
  Offset? _focusTap;
  int _focusTaps = 0;
  bool _showFocusReticle = false;
  Timer? _focusReticleTimer;
  double _zoomAtPinchStart = 1.0;
  bool _pinched = false;
  Offset _dragged = Offset.zero;
  String? _toast;
  Timer? _toastTimer;

  bool _focusPeaking = false;
  bool _zebras = false;
  bool _falseColor = false;
  bool _showHistogram = false;
  bool _showLevel = false;
  bool _aeLocked = false;
  bool _stabilization = false;
  bool _hdrEnabled = false;
  BeautySettings _beauty = const BeautySettings();
  bool _faceVisible = true;
  PhotoFrame _frame = PhotoFrame.none;

  /// The frame each photo was taken with and the photo's shape, so that edits keep it.
  final Map<String, (PhotoFrame, double)> _photoFrames = {};
  int _frameIndex = 0;

  final ValueNotifier<double> _evNotifier = ValueNotifier<double>(0.0);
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
  final ValueNotifier<List<SessionMediaItem>> _media = ValueNotifier(const []);

  /// Full-size looks are drawn one photo at a time to keep memory in check.
  Future<void> _lookQueue = Future.value();

  double get _evValue => _evNotifier.value;
  set _evValue(double ev) => _evNotifier.value = ev;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSavedMedia());
    _telemetrySub = widget.cameraClient.telemetryStream.listen((t) {
      if (!mounted) return;
      _rollNotifier.value = t.rollDeg;
      if (t.histogram != null) _histogramNotifier.value = t.histogram!;
      if (t.audioLevel != null) _audioLevelNotifier.value = t.audioLevel!;
      if (t.cameraState != null) _onCameraState(t.cameraState!);
      final face = t.faceVisible;
      if (face != null && face != _faceVisible) {
        setState(() => _faceVisible = face);
      }
      final wasHot = _thermal.isThrottlingRecommended;
      _thermal = t;
      if (t.isThrottlingRecommended && !wasHot && _stage == _AppStage.camera) {
        _showToast('Your phone is hot. Let it cool down for best quality.');
      }
    }, onError: (_) {});
  }

  void _onCameraState(String state) {
    final lost = state == 'lost';
    if (lost == _cameraLost) return;
    setState(() => _cameraLost = lost);
    // The engine already closed the file; stopping collects and saves it.
    if (lost && _isRecording) unawaited(_toggleRecording());
  }

  Future<void> _loadSavedMedia() async {
    final entries = await widget.cameraClient.listSessionMedia();
    if (!mounted) return;
    final known = _media.value.map((m) => m.path).toSet();
    _media.value = [
      ..._media.value,
      for (final e in entries)
        if (e['path'] case final String path
            when path.isNotEmpty && !known.contains(path))
          SessionMediaItem(
            path: path,
            originalPath: e['originalPath'] as String?,
            title: (e['title'] as String?) ?? 'Photo',
            isVideo: (e['isVideo'] as bool?) ?? false,
            thumbnailPath: e['thumbnailPath'] as String?,
          ),
    ];
  }

  void _addMedia(SessionMediaItem item) =>
      _media.value = [item, ..._media.value];

  void _replaceMedia(SessionMediaItem old, SessionMediaItem next) =>
      _media.value = [
        for (final m in _media.value) m.path == old.path ? next : m,
      ];

  void _completeOnboarding() {
    unawaited(widget.cameraClient.setOnboardingSeen(seen: true));
    setState(() => _stage = _AppStage.home);
  }

  void _openCamera({LumoraCameraMode mode = LumoraCameraMode.photo}) {
    setState(() {
      _stage = _AppStage.camera;
      _mode = mode;
      _panel = _Panel.none;
      _cleanView = false;
    });
    unawaited(_initializeCamera(mode));
  }

  Future<void> _returnToHome() async {
    if (_isRecording) {
      _showToast('Stop recording first');
      return;
    }
    _cancelCountdown();
    setState(() {
      _preview = null;
      _torchOn = false;
      _stage = _AppStage.home;
    });
    await widget.cameraClient.stopPreview();
    final prefs = await widget.cameraClient.getAppPrefs();
    if (mounted) setState(() => _appPrefs = prefs);
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _recordingTicker?.cancel();
    _focusReticleTimer?.cancel();
    _toastTimer?.cancel();
    _telemetrySub?.cancel();
    _evNotifier.dispose();
    _rollNotifier.dispose();
    _histogramNotifier.dispose();
    _audioLevelNotifier.dispose();
    _zoomNotifier.dispose();
    _recordingSecondsNotifier.dispose();
    _media.dispose();
    widget.cameraClient.stopPreview();
    super.dispose();
  }

  Future<void> _initializeCamera(LumoraCameraMode mode) async {
    setState(() => _error = null);
    try {
      final perms = await widget.cameraClient.requestPermissions();
      final info = await widget.cameraClient.getPlatformInfo();
      final report = await widget.cameraClient.probeCapabilities();
      if (!mounted) return;
      final cameras = report.cameras;
      final cam = cameras.isEmpty
          ? null
          : cameras.firstWhere(
              (c) => c.facing == 'back',
              orElse: () => cameras.first,
            );
      setState(() {
        _permissions = perms;
        _platformInfo = info;
        _report = report;
        _selectedCamera = cam;
        _isoValue = cam?.isoRange?[0].toDouble();
        _clampVideoSettings(cam);
      });
      if (!perms.cameraGranted || cam == null || _stage != _AppStage.camera) {
        return;
      }
      await _startPreviewFor(cam);
      if (!mounted || _preview == null) return;
      final supported = _modes.contains(mode);
      await _applyMode(supported ? mode : LumoraCameraMode.photo);
      if (!supported) {
        _showToast('This phone\'s camera does not support ${mode.label}');
      }
      if (_selectedLutIndex != 0) await _sendLook();
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    } on MissingPluginException {
      if (mounted) setState(() => _error = 'This device is not supported yet.');
    }
  }

  Future<void> _startPreviewFor(CameraCapability cam) async {
    try {
      final session = await widget.cameraClient.startPreview(
        cameraId: cam.cameraId,
      );
      if (!mounted) return;
      if (_stage != _AppStage.camera) {
        await widget.cameraClient.stopPreview();
        return;
      }
      setState(() {
        _preview = session;
        _cameraLost = false;
      });
      if (_zoomNotifier.value != 1.0) _setZoom(1.0);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    } on MissingPluginException {
      if (mounted) setState(() => _error = 'This device is not supported yet.');
    }
  }

  Future<void> _switchCamera() async {
    final cameras = _report?.cameras ?? const [];
    if (cameras.length < 2 || _selectedCamera == null || _switching) return;
    final idx = cameras.indexWhere(
      (c) => c.cameraId == _selectedCamera!.cameraId,
    );
    final next = cameras[(idx + 1) % cameras.length];
    setState(() {
      _switching = true;
      _flips++;
      _preview = null;
      _torchOn = false;
      _showFocusReticle = false;
      if (_panel == _Panel.zoom) _panel = _Panel.none;
    });
    try {
      await widget.cameraClient.stopPreview();
      if (!mounted) return;
      setState(() {
        _selectedCamera = next;
        _isoValue = next.isoRange?[0].toDouble();
        _clampVideoSettings(next);
      });
      if (!_modes.contains(_mode)) await _applyMode(LumoraCameraMode.photo);
      await _startPreviewFor(next);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _toggleTorch() async {
    final next = !_torchOn;
    setState(() => _torchOn = next);
    await widget.cameraClient.setFlashMode(next ? 'torch' : 'off');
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

  void _setZoom(double zoom) {
    final clamped = zoom.clamp(1.0, _maxHardwareZoom());
    _zoomNotifier.value = clamped;
    unawaited(widget.cameraClient.setZoom(clamped));
  }

  Future<void> _syncAssists() => widget.cameraClient.setAssists(
    focusPeaking: _focusPeaking,
    zebras: _zebras,
    falseColor: _falseColor,
    histogram: _showHistogram,
  );

  /// Changes one of the viewfinder aids drawn by the camera engine.
  void _setAssist(VoidCallback change) {
    setState(change);
    unawaited(_syncAssists());
  }

  void _setBeauty(BeautySettings next) {
    final neededFace = _beautyNeedsFace;
    setState(() {
      _beauty = next;
      // The engine reports a face once it starts to look for one.
      if (_beautyNeedsFace != neededFace) _faceVisible = !_beautyNeedsFace;
    });
    unawaited(widget.cameraClient.setBeauty(next.toMap()));
  }

  bool get _beautyNeedsFace => _beauty.needsFace;

  void _setFrame(PhotoFrame frame) {
    setState(() => _frame = frame);
    unawaited(_sendFrame());
  }

  Future<void> _sendFrame() async {
    final frame = _frame;
    final preview = _preview;
    final crop = _frames[_frameIndex].$2;
    final aspect = crop != 0
        ? crop
        : preview == null
        ? 9 / 16
        : preview.width / preview.height;
    final png = await frame.toPng(aspect);
    // A newer choice sends its own picture.
    if (!mounted || frame != _frame || crop != _frames[_frameIndex].$2) return;
    await widget.cameraClient.setFrame(png);
  }

  void _toggleStabilization() {
    setState(() => _stabilization = !_stabilization);
    unawaited(widget.cameraClient.setStabilization(_stabilization));
  }

  void _toggleAeLock() {
    setState(() => _aeLocked = !_aeLocked);
    unawaited(widget.cameraClient.setExposureLock(_aeLocked));
  }

  void _cycleFrame() {
    setState(() => _frameIndex = (_frameIndex + 1) % _frames.length);
    unawaited(widget.cameraClient.setFrameAspect(_frames[_frameIndex].$2));
    if (_frame != PhotoFrame.none) unawaited(_sendFrame());
  }

  void _setEv(double ev) {
    if (ev == _evValue) return;
    _evValue = ev;
    unawaited(widget.cameraClient.setExposureEv(ev));
  }

  /// Night starts brighter; every other mode starts neutral.
  double get _baseEv => _mode == LumoraCameraMode.night ? 1.0 : 0.0;

  List<LumoraCameraMode> get _modes {
    final cam = _selectedCamera;
    return [
      for (final mode in LumoraCameraMode.values)
        if (switch (mode) {
          LumoraCameraMode.slowMo => cam?.supports60FpsVideo ?? false,
          LumoraCameraMode.macro =>
            (cam?.minimumFocusDistanceDiopters ?? 0) > 0,
          LumoraCameraMode.pro =>
            cam == null ||
                cam.supportsManualSensor ||
                cam.supportsManualPostProcessing,
          _ => true,
        })
          mode,
    ];
  }

  Future<void> _applyMode(LumoraCameraMode next) async {
    if (_isRecording) return;
    final previous = _engineMode;
    _engineMode = next;
    _cancelCountdown();
    setState(() {
      _mode = next;
      _panel = next == LumoraCameraMode.pro ? _Panel.pro : _Panel.none;
    });
    final client = widget.cameraClient;
    await client.setPortraitBokeh(next == LumoraCameraMode.portrait);
    if (previous != next) {
      _setEv(_baseEv);
      if (_manualTouched || previous == LumoraCameraMode.macro) {
        _manualTouched = false;
        await client.setManualControls(resetAll: true);
      }
    }
    if (next == LumoraCameraMode.macro) {
      final closest = _selectedCamera?.minimumFocusDistanceDiopters ?? 0.0;
      await client.setManualControls(focusDistanceDiopters: closest * 0.85);
    }
    if (!mounted || previous == next) return;
    final hint = switch (next) {
      LumoraCameraMode.slowMo =>
        'Records 60 fps. Slow it down when you play it.',
      LumoraCameraMode.portrait => 'Tap your subject to keep it sharp',
      LumoraCameraMode.night => 'Hold still while the photo is taken',
      LumoraCameraMode.macro => 'Move in close',
      _ => null,
    };
    if (hint != null) _showToast(hint);
  }

  Future<void> _sendLook() => widget.cameraClient.setLut(
    cubeText: lumoraLutPresets[_selectedLutIndex].cubeText,
    intensity: _selectedLutIndex == 0 ? 0.0 : _lutIntensity,
  );

  void _selectLook(int index, {double? strength}) {
    if (index != 0 &&
        !_entitlements.isFeatureEnabled(LumoraFeature.cubeLut3d)) {
      unawaited(_openPremium(context));
      return;
    }
    setState(() {
      _selectedLutIndex = index;
      _lutIntensity = strength ?? _lutIntensity;
    });
    unawaited(_sendLook());
  }

  void _setLookStrength(double strength) {
    setState(() => _lutIntensity = strength);
    unawaited(widget.cameraClient.setLutIntensity(strength));
  }

  void _cycleTimer() => setState(() {
    _timerSeconds = switch (_timerSeconds) {
      0 => 3,
      3 => 10,
      _ => 0,
    };
  });

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    if (_countdownRemaining > 0) setState(() => _countdownRemaining = 0);
  }

  Future<void> _onShutterPressed() async {
    if (_mode.isVideo) {
      await _toggleRecording();
      return;
    }
    if (_countdownRemaining > 0) {
      _cancelCountdown();
      return;
    }
    if (_timerSeconds == 0) {
      await _capturePhoto();
      return;
    }
    setState(() => _countdownRemaining = _timerSeconds);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _countdownRemaining -= 1);
      if (_countdownRemaining > 0) {
        HapticFeedback.selectionClick();
        return;
      }
      timer.cancel();
      unawaited(_capturePhoto());
    });
  }

  Future<void> _capturePhoto() async {
    if (_capturing) return;
    final raw = _captureRaw && (_selectedCamera?.supportsRaw ?? false);
    final night = _mode == LumoraCameraMode.night && !raw;
    final hdr =
        _hdrEnabled &&
        !raw &&
        (_mode == LumoraCameraMode.photo || _mode == LumoraCameraMode.pro);
    final look = _selectedLutIndex;
    final strength = _lutIntensity;
    final frame = _frame;
    setState(() {
      _capturing = true;
      _blink = true;
    });
    Timer(const Duration(milliseconds: 90), () {
      if (mounted) setState(() => _blink = false);
    });
    try {
      final client = widget.cameraClient;
      final photo = night || hdr
          ? await client.captureBurst(mode: night ? 'night' : 'hdr', count: 3)
          : await client.capturePhoto(captureRaw: raw);
      if (!mounted) return;
      final rawPath = photo.rawPath;
      if (rawPath != null && rawPath != photo.originalPath) {
        _addMedia(
          SessionMediaItem(path: rawPath, title: 'RAW', isVideo: false),
        );
      }
      final item = SessionMediaItem(
        path: photo.originalPath,
        originalPath: photo.originalPath,
        title: 'Photo',
        isVideo: false,
      );
      _addMedia(item);
      if (item.isRaw) {
        _showToast('RAW photo kept in LUMORA');
      } else if (look == 0 && frame == PhotoFrame.none) {
        unawaited(_saveToPhone(item));
      } else {
        if (frame != PhotoFrame.none) {
          final known = photo.width > 0 && photo.height > 0;
          _photoFrames[photo.originalPath] = (
            frame,
            known ? photo.width / photo.height : 9 / 16,
          );
        }
        _lookQueue = _lookQueue.then((_) => _bakeLook(item, look, strength));
      }
    } on PlatformException catch (e) {
      if (mounted) _showToast('Could not take the photo: ${e.message}');
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  /// Draws the chosen look into the full-size photo, then saves it. The untouched photo
  /// stays in the app, so the look can still be changed.
  Future<void> _bakeLook(
    SessionMediaItem item,
    int look,
    double strength,
  ) async {
    final recipe = ImageEditRecipe(lutIntensity: strength);
    final saved = await _saveEdit(item, recipe, look);
    if (!saved) {
      await _saveToPhone(item);
      if (mounted) _showToast('Saved without the filter and frame');
    }
  }

  Future<Uint8List?> _framePng(String source, ImageEditRecipe recipe) async {
    final framed = _photoFrames[source];
    if (framed == null) return null;
    final (frame, aspect) = framed;
    return frame.toPng(recipe.rotationQuarterTurns.isOdd ? 1 / aspect : aspect);
  }

  Future<bool> _saveEdit(
    SessionMediaItem item,
    ImageEditRecipe recipe,
    int look,
  ) async {
    final source = editSourceOf(item);
    try {
      final result = await widget.cameraClient.processPhoto(
        originalPath: source,
        recipe: recipe,
        cubeText: lumoraLutPresets[look].cubeText,
        frame: await _framePng(source, recipe),
      );
      if (!mounted) return true;
      final edited = SessionMediaItem(
        path: result.processedPath,
        originalPath: source,
        title: item.title,
        isVideo: false,
        recipe: recipe,
        lookIndex: look,
        version: item.version + 1,
      );
      _replaceMedia(item, edited);
      return await _saveToPhone(edited);
    } on PlatformException {
      return false;
    }
  }

  Future<String?> _previewEdit(
    String source,
    ImageEditRecipe recipe,
    int look,
  ) async {
    try {
      final result = await widget.cameraClient.processPhoto(
        originalPath: source,
        recipe: recipe,
        cubeText: lumoraLutPresets[look].cubeText,
        frame: await _framePng(source, recipe),
      );
      return result.processedPath;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> _saveToPhone(SessionMediaItem item) async {
    try {
      await widget.cameraClient.saveToGallery(
        path: item.path,
        isVideo: item.isVideo,
      );
      return true;
    } on PlatformException {
      return false;
    }
  }

  Future<void> _deleteMedia(SessionMediaItem item) async {
    await widget.cameraClient.deleteMediaFile(item.originalPath ?? item.path);
    if (!mounted) return;
    _media.value = [
      for (final m in _media.value)
        if (m.path != item.path) m,
    ];
  }

  late final MediaActions _mediaActions = MediaActions(
    save: _saveToPhone,
    delete: _deleteMedia,
    playVideo: _playVideo,
    previewEdit: _previewEdit,
    saveEdit: _saveEdit,
  );

  void _playVideo(BuildContext context, SessionMediaItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LumoraVideoPlayerScreen(
          cameraClient: widget.cameraClient,
          videoPath: item.path,
          title: item.title,
          onSaveToGallery: () => _saveToPhone(item),
        ),
      ),
    );
  }

  void _openGallery() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          LumoraGalleryScreen(media: _media, actions: _mediaActions),
    ),
  );

  Future<void> _openPremium(BuildContext context) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => LumoraPremiumScreen(
            entitlements: _entitlements,
            onTierChanged: (tier) {
              setState(() => _entitlements.setTier(tier));
              if (tier == LumoraTier.free && _selectedLutIndex != 0) {
                _selectLook(0);
              }
            },
          ),
        ),
      );

  void _openLooks() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LumoraLooksScreen(
        initialIndex: _selectedLutIndex,
        image: _media.value.where((m) => !m.isVideo).firstOrNull?.image,
        onUse: (index, strength) {
          _selectLook(index, strength: strength);
          if (_selectedLutIndex == index) _openCamera();
        },
      ),
    ),
  );

  VideoRecordingConfig _resolveVideoConfig(CameraCapability? cam) {
    final hot = _thermal.isThrottlingRecommended;
    if (_mode == LumoraCameraMode.slowMo) {
      return VideoRecordingConfig(
        fps: 60,
        bitrate: 24000000,
        muted: _videoMuted,
        useHevc: _useHevcFor(cam, VideoResolution.fullHd, 60),
      );
    }
    final resolution = hot
        ? VideoResolution.fullHd
        : _activeVideoResolution(cam);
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
      _mode != LumoraCameraMode.slowMo &&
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

  Future<bool> _hasMicrophone() async {
    if (_permissions?.microphoneGranted ?? false) return true;
    final perms = await widget.cameraClient.requestPermissions();
    if (!mounted) return false;
    setState(() => _permissions = perms);
    if (!perms.microphoneGranted) {
      _showToast('Allow the microphone to record video');
    }
    return perms.microphoneGranted;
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
          title: 'Video',
          isVideo: true,
          thumbnailPath: video.thumbnailPath,
        );
        setState(() {
          _isRecording = false;
          _isRecordingPaused = false;
        });
        _addMedia(item);
        _recordingSecondsNotifier.value = 0;
        if (video.path.isNotEmpty) {
          unawaited(
            widget.cameraClient
                .saveToGallery(path: video.path, isVideo: true)
                .catchError((_) => ''),
          );
        }
        final spec = video.specLabel;
        _showToast(spec == null ? 'Video saved' : 'Saved in $spec');
      } else {
        if (!await _hasMicrophone()) return;
        final config = _resolveVideoConfig(_selectedCamera);
        await widget.cameraClient.startRecording(config: config);
        if (!mounted) return;
        setState(() {
          _isRecording = true;
          _isRecordingPaused = false;
          _panel = _Panel.none;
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
      _showToast('Could not record: ${e.message}');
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

  void _setVideoResolution(
    CameraCapability cam,
    VideoResolution next,
  ) => setState(() {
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

  int get _activeFps =>
      _mode == LumoraCameraMode.slowMo ? 60 : _selectedVideoFps;

  String get _videoSpec {
    final resolution = _activeVideoResolution(_selectedCamera);
    return '${resolution.label.toLowerCase().replaceAll('4k', '4K')} $_activeFps';
  }

  void _toggleMute() {
    setState(() => _videoMuted = !_videoMuted);
    if (_isRecording) {
      unawaited(widget.cameraClient.setRecordingMuted(_videoMuted));
    }
  }

  Future<void> _exportCompatibilityReport() async {
    if (_platformInfo == null || _report == null) return;
    final json = CompatibilityReportExporter.toPrettyJson(
      platformInfo: _platformInfo!,
      report: _report!,
    );
    await Clipboard.setData(ClipboardData(text: json));
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toast = message);
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _toast = null);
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
    _manualTouched = true;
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
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LumoraSettingsScreen(
          photo: [
            if (_selectedCamera?.supportsRaw ?? false)
              SettingToggle(
                icon: LumoraIcons.fileImage,
                title: 'RAW photos',
                subtitle: 'Keeps every detail for editing on a computer.',
                value: _captureRaw,
                onChanged: (v) => setState(() => _captureRaw = v),
              ),
            SettingToggle(
              icon: LumoraIcons.sunHorizon,
              title: 'HDR',
              subtitle: 'Blends three shots so bright skies keep color.',
              value: _hdrEnabled,
              onChanged: (v) => setState(() => _hdrEnabled = v),
            ),
          ],
          viewfinder: [
            SettingToggle(
              icon: LumoraIcons.gridNine,
              title: 'Grid',
              subtitle: 'Lines that help you place your subject.',
              value: _showGrid,
              onChanged: (v) => setState(() => _showGrid = v),
            ),
            SettingToggle(
              icon: LumoraIcons.ruler,
              title: 'Level',
              subtitle: 'Shows when the phone is straight.',
              value: _showLevel,
              onChanged: (v) => setState(() => _showLevel = v),
            ),
            SettingToggle(
              icon: LumoraIcons.crosshair,
              title: 'Focus peaking',
              subtitle: 'Colors the edges that are sharp.',
              value: _focusPeaking,
              onChanged: (v) => _setAssist(() => _focusPeaking = v),
            ),
            SettingToggle(
              icon: LumoraIcons.columns,
              title: 'Zebra',
              subtitle: 'Stripes over areas that are too bright.',
              value: _zebras,
              onChanged: (v) => _setAssist(() => _zebras = v),
            ),
          ],
          prefs: _appPrefs,
          isPro: () => _entitlements.currentTier == LumoraTier.proStudio,
          onOpenPremium: _openPremium,
          platformInfo: _platformInfo,
          report: _report,
          onExportReport: _exportCompatibilityReport,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: LumoraMotion.slow,
    reverseDuration: LumoraMotion.normal,
    transitionBuilder: (child, animation) =>
        child.key == const ValueKey(_AppStage.camera)
        // The camera opens out of the shutter button.
        ? AnimatedBuilder(
            animation: animation,
            builder: (context, child) => ClipPath(
              clipper: _CircleReveal(
                Curves.easeInOutCubic.transform(animation.value),
              ),
              child: child,
            ),
            child: child,
          )
        : FadeTransition(opacity: animation, child: child),
    child: KeyedSubtree(
      key: ValueKey(_stage),
      child: switch (_stage) {
        _AppStage.onboarding => AnnotatedRegion(
          value: SystemUiOverlayStyle.dark,
          child: LumoraIntroView(onDone: _completeOnboarding),
        ),
        _AppStage.home => AnnotatedRegion(
          value: SystemUiOverlayStyle.dark,
          child: ValueListenableBuilder(
            valueListenable: _media,
            builder: (context, media, _) => LumoraHomeDashboard(
              isPro: _entitlements.currentTier == LumoraTier.proStudio,
              media: media,
              onOpenCamera: _openCamera,
              onOpenMode: (mode) => _openCamera(mode: mode),
              onOpenLook: (index) {
                _selectLook(index, strength: 1);
                if (_selectedLutIndex == index) _openCamera();
              },
              onOpenMedia: (item) => openLumoraMedia(
                context,
                media: _media,
                item: item,
                actions: _mediaActions,
              ),
              onOpenGallery: _openGallery,
              onOpenLooks: _openLooks,
              onOpenSettings: _openSettings,
              onOpenPremium: () => _openPremium(context),
            ),
          ),
        ),
        _AppStage.camera => _buildCamera(),
      },
    ),
  );

  Widget _buildCamera() => Theme(
    data: buildLumoraTheme(brightness: Brightness.dark),
    child: PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_panel != _Panel.none && !_isRecording) {
          setState(() => _panel = _Panel.none);
        } else {
          _returnToHome();
        }
      },
      child: AnnotatedRegion(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: _viewfinderHeight(box.biggest),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: _buildViewfinder(),
                    ),
                  ),
                  Positioned(top: 8, left: 6, right: 6, child: _buildTop()),
                  Positioned(left: 0, right: 0, bottom: 0, child: _buildDeck()),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// The whole picture, unless trimming a sliver keeps the mode names off it.
  double _viewfinderHeight(Size screen) {
    final preview = _preview;
    final ratio = preview == null ? 16 / 9 : preview.height / preview.width;
    final whole = math.min(screen.height, screen.width * ratio);
    final aboveDeck = screen.height - _deckHeight;
    return whole > aboveDeck && whole - aboveDeck < 48 ? aboveDeck : whole;
  }

  /// Mode names and the shutter row.
  static const double _deckHeight = 126;

  Widget _buildViewfinder() {
    final preview = _preview;
    final problem = _cameraProblem();
    return AnimatedSwitcher(
      duration: LumoraMotion.slow,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, child) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0008)
              ..rotateY(_switching ? (1 - animation.value) * math.pi / 2 : 0),
            child: child,
          ),
          child: child,
        ),
      ),
      child: preview != null && problem == null
          ? KeyedSubtree(
              key: ValueKey(preview.textureId),
              child: _buildLivePicture(preview),
            )
          : ColoredBox(
              key: ValueKey(problem == null),
              color: const Color(0xFF151318),
              child: problem ?? const CameraStarting(),
            ),
    );
  }

  /// What to show instead of the picture, or null while all is well.
  Widget? _cameraProblem() {
    if (_error != null) {
      return _CameraMessage(
        icon: LumoraIcons.cameraSlash,
        title: 'The camera did not start',
        message: _error!,
        action: 'Try again',
        onAction: () => _initializeCamera(_mode),
      );
    }
    if (_permissions?.cameraGranted == false) {
      return _CameraMessage(
        icon: LumoraIcons.camera,
        title: 'LUMORA needs your camera',
        message:
            'Allow the camera and microphone to take photos and videos. '
            'If nothing happens, turn them on in your phone\'s settings.',
        action: 'Allow',
        onAction: () => _initializeCamera(_mode),
      );
    }
    if (_report?.cameras.isEmpty ?? false) {
      return const _CameraMessage(
        icon: LumoraIcons.cameraSlash,
        title: 'No camera found',
        message: 'This device does not have a camera LUMORA can use.',
      );
    }
    return null;
  }

  Widget _buildLivePicture(PreviewSession preview) => LayoutBuilder(
    builder: (context, box) {
      final view = box.biggest;
      final frame = _frames[_frameIndex].$2;
      final tap = _focusTap;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _onViewfinderTap(d.localPosition, view, preview),
        onScaleStart: (_) {
          _zoomAtPinchStart = _zoomNotifier.value;
          _pinched = false;
          _dragged = Offset.zero;
        },
        onScaleUpdate: _onViewfinderDrag,
        onScaleEnd: (_) => _onViewfinderDragEnd(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: preview.width.toDouble(),
                height: preview.height.toDouble(),
                child: RepaintBoundary(
                  child: Texture(textureId: preview.textureId),
                ),
              ),
            ),
            IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (frame != 0)
                    CustomPaint(
                      painter: LumoraFrameGuidePainter(aspect: frame),
                    ),
                  AnimatedOpacity(
                    opacity: _showGrid && !_cleanView ? 1 : 0,
                    duration: LumoraMotion.normal,
                    child: const CustomPaint(
                      painter: LumoraRuleOfThirdsPainter(),
                      size: Size.infinite,
                    ),
                  ),
                  if (_showLevel && !_cleanView)
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: LumoraHorizonLevelPainter(
                          rollListenable: _rollNotifier,
                        ),
                      ),
                    ),
                  if (_showHistogram && !_cleanView)
                    Positioned(
                      top: 66,
                      left: 12,
                      child: RepaintBoundary(
                        child: Container(
                          width: 112,
                          height: 48,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: LumoraColors.veil,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: CustomPaint(
                            painter: LumoraLiveHistogramPainter(
                              binsListenable: _histogramNotifier,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (tap != null)
                    Positioned(
                      left: tap.dx - FocusReticle.size / 2,
                      top: tap.dy - FocusReticle.size / 2,
                      child: FocusReticle(
                        key: ValueKey(_focusTaps),
                        visible: _showFocusReticle,
                        exposure: _evNotifier,
                        sunOnLeft: tap.dx > view.width - 90,
                      ),
                    ),
                  AnimatedOpacity(
                    opacity: _blink ? 1 : 0,
                    duration: _blink
                        ? const Duration(milliseconds: 40)
                        : LumoraMotion.normal,
                    child: const ColoredBox(color: Color(0xD9000000)),
                  ),
                  if (_cameraLost)
                    const ColoredBox(
                      color: Color(0xB3000000),
                      child: Center(
                        child: Text(
                          'Reconnecting camera…',
                          style: LumoraText.title,
                        ),
                      ),
                    ),
                  AnimatedSwitcher(
                    duration: LumoraMotion.normal,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween(begin: 1.6, end: 1.0).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: LumoraMotion.enter,
                          ),
                        ),
                        child: child,
                      ),
                    ),
                    child: _countdownRemaining == 0
                        ? const SizedBox.shrink()
                        : Center(
                            key: ValueKey(_countdownRemaining),
                            child: Text(
                              '$_countdownRemaining',
                              style: LumoraText.display.copyWith(
                                fontSize: 132,
                                color: Colors.white,
                                shadows: const [
                                  Shadow(
                                    color: Color(0x66000000),
                                    blurRadius: 24,
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  void _onViewfinderTap(Offset tap, Size view, PreviewSession preview) {
    if (_panel != _Panel.none && _mode != LumoraCameraMode.pro) {
      setState(() => _panel = _Panel.none);
      return;
    }
    HapticFeedback.selectionClick();
    // The picture covers the view, so part of it can lie outside.
    final scale = math.max(
      view.width / preview.width,
      view.height / preview.height,
    );
    final shown = Size(preview.width * scale, preview.height * scale);
    unawaited(
      widget.cameraClient.setFocusPoint(
        x: (tap.dx + (shown.width - view.width) / 2) / shown.width,
        y: (tap.dy + (shown.height - view.height) / 2) / shown.height,
      ),
    );
    if (_mode != LumoraCameraMode.pro) _setEv(_baseEv);
    setState(() {
      _focusTap = tap;
      _focusTaps++;
      _showFocusReticle = true;
    });
    _hideReticleSoon();
  }

  void _hideReticleSoon() {
    _focusReticleTimer?.cancel();
    _focusReticleTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _showFocusReticle = false);
    });
  }

  /// Two fingers zoom. One finger changes the brightness right after a tap.
  void _onViewfinderDrag(ScaleUpdateDetails d) {
    if (d.pointerCount > 1) {
      _pinched = true;
      _setZoom(_zoomAtPinchStart * d.scale);
      return;
    }
    if (_pinched) return;
    _dragged += d.focalPointDelta;
    if (_showFocusReticle && _dragged.dy.abs() > _dragged.dx.abs()) {
      _setEv((_evValue - d.focalPointDelta.dy / 90).clamp(-2.0, 2.0));
      _hideReticleSoon();
    }
  }

  /// A sideways swipe goes to the next mode.
  void _onViewfinderDragEnd() {
    if (_pinched || _isRecording || _capturing) return;
    if (_dragged.dx.abs() < 60 || _dragged.dx.abs() < _dragged.dy.abs() * 1.5) {
      return;
    }
    final modes = _modes;
    final next = modes.indexOf(_mode) + (_dragged.dx < 0 ? 1 : -1);
    if (next < 0 || next >= modes.length) return;
    HapticFeedback.selectionClick();
    unawaited(_applyMode(modes[next]));
  }

  void _togglePanel(_Panel panel) => setState(
    () => _panel = _panel == panel
        ? (_mode == LumoraCameraMode.pro ? _Panel.pro : _Panel.none)
        : panel,
  );

  Widget _buildTop() {
    final ready = _preview != null;
    final cam = _selectedCamera;
    return Column(
      children: [
        AnimatedSwitcher(
          duration: LumoraMotion.normal,
          child: _isRecording
              ? CameraRecordingPill(
                  key: const ValueKey('recording'),
                  seconds: _recordingSecondsNotifier,
                  paused: _isRecordingPaused,
                  spec: _videoSpec,
                  trailing: _videoMuted
                      ? const Icon(
                          LumoraIcons.microphoneSlash,
                          size: 18,
                          color: Colors.white,
                        )
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0x59000000),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(7, 5, 5, 5),
                            child: RepaintBoundary(
                              child: LumoraAudioVuMeter(
                                levelListenable: _audioLevelNotifier,
                              ),
                            ),
                          ),
                        ),
                )
              : _cleanView
              ? Align(
                  key: const ValueKey('clean'),
                  alignment: Alignment.centerRight,
                  child: CameraRoundButton(
                    icon: LumoraIcons.eye,
                    label: 'Show controls',
                    onTap: () => setState(() => _cleanView = false),
                  ),
                )
              : Row(
                  key: const ValueKey('controls'),
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    CameraRoundButton(
                      icon: LumoraIcons.x,
                      label: 'Home',
                      onTap: _returnToHome,
                    ),
                    if (cam?.flashSupported ?? false)
                      CameraRoundButton(
                        icon: _torchOn
                            ? LumoraIcons.lightningFill
                            : LumoraIcons.lightningSlash,
                        label: 'Light',
                        active: _torchOn,
                        onTap: ready ? _toggleTorch : null,
                      ),
                    if (_mode.isVideo)
                      _SpecButton(
                        label: _videoSpec,
                        open: _panel == _Panel.video,
                        onTap: ready ? () => _togglePanel(_Panel.video) : null,
                      )
                    else ...[
                      CameraRoundButton(
                        icon: LumoraIcons.timer,
                        label: 'Self-timer',
                        badge: _timerSeconds == 0 ? null : '${_timerSeconds}s',
                        active: _timerSeconds > 0,
                        onTap: _cycleTimer,
                      ),
                      if (_mode == LumoraCameraMode.photo ||
                          _mode == LumoraCameraMode.pro)
                        CameraRoundButton(
                          icon: LumoraIcons.sunHorizon,
                          label: 'HDR',
                          badge: 'HDR',
                          active: _hdrEnabled,
                          onTap: () =>
                              setState(() => _hdrEnabled = !_hdrEnabled),
                        ),
                    ],
                    CameraRoundButton(
                      icon: LumoraIcons.frameCorners,
                      label: 'Frame',
                      badge: _frames[_frameIndex].$1,
                      active: _frameIndex != 0,
                      onTap: ready ? _cycleFrame : null,
                    ),
                    CameraRoundButton(
                      icon: _panel == _Panel.tools
                          ? LumoraIcons.caretUp
                          : LumoraIcons.squaresFour,
                      label: 'More tools',
                      active: _panel == _Panel.tools,
                      onTap: () => _togglePanel(_Panel.tools),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 10),
        _Unfold(
          fromTop: true,
          child: switch (_panel) {
            _Panel.tools when !_cleanView => _buildTools(),
            _Panel.video when _mode.isVideo && cam != null => _buildVideoPanel(
              cam,
            ),
            _ => null,
          },
        ),
        AnimatedSwitcher(
          duration: LumoraMotion.normal,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, -0.5),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: _toast == null
              ? const SizedBox.shrink()
              : IgnorePointer(
                  key: ValueKey(_toast),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: LumoraColors.veilStrong,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _toast!,
                      textAlign: TextAlign.center,
                      style: LumoraText.label.copyWith(color: Colors.white),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildTools() => CameraTogglePanel(
    toggles: [
      CameraToggle(
        LumoraIcons.gridNine,
        'Grid',
        _showGrid,
        () => setState(() => _showGrid = !_showGrid),
      ),
      CameraToggle(
        LumoraIcons.ruler,
        'Level',
        _showLevel,
        () => setState(() => _showLevel = !_showLevel),
      ),
      CameraToggle(
        LumoraIcons.vibrate,
        'Steady',
        _stabilization,
        _toggleStabilization,
      ),
      CameraToggle(LumoraIcons.lock, 'Lock light', _aeLocked, _toggleAeLock),
      CameraToggle(
        LumoraIcons.crosshair,
        'Peaking',
        _focusPeaking,
        () => _setAssist(() => _focusPeaking = !_focusPeaking),
      ),
      CameraToggle(
        LumoraIcons.columns,
        'Zebra',
        _zebras,
        () => _setAssist(() => _zebras = !_zebras),
      ),
      CameraToggle(
        LumoraIcons.gradient,
        'False color',
        _falseColor,
        () => _setAssist(() => _falseColor = !_falseColor),
      ),
      CameraToggle(
        LumoraIcons.chartBar,
        'Histogram',
        _showHistogram,
        () => _setAssist(() => _showHistogram = !_showHistogram),
      ),
      if (_selectedCamera?.supportsRaw ?? false)
        CameraToggle(
          LumoraIcons.fileImage,
          'RAW',
          _captureRaw,
          () => setState(() => _captureRaw = !_captureRaw),
        ),
      if (_modes.contains(LumoraCameraMode.pro))
        CameraToggle(
          LumoraIcons.slidersHorizontal,
          'Manual',
          false,
          () => setState(() => _panel = _Panel.pro),
        ),
      CameraToggle(
        LumoraIcons.eyeSlash,
        'Clean view',
        false,
        () => setState(() {
          _cleanView = true;
          _panel = _Panel.none;
        }),
      ),
      CameraToggle(LumoraIcons.gearSix, 'Settings', false, _openSettings),
    ],
  );

  Widget _buildVideoPanel(CameraCapability cam) {
    final resolution = _activeVideoResolution(cam);
    final slowMo = _mode == LumoraCameraMode.slowMo;
    final hevc = _useHevcFor(cam, resolution, _activeFps);
    Widget row(String label, Widget control) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: LumoraText.label.copyWith(color: Colors.white),
            ),
          ),
          Expanded(child: control),
        ],
      ),
    );
    return CameraPanel(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 6),
      child: Column(
        children: [
          if (!slowMo) ...[
            row(
              'Size',
              LumoraSegments(
                items: {for (final r in cam.videoResolutions) r: r.label},
                selected: resolution,
                onChanged: (r) => _setVideoResolution(cam, r),
              ),
            ),
            row(
              'Frames',
              LumoraSegments(
                items: {
                  for (final fps in cam.videoFrameRates(resolution))
                    fps: '$fps fps',
                },
                selected: _selectedVideoFps,
                onChanged: (fps) => setState(() => _selectedVideoFps = fps),
              ),
            ),
            row(
              'Quality',
              LumoraSegments(
                items: {
                  for (final b in _videoBitrateOptions(cam))
                    b: '${b ~/ 1000000} Mbps',
                },
                selected: _selectedVideoBitrate,
                onChanged: (b) => setState(() => _selectedVideoBitrate = b),
              ),
            ),
          ],
          row(
            'Format',
            LumoraSegments(
              items: const {false: 'H.264', true: 'HEVC'},
              selected: hevc,
              disabled: {
                for (final codec in const [false, true])
                  if (!cam.supportsVideo(
                    resolution,
                    _activeFps,
                    codecHevc: codec,
                  ))
                    codec,
              },
              onChanged: (v) => setState(() => _videoUseHevc = v),
            ),
          ),
          row(
            'Sound',
            LumoraSegments(
              items: const {false: 'On', true: 'Off'},
              selected: _videoMuted,
              onChanged: (_) => _toggleMute(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeck() {
    final cam = _selectedCamera;
    final ready = _preview != null;
    final idle = !_isRecording && !_cleanView;
    final panel = switch (_panel) {
      _ when !ready || _cleanView => null,
      _Panel.beauty => BeautyPanel(
        key: const ValueKey(_Panel.beauty),
        settings: _beauty,
        onSettings: _setBeauty,
        look: _selectedLutIndex,
        lookStrength: _lutIntensity,
        onLook: _selectLook,
        onLookStrength: _setLookStrength,
        frame: _frame,
        onFrame: _setFrame,
        faceVisible: _faceVisible,
      ),
      _Panel.looks => CameraPanel(
        key: const ValueKey(_Panel.looks),
        padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
        child: Column(
          children: [
            AnimatedSize(
              duration: LumoraMotion.normal,
              curve: LumoraMotion.enter,
              child: _selectedLutIndex == 0
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: LumoraSlider(
                        label: 'Strength',
                        value: _lutIntensity,
                        onChanged: _setLookStrength,
                      ),
                    ),
            ),
            LookStrip(selected: _selectedLutIndex, onSelected: _selectLook),
          ],
        ),
      ),
      _Panel.pro when cam != null && !_isRecording => LumoraProWheel(
        // A new key makes the wheel start again from the reset values.
        key: ValueKey((cam.cameraId, _manualResets)),
        camera: cam,
        previewActive: true,
        ev: _evValue,
        iso: _isoValue ?? (cam.isoRange?[0].toDouble() ?? 100),
        shutterNs: _shutterNs,
        wbKelvin: _wbKelvin,
        focusDiopters: _focusValue,
        onChanged: _onProWheelChanged,
        onResetAuto: () {
          _setEv(0);
          setState(() {
            _manualTouched = false;
            _manualResets++;
            _isoValue = cam.isoRange?[0].toDouble();
            _shutterNs = 16666666;
            _wbKelvin = 5500;
            _focusValue = 0;
          });
          unawaited(widget.cameraClient.setManualControls(resetAll: true));
        },
      ),
      _Panel.zoom => LumoraZoomArcWheel(
        key: const ValueKey(_Panel.zoom),
        zoom: _zoomNotifier.value,
        maxZoom: _maxHardwareZoom(),
        onZoomChanged: _setZoom,
      ),
      _ => null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ready && !_cleanView && (panel == null || _panel == _Panel.zoom))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: CameraZoomBar(
              stops: _buildZoomStops(_maxHardwareZoom()),
              zoom: _zoomNotifier,
              onZoom: _setZoom,
              onFine: () => _togglePanel(_Panel.zoom),
            ),
          ),
        _Unfold(child: panel),
        DecoratedBox(
          // Keeps the names readable where a short screen puts them on the picture.
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x000D0C0F), Color(0x990D0C0F)],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedOpacity(
                opacity: idle ? 1 : 0,
                duration: LumoraMotion.normal,
                child: IgnorePointer(
                  ignoring: !idle || !ready || _capturing,
                  child: ModeCarousel(
                    modes: _modes,
                    selected: _mode,
                    onSelected: _applyMode,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: AnimatedSwitcher(
                  duration: LumoraMotion.normal,
                  child: Row(
                    key: ValueKey(_isRecording),
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: _isRecording
                        ? [
                            const SizedBox(width: 44),
                            CameraDeckButton(
                              icon: _isRecordingPaused
                                  ? LumoraDuotone.play
                                  : LumoraDuotone.pause,
                              label: _isRecordingPaused ? 'Resume' : 'Pause',
                              onTap: _togglePauseRecording,
                            ),
                            _shutter(),
                            CameraDeckButton(
                              icon: _videoMuted
                                  ? LumoraDuotone.microphoneSlash
                                  : LumoraDuotone.microphone,
                              label: _videoMuted ? 'Unmute' : 'Mute',
                              onTap: _toggleMute,
                            ),
                            const SizedBox(width: 44),
                          ]
                        : [
                            _GalleryButton(media: _media, onTap: _openGallery),
                            CameraDeckButton(
                              icon: LumoraDuotone.smiley,
                              label: 'Beauty',
                              active: _beauty.isOn || _frame != PhotoFrame.none,
                              onTap: ready
                                  ? () => _togglePanel(_Panel.beauty)
                                  : null,
                            ),
                            _shutter(),
                            CameraDeckButton(
                              icon: LumoraDuotone.sparkle,
                              label: 'Looks',
                              active: _selectedLutIndex != 0,
                              onTap: ready
                                  ? () => _togglePanel(_Panel.looks)
                                  : null,
                            ),
                            LumoraPress(
                              label: 'Switch camera',
                              onTap:
                                  (_report?.cameras.length ?? 0) < 2 ||
                                      _capturing
                                  ? null
                                  : _switchCamera,
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: const BoxDecoration(
                                  color: LumoraColors.inkHigh,
                                  shape: BoxShape.circle,
                                ),
                                child: AnimatedRotation(
                                  turns: _flips / 2,
                                  duration: LumoraMotion.slow,
                                  curve: LumoraMotion.enter,
                                  child: const Icon(
                                    LumoraIcons.cameraRotate,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                ),
                              ),
                            ),
                          ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _shutter() => LumoraShutterButton(
    isVideoMode: _mode.isVideo,
    isRecording: _isRecording,
    busy: _capturing,
    enabled: _preview != null && !_cameraLost,
    onTap: _onShutterPressed,
  );
}

/// Grows a panel into place and folds it away again.
class _Unfold extends StatelessWidget {
  const _Unfold({required this.child, this.fromTop = false});

  final Widget? child;
  final bool fromTop;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: LumoraMotion.normal,
    curve: LumoraMotion.enter,
    alignment: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
    child: AnimatedSwitcher(
      duration: LumoraMotion.normal,
      reverseDuration: LumoraMotion.quick,
      switchInCurve: LumoraMotion.enter,
      layoutBuilder: (current, previous) => Stack(
        alignment: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
        children: [
          for (final old in previous) Positioned(left: 0, right: 0, child: old),
          ?current,
        ],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: Offset(0, fromTop ? -0.08 : 0.12),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: child == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              key: child!.key,
              padding: const EdgeInsets.only(bottom: 8),
              child: child,
            ),
    ),
  );
}

class _CircleReveal extends CustomClipper<Path> {
  const _CircleReveal(this.progress);

  final double progress;

  @override
  Path getClip(Size size) {
    final center = Offset(size.width / 2, size.height - 70);
    return Path()..addOval(
      Rect.fromCircle(
        center: center,
        radius: 44 + (center.distance - 44) * progress,
      ),
    );
  }

  @override
  bool shouldReclip(_CircleReveal old) => old.progress != progress;
}

class _SpecButton extends StatelessWidget {
  const _SpecButton({
    required this.label,
    required this.open,
    required this.onTap,
  });

  final String label;
  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => LumoraPress(
    onTap: onTap,
    label: 'Video settings',
    child: AnimatedContainer(
      duration: LumoraMotion.normal,
      height: 42,
      padding: const EdgeInsets.only(left: 16, right: 10),
      decoration: BoxDecoration(
        color: open ? Colors.white : LumoraColors.veil,
        borderRadius: BorderRadius.circular(21),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: LumoraText.number.copyWith(
              color: open ? LumoraColors.onPaper : Colors.white,
            ),
          ),
          AnimatedRotation(
            turns: open ? 0.5 : 0,
            duration: LumoraMotion.normal,
            child: Icon(
              LumoraIcons.caretDown,
              size: 20,
              color: open ? LumoraColors.onPaper : Colors.white,
            ),
          ),
        ],
      ),
    ),
  );
}

/// The latest capture. A new one pops in.
class _GalleryButton extends StatelessWidget {
  const _GalleryButton({required this.media, required this.onTap});

  final ValueNotifier<List<SessionMediaItem>> media;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LumoraPress(
    onTap: onTap,
    label: 'Gallery',
    child: SizedBox.square(
      dimension: 48,
      child: ValueListenableBuilder(
        valueListenable: media,
        builder: (context, items, _) => AnimatedSwitcher(
          duration: LumoraMotion.slow,
          transitionBuilder: (child, animation) => ScaleTransition(
            scale: CurvedAnimation(
              parent: animation,
              curve: LumoraMotion.spring,
            ),
            child: child,
          ),
          child: items.isEmpty
              ? const DecoratedBox(
                  decoration: BoxDecoration(
                    color: LumoraColors.inkHigh,
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                  ),
                  child: SizedBox.expand(
                    child: Icon(LumoraIcons.image, color: Colors.white),
                  ),
                )
              : SizedBox.expand(
                  key: ValueKey(items.first.originalPath ?? items.first.path),
                  child: MediaThumb(item: items.first),
                ),
        ),
      ),
    ),
  );
}

class _CameraMessage extends StatelessWidget {
  const _CameraMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: LumoraColors.peach),
          const SizedBox(height: 18),
          Text(title, textAlign: TextAlign.center, style: LumoraText.title),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: LumoraText.body.copyWith(color: LumoraColors.onInkMuted),
          ),
          if (action != null) ...[
            const SizedBox(height: 22),
            LumoraButton(label: action!, onPressed: onAction),
          ],
        ],
      ),
    ),
  );
}
