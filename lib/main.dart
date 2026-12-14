import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'camera/camera_contract_v1.dart';
import 'commercial/entitlement_service.dart';

void main() {
  runApp(const LumoraApp());
}

const String _sampleWarmCinemaCube = '''
TITLE "Lumora Warm Cinema 2x2"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.02 0.01 0.00
0.98 0.04 0.02
0.04 0.94 0.03
1.00 0.96 0.08
0.02 0.04 0.88
0.96 0.08 0.86
0.05 0.90 0.88
1.00 0.95 0.90
''';

class LumoraApp extends StatelessWidget {
  const LumoraApp({super.key, this.cameraClient});

  final LumoraCameraClient? cameraClient;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LUMORA',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE5A93C),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0E0F12),
      ),
      home: LumoraHomePage(
        cameraClient: cameraClient ?? LumoraCameraClient(),
      ),
    );
  }
}

class LumoraHomePage extends StatefulWidget {
  const LumoraHomePage({super.key, required this.cameraClient});

  final LumoraCameraClient cameraClient;

  @override
  State<LumoraHomePage> createState() => _LumoraHomePageState();
}

enum _ProDial { iso, shutter, focus, wb }

class _SessionMediaItem {
  const _SessionMediaItem({
    required this.path,
    required this.title,
    required this.isVideo,
    this.originalPath,
    this.histogram = const [],
  });

  final String path;
  final String title;
  final bool isVideo;
  final String? originalPath;
  final List<double> histogram;
}

class _LumoraHomePageState extends State<LumoraHomePage> {
  PlatformInfo? _platformInfo;
  PermissionStatus? _permissions;
  DeviceCapabilityReport? _report;
  PreviewSession? _preview;
  CameraCapability? _selectedCamera;
  String? _error;
  String? _lastCaptureMessage;
  String? _lastOriginalPhotoPath;
  bool _loading = true;
  bool _isRecording = false;
  bool _showGrid = true;
  bool _captureRaw = false;
  int _tabIndex = 0;

  final EntitlementService _entitlements = EntitlementService();
  final List<_SessionMediaItem> _sessionMedia = [];

  double? _isoValue;
  double _shutterNs = 16666666;
  double _focusValue = 0.0;
  double _wbKelvin = 5500.0;
  _ProDial _activeDial = _ProDial.iso;
  int _selectedVideoBitrate = 16000000;
  int _selectedVideoFps = 30;
  double _lutIntensity = 0.0;
  bool _lutEnabled = false;
  bool _torchOn = false;
  double _zoom = 1.0;
  Offset? _focusReticleNormalized;
  Timer? _focusReticleTimer;
  DateTime _lastControlSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  ThermalTelemetry _thermal = const ThermalTelemetry(
    level: 'nominal',
    isThrottlingRecommended: false,
  );
  StreamSubscription<ThermalTelemetry>? _telemetrySub;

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
    _loadDiagnostics();
  }

  @override
  void dispose() {
    _focusReticleTimer?.cancel();
    _telemetrySub?.cancel();
    widget.cameraClient.stopPreview();
    super.dispose();
  }

  Future<void> _loadDiagnostics() async {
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

  Future<void> _togglePreview() async {
    final cam = _selectedCamera;
    if (cam == null) return;

    try {
      if (_preview != null) {
        await widget.cameraClient.stopPreview();
        if (!mounted) return;
        setState(() => _preview = null);
      } else {
        final session = await widget.cameraClient.startPreview(
          cameraId: cam.cameraId,
        );
        if (!mounted) return;
        setState(() => _preview = session);
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _error = '${e.code}: ${e.message ?? 'Preview error'}');
    }
  }

  Future<void> _switchCamera() async {
    final cameras = _report?.cameras ?? const [];
    if (cameras.length < 2 || _selectedCamera == null) return;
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
      await _togglePreview();
    }
  }

  Future<void> _toggleTorch() async {
    if (!(_selectedCamera?.flashSupported ?? false)) return;
    final next = !_torchOn;
    await widget.cameraClient.setFlashMode(next ? 'torch' : 'off');
    if (!mounted) return;
    setState(() => _torchOn = next);
  }

  Future<void> _cycleZoom() async {
    final nextZoom = _zoom < 1.5 ? 2.0 : (_zoom < 2.5 ? 3.0 : 1.0);
    await widget.cameraClient.setZoom(nextZoom);
    if (!mounted) return;
    setState(() => _zoom = nextZoom);
  }

  Future<void> _toggleLut(bool enabled) async {
    setState(() {
      _lutEnabled = enabled;
      if (enabled && _lutIntensity == 0.0) {
        _lutIntensity = 1.0;
      }
    });
    await widget.cameraClient.setLut(
      cubeText: enabled ? _sampleWarmCinemaCube : null,
      intensity: enabled ? _lutIntensity : 0.0,
    );
  }

  Future<void> _capturePhoto() async {
    final useRaw = _captureRaw && (_selectedCamera?.supportsRaw ?? false);
    try {
      final photo = await widget.cameraClient.capturePhoto(captureRaw: useRaw);
      if (!mounted) return;
      setState(() {
        _lastOriginalPhotoPath = useRaw ? null : photo.originalPath;
        _sessionMedia.insert(
          0,
          _SessionMediaItem(
            path: photo.originalPath,
            title: '${useRaw ? 'RAW DNG' : 'PHOTO'} (${photo.width}x${photo.height})',
            isVideo: false,
          ),
        );
        _lastCaptureMessage =
            'Saved ${useRaw ? 'RAW DNG' : 'original'} (${photo.width}x${photo.height}): ${photo.originalPath}';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _error = '${e.code}: ${e.message ?? 'Capture error'}');
    }
  }

  Future<void> _enhanceLastPhoto() async {
    final originalPath = _lastOriginalPhotoPath;
    if (originalPath == null || originalPath.isEmpty) return;
    try {
      final processed = await widget.cameraClient.processPhoto(
        originalPath: originalPath,
        recipe: ImageEditRecipe(
          contrast: 0.15,
          highlights: -0.25,
          shadows: 0.25,
          skinProtect: 0.75,
          denoiseStrength: 0.35,
          sharpenAmount: 0.25,
          lutIntensity: _lutEnabled ? _lutIntensity : 0.0,
        ),
        cubeText: _lutEnabled ? _sampleWarmCinemaCube : null,
      );
      if (!mounted) return;
      setState(() {
        _sessionMedia.insert(
          0,
          _SessionMediaItem(
            path: processed.processedPath,
            originalPath: processed.originalPath,
            title: 'ENHANCED (${processed.width}x${processed.height})',
            isVideo: false,
            histogram: processed.histogram,
          ),
        );
        _lastCaptureMessage =
            'Enhanced (${processed.width}x${processed.height}): ${processed.processedPath}';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _error = '${e.code}: ${e.message ?? 'Process error'}');
    }
  }

  Future<void> _toggleRecording() async {
    try {
      if (_isRecording) {
        final video = await widget.cameraClient.stopRecording();
        if (!mounted) return;
        setState(() {
          _isRecording = false;
          _sessionMedia.insert(
            0,
            _SessionMediaItem(
              path: video.path,
              title: 'VIDEO (${video.durationMs} ms)',
              isVideo: true,
            ),
          );
          _lastCaptureMessage =
              'Saved video (${video.durationMs} ms): ${video.path}';
        });
      } else {
        final config = VideoRecordingConfig(
          fps: _thermal.isThrottlingRecommended ? 24 : _selectedVideoFps,
          bitrate: _thermal.isThrottlingRecommended
              ? 8000000
              : _selectedVideoBitrate,
        );
        await widget.cameraClient.startRecording(config: config);
        if (!mounted) return;
        setState(() => _isRecording = true);
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _error = '${e.code}: ${e.message ?? 'Recording error'}';
      });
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
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Device compatibility JSON copied to clipboard.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('LUMORA — Pro Camera'),
        actions: [
          IconButton(
            onPressed: _platformInfo == null ? null : _exportCompatibilityReport,
            icon: const Icon(Icons.ios_share),
            tooltip: 'Export Compatibility Report',
          ),
          IconButton(
            onPressed: _loading ? null : _loadDiagnostics,
            icon: const Icon(Icons.refresh),
            tooltip: 'Re-probe hardware',
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.memory_outlined),
            label: 'Hardware Probe',
          ),
          NavigationDestination(
            icon: Icon(Icons.camera_outlined),
            label: 'Viewfinder',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            label: 'Media',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : _tabIndex == 0
                  ? _buildProbeTab(context)
                  : _tabIndex == 1
                      ? _buildViewfinderTab(context)
                      : _buildMediaTab(context),
    );
  }

  Widget _buildProbeTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_platformInfo != null)
          Card(
            child: ListTile(
              title: Text(
                'Engine v${_platformInfo!.engineVersion} • Contract v${_platformInfo!.contractVersion}',
              ),
              subtitle: Text(
                '${_platformInfo!.platform.toUpperCase()} — ${_platformInfo!.osVersion}',
              ),
            ),
          ),
        const SizedBox(height: 12),
        if (_report != null) ...[
          Text(
            'Detected Cameras (${_report!.cameras.length}) — ${_report!.deviceModel}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final cam in _report!.cameras)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Camera ${cam.cameraId} (${cam.facing.toUpperCase()}) • ${cam.hardwareLevel}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (cam.supportsManualSensor)
                          const Chip(label: Text('Manual Sensor')),
                        if (cam.supportsManualPostProcessing)
                          const Chip(label: Text('Manual WB')),
                        if (cam.supportsRaw) const Chip(label: Text('RAW')),
                        if (cam.supportsLogicalMultiCamera)
                          const Chip(label: Text('Multi-Cam')),
                        if (cam.flashSupported)
                          const Chip(label: Text('Flash')),
                      ],
                    ),
                    if (cam.isoRange != null)
                      Text('ISO: ${cam.isoRange![0]} – ${cam.isoRange![1]}'),
                    if (cam.exposureTimeRangeNs != null)
                      Text(
                        'Exposure (ns): ${cam.exposureTimeRangeNs![0]} – ${cam.exposureTimeRangeNs![1]}',
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildViewfinderTab(BuildContext context) {
    final cam = _selectedCamera;
    if (cam == null) {
      return const Center(child: Text('No camera hardware detected.'));
    }

    return Column(
      children: [
        if (_permissions != null && !_permissions!.allGranted)
          MaterialBanner(
            content: const Text(
              'Camera & Microphone permissions are required for live preview and video.',
            ),
            actions: [
              TextButton(
                onPressed: _loadDiagnostics,
                child: const Text('Grant Permissions'),
              ),
            ],
          ),
        Expanded(
          child: Container(
            color: Colors.black,
            width: double.infinity,
            child: _preview == null
                ? Center(
                    child: FilledButton.icon(
                      onPressed: _togglePreview,
                      icon: const Icon(Icons.videocam),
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
                                  final nx = (details.localPosition.dx /
                                          constraints.maxWidth)
                                      .clamp(0.0, 1.0);
                                  final ny = (details.localPosition.dy /
                                          constraints.maxHeight)
                                      .clamp(0.0, 1.0);
                                  widget.cameraClient.setFocusPoint(
                                    x: nx,
                                    y: ny,
                                  );
                                  _focusReticleTimer?.cancel();
                                  setState(
                                    () => _focusReticleNormalized =
                                        Offset(nx, ny),
                                  );
                                  _focusReticleTimer = Timer(
                                    const Duration(milliseconds: 1200),
                                    () {
                                      if (!mounted) return;
                                      setState(
                                        () => _focusReticleNormalized = null,
                                      );
                                    },
                                  );
                                },
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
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
                                            24,
                                        top:
                                            _focusReticleNormalized!.dy *
                                                constraints.maxHeight -
                                            24,
                                        child: IgnorePointer(
                                          child: Container(
                                            width: 48,
                                            height: 48,
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: const Color(0xFFE5A93C),
                                                width: 2,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(24),
                                            ),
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
                      Positioned(
                        top: 12,
                        left: 12,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _thermal.isThrottlingRecommended
                                    ? Colors.redAccent.withValues(alpha: 0.85)
                                    : Colors.black54,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Thermal: ${_thermal.level.toUpperCase()} • ${_preview!.width}x${_preview!.height}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        top: 12,
                        right: 12,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (cam.flashSupported) ...[
                              IconButton.filledTonal(
                                onPressed: _toggleTorch,
                                icon: Icon(
                                  _torchOn ? Icons.flash_on : Icons.flash_off,
                                ),
                                tooltip: 'Toggle Torch',
                              ),
                              const SizedBox(width: 6),
                            ],
                            ActionChip(
                              label: Text('${_zoom.toStringAsFixed(1)}x'),
                              onPressed: _cycleZoom,
                            ),
                            const SizedBox(width: 6),
                            if ((_report?.cameras.length ?? 0) > 1) ...[
                              IconButton.filledTonal(
                                onPressed: _isRecording ? null : _switchCamera,
                                icon: const Icon(Icons.cameraswitch),
                                tooltip: 'Switch Camera',
                              ),
                              const SizedBox(width: 6),
                            ],
                            IconButton.filledTonal(
                              onPressed: () =>
                                  setState(() => _showGrid = !_showGrid),
                              icon: Icon(
                                _showGrid ? Icons.grid_on : Icons.grid_off,
                              ),
                              tooltip: 'Toggle Grid',
                            ),
                            const SizedBox(width: 6),
                            IconButton.filledTonal(
                              onPressed: _togglePreview,
                              icon: const Icon(Icons.stop),
                              tooltip: 'Stop Preview',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        if (_lastCaptureMessage != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
              _lastCaptureMessage!,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('3D LUT'),
                        Switch(
                          value: _lutEnabled,
                          onChanged: (_preview == null ||
                                  !_entitlements.isFeatureEnabled(
                                    LumoraFeature.cubeLut3d,
                                  ))
                              ? null
                              : _toggleLut,
                        ),
                        if (cam.supportsRaw) ...[
                          const SizedBox(width: 6),
                          FilterChip(
                            label: const Text('RAW'),
                            selected: _captureRaw,
                            onSelected: _preview == null
                                ? null
                                : (v) => setState(() => _captureRaw = v),
                          ),
                        ],
                        const SizedBox(width: 4),
                        DropdownButton<String>(
                          value: '${_selectedVideoFps}_$_selectedVideoBitrate',
                          isDense: true,
                          underline: const SizedBox.shrink(),
                          items: [
                            const DropdownMenuItem(
                              value: '30_16000000',
                              child: Text('30fps • 16M'),
                            ),
                            const DropdownMenuItem(
                              value: '30_24000000',
                              child: Text('30fps • 24M'),
                            ),
                            if (cam.targetFpsRanges.any((r) => r[1] >= 60))
                              const DropdownMenuItem(
                                value: '60_24000000',
                                child: Text('60fps • 24M'),
                              ),
                          ],
                          onChanged: _isRecording
                              ? null
                              : (val) {
                                  if (val == null) return;
                                  final parts = val.split('_');
                                  setState(() {
                                    _selectedVideoFps = int.parse(parts[0]);
                                    _selectedVideoBitrate = int.parse(parts[1]);
                                  });
                                },
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _preview == null ? null : _capturePhoto,
                          icon: const Icon(Icons.camera),
                          label: const Text('Photo'),
                        ),
                        FilledButton.icon(
                          onPressed: _preview == null ? null : _toggleRecording,
                          style: _isRecording
                              ? FilledButton.styleFrom(
                                  backgroundColor: Colors.redAccent,
                                )
                              : null,
                          icon: Icon(
                            _isRecording
                                ? Icons.stop
                                : Icons.fiber_manual_record,
                          ),
                          label: Text(_isRecording ? 'Stop' : 'Record'),
                        ),
                        if (_lastOriginalPhotoPath != null)
                          OutlinedButton.icon(
                            onPressed: _enhanceLastPhoto,
                            icon: const Icon(Icons.auto_fix_high),
                            label: const Text('Enhance'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              _buildProManualDials(cam),
            ],
          ),
        ),
      ],
    );
  }

  void _sendThrottledControl({
    int? iso,
    int? exposureTimeNs,
    double? focusDistanceDiopters,
    double? wbKelvin,
    bool force = false,
  }) {
    final now = DateTime.now();
    if (!force && now.difference(_lastControlSentAt).inMilliseconds < 90) {
      return;
    }
    _lastControlSentAt = now;
    widget.cameraClient.setManualControls(
      iso: iso,
      exposureTimeNs: exposureTimeNs,
      focusDistanceDiopters: focusDistanceDiopters,
      wbKelvin: wbKelvin,
    );
  }

  Widget _buildProManualDials(CameraCapability cam) {
    final supportsIso = cam.supportsManualSensor && cam.isoRange != null;
    final supportsShutter =
        cam.supportsManualSensor && cam.exposureTimeRangeNs != null;
    final supportsFocus = (cam.minimumFocusDistanceDiopters ?? 0) > 0;
    final supportsWb = cam.supportsManualPostProcessing;

    if (!supportsIso && !supportsShutter && !supportsFocus && !supportsWb) {
      return const SizedBox.shrink();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (supportsIso)
                ChoiceChip(
                  label: const Text('ISO'),
                  selected: _activeDial == _ProDial.iso,
                  onSelected: (_) => setState(() => _activeDial = _ProDial.iso),
                ),
              if (supportsShutter) ...[
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('SHUTTER'),
                  selected: _activeDial == _ProDial.shutter,
                  onSelected: (_) =>
                      setState(() => _activeDial = _ProDial.shutter),
                ),
              ],
              if (supportsFocus) ...[
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('FOCUS'),
                  selected: _activeDial == _ProDial.focus,
                  onSelected: (_) =>
                      setState(() => _activeDial = _ProDial.focus),
                ),
              ],
              if (supportsWb) ...[
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('WB'),
                  selected: _activeDial == _ProDial.wb,
                  onSelected: (_) => setState(() => _activeDial = _ProDial.wb),
                ),
              ],
              const SizedBox(width: 6),
              ActionChip(
                label: const Text('Auto'),
                onPressed: _preview == null
                    ? null
                    : () => widget.cameraClient.setManualControls(resetAll: true),
              ),
            ],
          ),
        ),
        _buildActiveDialSlider(
          cam,
          supportsIso: supportsIso,
          supportsShutter: supportsShutter,
          supportsFocus: supportsFocus,
          supportsWb: supportsWb,
        ),
      ],
    );
  }

  Widget _buildActiveDialSlider(
    CameraCapability cam, {
    required bool supportsIso,
    required bool supportsShutter,
    required bool supportsFocus,
    required bool supportsWb,
  }) {
    if (_activeDial == _ProDial.iso && supportsIso) {
      final minIso = cam.isoRange![0].toDouble();
      final maxIso = cam.isoRange![1].toDouble().clamp(minIso, 3200.0);
      final val = (_isoValue ?? minIso).clamp(minIso, maxIso);
      return Row(
        children: [
          const Text('ISO'),
          Expanded(
            child: Slider(
              min: minIso,
              max: maxIso,
              value: val,
              onChanged: _preview == null
                  ? null
                  : (v) {
                      setState(() => _isoValue = v);
                      _sendThrottledControl(iso: v.round());
                    },
              onChangeEnd: _preview == null
                  ? null
                  : (v) => _sendThrottledControl(iso: v.round(), force: true),
            ),
          ),
          Text('${val.round()}'),
        ],
      );
    }

    if (_activeDial == _ProDial.shutter && supportsShutter) {
      final minNs = cam.exposureTimeRangeNs![0].toDouble().clamp(1000000.0, 66666666.0);
      final maxNs = cam.exposureTimeRangeNs![1].toDouble().clamp(minNs, 66666666.0);
      final val = _shutterNs.clamp(minNs, maxNs);
      final denom = (1000000000.0 / val).round();
      return Row(
        children: [
          const Text('1/s'),
          Expanded(
            child: Slider(
              min: minNs,
              max: maxNs,
              value: val,
              onChanged: _preview == null
                  ? null
                  : (v) {
                      setState(() => _shutterNs = v);
                      _sendThrottledControl(exposureTimeNs: v.round());
                    },
              onChangeEnd: _preview == null
                  ? null
                  : (v) => _sendThrottledControl(
                        exposureTimeNs: v.round(),
                        force: true,
                      ),
            ),
          ),
          Text('1/$denom'),
        ],
      );
    }

    if (_activeDial == _ProDial.focus && supportsFocus) {
      final maxD = cam.minimumFocusDistanceDiopters!;
      final val = _focusValue.clamp(0.0, maxD);
      return Row(
        children: [
          const Text('MF'),
          Expanded(
            child: Slider(
              min: 0.0,
              max: maxD,
              value: val,
              onChanged: _preview == null
                  ? null
                  : (v) {
                      setState(() => _focusValue = v);
                      _sendThrottledControl(focusDistanceDiopters: v);
                    },
              onChangeEnd: _preview == null
                  ? null
                  : (v) => _sendThrottledControl(
                        focusDistanceDiopters: v,
                        force: true,
                      ),
            ),
          ),
          Text(val.toStringAsFixed(1)),
        ],
      );
    }

    if (_activeDial == _ProDial.wb && supportsWb) {
      final val = _wbKelvin.clamp(2800.0, 7500.0);
      return Row(
        children: [
          const Text('WB'),
          Expanded(
            child: Slider(
              min: 2800.0,
              max: 7500.0,
              value: val,
              onChanged: _preview == null
                  ? null
                  : (v) {
                      setState(() => _wbKelvin = v);
                      _sendThrottledControl(wbKelvin: v);
                    },
              onChangeEnd: _preview == null
                  ? null
                  : (v) => _sendThrottledControl(wbKelvin: v, force: true),
            ),
          ),
          Text('${val.round()}K'),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  Future<void> _saveMediaToGallery(_SessionMediaItem item) async {
    try {
      await widget.cameraClient.saveToGallery(
        path: item.path,
        isVideo: item.isVideo,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved to device Gallery.')),
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: ${e.message}')),
      );
    }
  }

  void _openPhotoViewer(_SessionMediaItem item) {
    bool showOriginal = false;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final activePath = (showOriginal && item.originalPath != null)
              ? item.originalPath!
              : item.path;
          final file = File(activePath);
          return AlertDialog(
            title: Text(showOriginal ? 'Original' : item.title),
            content: SizedBox(
              width: 320,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (file.existsSync())
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        file,
                        height: 280,
                        fit: BoxFit.contain,
                      ),
                    )
                  else
                    Text(activePath),
                  if (!showOriginal && item.histogram.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 48,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _HistogramPainter(item.histogram),
                      ),
                    ),
                  ],
                  if (item.originalPath != null) ...[
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Enhanced')),
                        ButtonSegment(value: true, label: Text('Original')),
                      ],
                      selected: {showOriginal},
                      onSelectionChanged: (s) =>
                          setDialogState(() => showOriginal = s.first),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _saveMediaToGallery(item);
                },
                icon: const Icon(Icons.download),
                label: const Text('Save to Gallery'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMediaTab(BuildContext context) {
    if (_sessionMedia.isEmpty) {
      return const Center(
        child: Text('No captured photos or videos in this session yet.'),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _sessionMedia.length,
      itemBuilder: (context, index) {
        final item = _sessionMedia[index];
        return Card(
          child: ListTile(
            leading: Icon(
              item.isVideo
                  ? Icons.videocam
                  : item.originalPath != null
                      ? Icons.auto_fix_high
                      : Icons.photo,
            ),
            title: Text(item.title),
            subtitle: Text(
              item.path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              icon: const Icon(Icons.download),
              tooltip: 'Save to Gallery',
              onPressed: () => _saveMediaToGallery(item),
            ),
            onTap: item.isVideo ? null : () => _openPhotoViewer(item),
          ),
        );
      },
    );
  }
}

class _RuleOfThirdsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.0;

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

class _HistogramPainter extends CustomPainter {
  _HistogramPainter(this.bins);

  final List<double> bins;

  @override
  void paint(Canvas canvas, Size size) {
    if (bins.isEmpty) return;
    final barWidth = size.width / bins.length;
    final paint = Paint()..color = const Color(0xFFE5A93C);
    for (var i = 0; i < bins.length; i++) {
      final h = (bins[i].clamp(0.0, 1.0)) * size.height;
      canvas.drawRect(
        Rect.fromLTWH(i * barWidth, size.height - h, barWidth - 1, h),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HistogramPainter oldDelegate) =>
      oldDelegate.bins != bins;
}
