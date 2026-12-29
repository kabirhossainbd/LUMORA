import 'package:flutter/services.dart';

import 'lumora_ffi_bridge.dart';

/// Versioned v1 contract models for LUMORA's native camera SDK.
class AppPrefsStatus {
  const AppPrefsStatus({
    this.onboardingSeen = false,
    this.storageTotalBytes = 0,
    this.storageUsedBytes = 0,
  });

  factory AppPrefsStatus.fromMap(Map<Object?, Object?> map) {
    return AppPrefsStatus(
      onboardingSeen: (map['onboardingSeen'] as bool?) ?? false,
      storageTotalBytes: (map['storageTotalBytes'] as num?)?.toInt() ?? 0,
      storageUsedBytes: (map['storageUsedBytes'] as num?)?.toInt() ?? 0,
    );
  }

  final bool onboardingSeen;
  final int storageTotalBytes;
  final int storageUsedBytes;
}

class PlatformInfo {
  const PlatformInfo({
    required this.contractVersion,
    required this.platform,
    required this.engineVersion,
    required this.osVersion,
  });

  factory PlatformInfo.fromMap(Map<Object?, Object?> map) {
    return PlatformInfo(
      contractVersion: (map['contractVersion'] as String?) ?? 'unknown',
      platform: (map['platform'] as String?) ?? 'unknown',
      engineVersion: (map['engineVersion'] as String?) ?? 'unknown',
      osVersion: (map['osVersion'] as String?) ?? 'unknown',
    );
  }

  final String contractVersion;
  final String platform;
  final String engineVersion;
  final String osVersion;
}

enum VideoResolution {
  fullHd(1920, 1080, '1080P'),
  quadHd(2560, 1440, '1440P'),
  ultraHd(3840, 2160, '4K');

  const VideoResolution(this.width, this.height, this.label);

  final int width;
  final int height;
  final String label;
}

/// A size and frame rate that the camera and a video encoder both support.
class VideoProfile {
  const VideoProfile({
    required this.width,
    required this.height,
    required this.fps,
    this.avc = true,
    this.hevc = false,
    this.maxBitrate,
  });

  factory VideoProfile.fromMap(Map<Object?, Object?> map) {
    return VideoProfile(
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      fps: (map['fps'] as num?)?.toInt() ?? 0,
      avc: (map['avc'] as bool?) ?? false,
      hevc: (map['hevc'] as bool?) ?? false,
      maxBitrate: (map['maxBitrate'] as num?)?.toInt(),
    );
  }

  final int width;
  final int height;
  final int fps;
  final bool avc;
  final bool hevc;

  /// Highest bitrate the encoder accepts, or null if not reported.
  final int? maxBitrate;
}

class CameraCapability {
  const CameraCapability({
    required this.cameraId,
    required this.facing,
    required this.hardwareLevel,
    required this.supportsManualSensor,
    required this.supportsManualPostProcessing,
    required this.supportsRaw,
    required this.supportsLogicalMultiCamera,
    required this.flashSupported,
    this.isoRange,
    this.exposureTimeRangeNs,
    this.minimumFocusDistanceDiopters,
    this.focalLengthsMm = const [],
    this.targetFpsRanges = const [],
    this.maxZoom = 8.0,
    this.maxPhotoSize,
    this.supportedVideoSizes = const [],
    this.videoProfiles = const [],
    this.supportsHevc = false,
    this.supportsStabilization = false,
  });

  factory CameraCapability.fromMap(Map<Object?, Object?> map) {
    final isoRaw = map['isoRange'] as List<Object?>?;
    final expRaw = map['exposureTimeRangeNs'] as List<Object?>?;
    final focalRaw = map['focalLengthsMm'] as List<Object?>?;
    final fpsRaw = map['targetFpsRanges'] as List<Object?>?;
    final maxPhotoRaw = map['maxPhotoSize'] as List<Object?>?;
    final videoSizesRaw = map['supportedVideoSizes'] as List<Object?>?;

    return CameraCapability(
      cameraId: (map['cameraId'] as String?) ?? '',
      facing: (map['facing'] as String?) ?? 'unknown',
      hardwareLevel: (map['hardwareLevel'] as String?) ?? 'unknown',
      supportsManualSensor: (map['supportsManualSensor'] as bool?) ?? false,
      supportsManualPostProcessing:
          (map['supportsManualPostProcessing'] as bool?) ?? false,
      supportsRaw: (map['supportsRaw'] as bool?) ?? false,
      supportsLogicalMultiCamera:
          (map['supportsLogicalMultiCamera'] as bool?) ?? false,
      flashSupported: (map['flashSupported'] as bool?) ?? false,
      isoRange: isoRaw != null && isoRaw.length == 2
          ? [(isoRaw[0] as num).toInt(), (isoRaw[1] as num).toInt()]
          : null,
      exposureTimeRangeNs: expRaw != null && expRaw.length == 2
          ? [(expRaw[0] as num).toInt(), (expRaw[1] as num).toInt()]
          : null,
      minimumFocusDistanceDiopters:
          (map['minimumFocusDistanceDiopters'] as num?)?.toDouble(),
      focalLengthsMm:
          focalRaw?.map((e) => (e as num).toDouble()).toList() ?? const [],
      targetFpsRanges:
          fpsRaw
              ?.whereType<List<Object?>>()
              .where((r) => r.length == 2)
              .map((r) => [(r[0] as num).toInt(), (r[1] as num).toInt()])
              .toList() ??
          const [],
      maxZoom: (map['maxZoom'] as num?)?.toDouble() ?? 8.0,
      maxPhotoSize: maxPhotoRaw != null && maxPhotoRaw.length == 2
          ? [(maxPhotoRaw[0] as num).toInt(), (maxPhotoRaw[1] as num).toInt()]
          : null,
      supportedVideoSizes:
          videoSizesRaw
              ?.whereType<List<Object?>>()
              .where((r) => r.length == 2)
              .map((r) => [(r[0] as num).toInt(), (r[1] as num).toInt()])
              .toList() ??
          const [],
      videoProfiles:
          (map['videoProfiles'] as List<Object?>?)
              ?.whereType<Map<Object?, Object?>>()
              .map(VideoProfile.fromMap)
              .toList() ??
          const [],
      supportsHevc: (map['supportsHevc'] as bool?) ?? false,
      supportsStabilization: (map['supportsStabilization'] as bool?) ?? false,
    );
  }

  final String cameraId;
  final String facing;
  final String hardwareLevel;
  final bool supportsManualSensor;
  final bool supportsManualPostProcessing;
  final bool supportsRaw;
  final bool supportsLogicalMultiCamera;
  final bool flashSupported;
  final List<int>? isoRange;
  final List<int>? exposureTimeRangeNs;
  final double? minimumFocusDistanceDiopters;
  final List<double> focalLengthsMm;
  final List<List<int>> targetFpsRanges;
  final double maxZoom;
  final List<int>? maxPhotoSize;
  final List<List<int>> supportedVideoSizes;

  /// Exact recordable combinations. Empty when the platform does not report them.
  final List<VideoProfile> videoProfiles;
  final bool supportsHevc;
  final bool supportsStabilization;

  /// Whether video can really be recorded with these settings. [codecHevc] of null
  /// accepts either codec.
  bool supportsVideo(VideoResolution resolution, int fps, {bool? codecHevc}) {
    if (videoProfiles.isEmpty) {
      return (resolution == VideoResolution.fullHd ||
              supportedVideoSizes.any((s) => s[0] == resolution.width)) &&
          (fps < 60 || targetFpsRanges.any((r) => r[1] >= 60)) &&
          (codecHevc != true || supportsHevc);
    }
    return videoProfiles.any(
      (p) =>
          p.width == resolution.width &&
          p.height == resolution.height &&
          p.fps == fps &&
          switch (codecHevc) {
            true => p.hevc,
            false => p.avc,
            null => p.avc || p.hevc,
          },
    );
  }

  /// Frame rates offered at a resolution. Never empty at 1080p, where the camera
  /// falls back to the closest rate it has.
  List<int> videoFrameRates(VideoResolution resolution) {
    final rates = [
      24,
      30,
      60,
    ].where((fps) => supportsVideo(resolution, fps)).toList();
    return rates.isEmpty && resolution == VideoResolution.fullHd
        ? const [30]
        : rates;
  }

  /// Resolutions that can be recorded, lowest first. Always includes 1080p.
  List<VideoResolution> get videoResolutions => VideoResolution.values
      .where((r) => videoFrameRates(r).isNotEmpty)
      .toList();

  /// Highest bitrate accepted at a resolution, or null if not reported.
  int? maxVideoBitrate(VideoResolution resolution) => videoProfiles
      .where((p) => p.width == resolution.width)
      .map((p) => p.maxBitrate)
      .nonNulls
      .fold<int?>(null, (low, b) => low == null || b < low ? b : low);

  bool get supports60FpsVideo => supportsVideo(VideoResolution.fullHd, 60);
}

class DeviceCapabilityReport {
  const DeviceCapabilityReport({
    required this.contractVersion,
    required this.platform,
    required this.deviceModel,
    required this.cameras,
  });

  factory DeviceCapabilityReport.fromMap(Map<Object?, Object?> map) {
    final rawCameras = map['cameras'] as List<Object?>? ?? const [];
    return DeviceCapabilityReport(
      contractVersion: (map['contractVersion'] as String?) ?? 'unknown',
      platform: (map['platform'] as String?) ?? 'unknown',
      deviceModel: (map['deviceModel'] as String?) ?? 'unknown',
      cameras: rawCameras
          .whereType<Map<Object?, Object?>>()
          .map(CameraCapability.fromMap)
          .toList(),
    );
  }

  final String contractVersion;
  final String platform;
  final String deviceModel;
  final List<CameraCapability> cameras;
}

class PermissionStatus {
  const PermissionStatus({
    required this.cameraGranted,
    required this.microphoneGranted,
  });

  factory PermissionStatus.fromMap(Map<Object?, Object?> map) {
    return PermissionStatus(
      cameraGranted: (map['camera'] as bool?) ?? false,
      microphoneGranted: (map['microphone'] as bool?) ?? false,
    );
  }

  final bool cameraGranted;
  final bool microphoneGranted;

  bool get allGranted => cameraGranted && microphoneGranted;
}

class VideoRecordingConfig {
  const VideoRecordingConfig({
    this.width = 1920,
    this.height = 1080,
    this.fps = 30,
    this.bitrate = 16000000,
    this.muted = false,
    this.useHevc = false,
  });

  final int width;
  final int height;
  final int fps;
  final int bitrate;
  final bool muted;
  final bool useHevc;

  Map<String, Object> toMap() => {
    'width': width,
    'height': height,
    'fps': fps,
    'bitrate': bitrate,
    'muted': muted,
    'useHevc': useHevc,
  };
}

class ThermalTelemetry {
  const ThermalTelemetry({
    required this.level,
    required this.isThrottlingRecommended,
    this.rollDeg = 0.0,
    this.histogram,
    this.audioLevel,
    this.cameraState,
    this.faceVisible,
  });

  factory ThermalTelemetry.fromMap(Map<Object?, Object?> map) {
    final rawHist = map['histogram'] as List<Object?>?;
    return ThermalTelemetry(
      level: (map['level'] as String?) ?? 'nominal',
      isThrottlingRecommended:
          (map['isThrottlingRecommended'] as bool?) ?? false,
      rollDeg: (map['rollDeg'] as num?)?.toDouble() ?? 0.0,
      histogram: rawHist
          ?.whereType<num>()
          .map((n) => n.toDouble())
          .toList(growable: false),
      audioLevel: (map['audioLevel'] as num?)?.toDouble(),
      cameraState: map['cameraState'] as String?,
      faceVisible: map['faceVisible'] as bool?,
    );
  }

  final String level; // nominal | fair | serious | critical
  final bool isThrottlingRecommended;
  final double rollDeg;
  final List<double>? histogram;
  final double? audioLevel;

  /// "lost" when the system takes the camera away, "recovered" once the
  /// preview is running again on the same texture, otherwise null.
  final String? cameraState;

  /// Whether the face tools have found a face, or null when that did not change.
  final bool? faceVisible;
}

class VideoTextureSession {
  const VideoTextureSession({
    required this.textureId,
    required this.width,
    required this.height,
    required this.durationMs,
  });

  factory VideoTextureSession.fromMap(Map<Object?, Object?> map) {
    return VideoTextureSession(
      textureId: (map['textureId'] as num).toInt(),
      width: (map['width'] as num?)?.toInt() ?? 1080,
      height: (map['height'] as num?)?.toInt() ?? 1920,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
    );
  }

  final int textureId;
  final int width;
  final int height;
  final int durationMs;
}

class RecordedVideo {
  const RecordedVideo({
    required this.path,
    required this.durationMs,
    this.thumbnailPath,
    this.width = 0,
    this.height = 0,
    this.fps = 0,
    this.droppedFrames = 0,
    this.codec,
  });

  factory RecordedVideo.fromMap(Map<Object?, Object?> map) {
    return RecordedVideo(
      path: (map['path'] as String?) ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      thumbnailPath: map['thumbnailPath'] as String?,
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      fps: (map['fps'] as num?)?.toDouble() ?? 0,
      droppedFrames: (map['droppedFrames'] as num?)?.toInt() ?? 0,
      codec: map['codec'] as String?,
    );
  }

  final String path;
  final int durationMs;
  final String? thumbnailPath;
  final int width;
  final int height;

  /// Frame rate measured from the recorded frames, or 0 if not reported.
  final double fps;
  final int droppedFrames;
  final String? codec;

  /// For example "4K • 29.97 fps • HEVC", or null if the platform reports nothing.
  String? get specLabel {
    if (height == 0 || fps == 0) return null;
    final resolution = height >= 2160 ? '4K' : '${height}p';
    final codecName = codec == 'hevc' ? 'HEVC' : 'H.264';
    return '$resolution • ${fps.toStringAsFixed(2)} fps • $codecName';
  }
}

class PreviewSession {
  const PreviewSession({
    required this.textureId,
    required this.width,
    required this.height,
  });

  factory PreviewSession.fromMap(Map<Object?, Object?> map) {
    return PreviewSession(
      textureId: (map['textureId'] as num).toInt(),
      width: (map['width'] as num).toInt(),
      height: (map['height'] as num).toInt(),
    );
  }

  final int textureId;
  final int width;
  final int height;
}

class CapturedPhoto {
  const CapturedPhoto({
    required this.originalPath,
    this.rawPath,
    required this.width,
    required this.height,
  });

  factory CapturedPhoto.fromMap(Map<Object?, Object?> map) {
    return CapturedPhoto(
      originalPath: (map['originalPath'] as String?) ?? '',
      rawPath: map['rawPath'] as String?,
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
    );
  }

  final String originalPath;
  final String? rawPath;
  final int width;
  final int height;
}

class ImageEditRecipe {
  const ImageEditRecipe({
    this.exposureEv = 0.0,
    this.contrast = 0.0,
    this.highlights = 0.0,
    this.shadows = 0.0,
    this.wbKelvin = 5500.0,
    this.wbTint = 0.0,
    this.skinProtect = 0,
    this.denoiseStrength = 0.0,
    this.sharpenAmount = 0.0,
    this.lutIntensity = 0.0,
    this.maxEdge = 0,
    this.rotationQuarterTurns = 0,
  });

  final double exposureEv;
  final double contrast;
  final double highlights;
  final double shadows;
  final double wbKelvin;
  final double wbTint;

  /// How much a look is held back on skin. The live picture shows the whole look, so
  /// anything above 0 makes the photo differ from what was seen.
  final double skinProtect;
  final double denoiseStrength;
  final double sharpenAmount;
  final double lutIntensity;
  final int maxEdge;
  final int rotationQuarterTurns;

  Map<String, Object?> toMap() => {
    'exposureEv': exposureEv,
    'contrast': contrast,
    'highlights': highlights,
    'shadows': shadows,
    'wbKelvin': wbKelvin,
    'wbTint': wbTint,
    'skinProtect': skinProtect,
    'denoiseStrength': denoiseStrength,
    'sharpenAmount': sharpenAmount,
    'lutIntensity': lutIntensity,
    'maxEdge': maxEdge,
    'rotationQuarterTurns': rotationQuarterTurns,
  };
}

class ProcessedPhotoResult {
  const ProcessedPhotoResult({
    required this.originalPath,
    required this.processedPath,
    required this.sidecarPath,
    required this.width,
    required this.height,
    this.histogram = const [],
  });

  factory ProcessedPhotoResult.fromMap(Map<Object?, Object?> map) {
    final histRaw = map['histogram'] as List<Object?>?;
    return ProcessedPhotoResult(
      originalPath: (map['originalPath'] as String?) ?? '',
      processedPath: (map['processedPath'] as String?) ?? '',
      sidecarPath: (map['sidecarPath'] as String?) ?? '',
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      histogram:
          histRaw?.map((e) => (e as num).toDouble()).toList() ?? const [],
    );
  }

  final String originalPath;
  final String processedPath;
  final String sidecarPath;
  final int width;
  final int height;
  final List<double> histogram;
}

class LumoraCameraClient {
  LumoraCameraClient({MethodChannel? channel, EventChannel? telemetryChannel})
    : _channel = channel ?? const MethodChannel(channelName),
      _telemetryChannel =
          telemetryChannel ?? const EventChannel(telemetryChannelName);

  static const String channelName = 'com.lumora.camera/v1';
  static const String telemetryChannelName = 'com.lumora.camera/v1/telemetry';

  final MethodChannel _channel;
  final EventChannel _telemetryChannel;

  Stream<ThermalTelemetry> get telemetryStream => _telemetryChannel
      .receiveBroadcastStream()
      .where((event) => event is Map<Object?, Object?>)
      .map((event) => ThermalTelemetry.fromMap(event as Map<Object?, Object?>));

  Future<PlatformInfo> getPlatformInfo() async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'getPlatformInfo',
    );
    if (result == null) {
      throw PlatformException(
        code: 'NULL_RESPONSE',
        message: 'Native getPlatformInfo returned null.',
      );
    }
    return PlatformInfo.fromMap(result);
  }

  Future<AppPrefsStatus> getAppPrefs() async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'getAppPrefs',
      );
      if (result == null) return const AppPrefsStatus();
      return AppPrefsStatus.fromMap(result);
    } on MissingPluginException {
      return const AppPrefsStatus();
    } on PlatformException {
      return const AppPrefsStatus();
    }
  }

  Future<void> setOnboardingSeen({bool seen = true}) async {
    try {
      await _channel.invokeMethod<void>('setOnboardingSeen', {'seen': seen});
    } on MissingPluginException {
      // Ignore on unsupported test/desktop targets.
    } on PlatformException {
      // Ignore
    }
  }

  Future<PermissionStatus> requestPermissions() async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'requestPermissions',
    );
    if (result == null) {
      throw PlatformException(
        code: 'NULL_RESPONSE',
        message: 'Native requestPermissions returned null.',
      );
    }
    return PermissionStatus.fromMap(result);
  }

  Future<DeviceCapabilityReport> probeCapabilities() async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'probeCapabilities',
    );
    if (result == null) {
      throw PlatformException(
        code: 'NULL_RESPONSE',
        message: 'Native probeCapabilities returned null.',
      );
    }
    return DeviceCapabilityReport.fromMap(result);
  }

  Future<PreviewSession> startPreview({
    required String cameraId,
    int width = 1920,
    int height = 1080,
  }) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'startPreview',
      {'cameraId': cameraId, 'width': width, 'height': height},
    );
    if (result == null) {
      throw PlatformException(
        code: 'NULL_RESPONSE',
        message: 'Native startPreview returned null.',
      );
    }
    return PreviewSession.fromMap(result);
  }

  Future<void> stopPreview() async {
    await _channel.invokeMethod<void>('stopPreview');
  }

  Future<void> setManualControls({
    int? iso,
    int? exposureTimeNs,
    double? focusDistanceDiopters,
    double? wbKelvin,
    double? exposureEv,
    bool resetAll = false,
  }) async {
    if (exposureEv == null && LumoraFfiBridge.instance.isReady) {
      LumoraFfiBridge.instance.setManualControls(
        iso: iso,
        exposureTimeNs: exposureTimeNs,
        focusDistanceDiopters: focusDistanceDiopters,
        wbKelvin: wbKelvin,
        resetAll: resetAll,
      );
      return;
    }
    await _channel.invokeMethod<void>('setManualControls', {
      'iso': ?iso,
      'exposureTimeNs': ?exposureTimeNs,
      'focusDistanceDiopters': ?focusDistanceDiopters,
      'wbKelvin': ?wbKelvin,
      'exposureEv': ?exposureEv,
      if (resetAll) 'resetAll': true,
    });
  }

  Future<void> setLut({String? cubeText, double intensity = 1.0}) async {
    await _channel.invokeMethod<void>('setLut', {
      'cubeText': cubeText,
      'intensity': intensity,
    });
  }

  /// Changes only the strength of the current look, without sending its table again.
  Future<void> setLutIntensity(double intensity) async {
    await _channel.invokeMethod<void>('setLutIntensity', {
      'intensity': intensity,
    });
  }

  Future<void> setFocusPoint({required double x, required double y}) async {
    final cx = x.clamp(0.0, 1.0);
    final cy = y.clamp(0.0, 1.0);
    if (LumoraFfiBridge.instance.isReady) {
      LumoraFfiBridge.instance.setFocusPoint(cx, cy);
      return;
    }
    await _channel.invokeMethod<void>('setFocusPoint', {'x': cx, 'y': cy});
  }

  Future<void> setFlashMode(String mode) async {
    await _channel.invokeMethod<void>('setFlashMode', {'mode': mode});
  }

  Future<void> setZoom(double zoom) async {
    if (LumoraFfiBridge.instance.isReady) {
      LumoraFfiBridge.instance.setZoom(zoom);
      return;
    }
    await _channel.invokeMethod<void>('setZoom', {'zoom': zoom});
  }

  Future<void> setAssists({
    required bool focusPeaking,
    required bool zebras,
    bool falseColor = false,
    bool histogram = false,
  }) async {
    await _channel.invokeMethod<void>('setAssists', {
      'focusPeaking': focusPeaking,
      'zebras': zebras,
      'falseColor': falseColor,
      'histogram': histogram,
    });
  }

  Future<void> setExposureEv(double ev) async {
    await _channel.invokeMethod<void>('setExposureEv', {'ev': ev});
  }

  Future<void> setStabilization(bool enabled) async {
    await _channel.invokeMethod<void>('setStabilization', {'enabled': enabled});
  }

  Future<void> setExposureLock(bool locked) async {
    await _channel.invokeMethod<void>('setExposureLock', {'locked': locked});
  }

  Future<void> setPortraitBokeh(bool enabled) async {
    await _channel.invokeMethod<void>('setPortraitBokeh', {'enabled': enabled});
  }

  Future<void> setFrameAspect(double aspect) async {
    await _channel.invokeMethod<void>('setFrameAspect', {'aspect': aspect});
  }

  /// Sends the strengths and colors of the Beauty panel.
  Future<void> setBeauty(Map<String, Object?> settings) async {
    await _channel.invokeMethod<void>('setBeauty', settings);
  }

  /// Lays a see-through PNG over the picture and into videos, or removes it when null.
  Future<void> setFrame(Uint8List? png) async {
    await _channel.invokeMethod<void>('setFrame', {'png': png});
  }

  Future<CapturedPhoto> capturePhoto({bool captureRaw = false}) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'capturePhoto',
      {'captureRaw': captureRaw},
    );
    if (result == null) {
      throw PlatformException(
        code: 'NULL_RESPONSE',
        message: 'Native capturePhoto returned null.',
      );
    }
    return CapturedPhoto.fromMap(result);
  }

  Future<CapturedPhoto> captureBurst({
    String mode = 'night',
    int count = 3,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'captureBurst',
        {'mode': mode, 'count': count},
      );
      if (result == null) {
        return await capturePhoto();
      }
      return CapturedPhoto.fromMap(result);
    } on MissingPluginException {
      return capturePhoto();
    }
  }

  Future<void> startRecording({VideoRecordingConfig? config}) async {
    await _channel.invokeMethod<void>('startRecording', config?.toMap());
  }

  Future<RecordedVideo> stopRecording() async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'stopRecording',
    );
    if (result == null) {
      throw PlatformException(
        code: 'NULL_RESPONSE',
        message: 'Native stopRecording returned null.',
      );
    }
    return RecordedVideo.fromMap(result);
  }

  Future<void> setRecordingMuted(bool muted) async {
    try {
      await _channel.invokeMethod<void>('setRecordingMuted', {'muted': muted});
    } on MissingPluginException {
      // Ignore on unsupported test/desktop targets.
    }
  }

  Future<void> pauseRecording() async {
    try {
      await _channel.invokeMethod<void>('pauseRecording');
    } on MissingPluginException {
      // Ignore on unsupported test/desktop targets.
    }
  }

  Future<void> resumeRecording() async {
    try {
      await _channel.invokeMethod<void>('resumeRecording');
    } on MissingPluginException {
      // Ignore on unsupported test/desktop targets.
    }
  }

  Future<void> playVideo(String path) async {
    try {
      await _channel.invokeMethod<void>('playVideo', {'path': path});
    } on MissingPluginException {
      // Ignore on unsupported test/desktop targets.
    }
  }

  Future<VideoTextureSession?> openVideoTexture(String path) async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'openVideoTexture',
        {'path': path},
      );
      if (result == null) return null;
      return VideoTextureSession.fromMap(result);
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> setVideoTexturePlayback({
    bool? playing,
    bool? muted,
    bool? looping,
    double? speed,
  }) async {
    try {
      await _channel.invokeMethod<void>('setVideoTexturePlayback', {
        'playing': ?playing,
        'muted': ?muted,
        'looping': ?looping,
        'speed': ?speed,
      });
    } on MissingPluginException {
      // Ignore
    }
  }

  Future<void> seekVideoTexture(int positionMs) async {
    try {
      await _channel.invokeMethod<void>('seekVideoTexture', {
        'positionMs': positionMs,
      });
    } on MissingPluginException {
      // Ignore
    }
  }

  Future<({int positionMs, bool isPlaying})> getVideoTexturePosition() async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'getVideoTexturePosition',
      );
      if (result == null) return (positionMs: 0, isPlaying: false);
      return (
        positionMs: (result['positionMs'] as num?)?.toInt() ?? 0,
        isPlaying: (result['isPlaying'] as bool?) ?? false,
      );
    } on MissingPluginException {
      return (positionMs: 0, isPlaying: false);
    }
  }

  Future<void> closeVideoTexture() async {
    try {
      await _channel.invokeMethod<void>('closeVideoTexture');
    } on MissingPluginException {
      // Ignore
    }
  }

  Future<ProcessedPhotoResult> processPhoto({
    required String originalPath,
    required ImageEditRecipe recipe,
    String? cubeText,
    Uint8List? frame,
  }) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'processPhoto',
      {
        'originalPath': originalPath,
        'recipe': recipe.toMap(),
        'cubeText': ?cubeText,
        'frame': ?frame,
      },
    );
    if (result == null) {
      throw PlatformException(
        code: 'NULL_RESPONSE',
        message: 'Native processPhoto returned null.',
      );
    }
    return ProcessedPhotoResult.fromMap(result);
  }

  Future<String> saveToGallery({
    required String path,
    bool isVideo = false,
  }) async {
    final result = await _channel.invokeMethod<String>('saveToGallery', {
      'path': path,
      'isVideo': isVideo,
    });
    return result ?? path;
  }

  Future<List<Map<String, Object?>>> listSessionMedia() async {
    try {
      final raw = await _channel.invokeListMethod<Object?>('listSessionMedia');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
          .toList(growable: false);
    } on MissingPluginException {
      return const [];
    }
  }

  Future<void> deleteMediaFile(String path) async {
    try {
      await _channel.invokeMethod<void>('deleteMediaFile', {'path': path});
    } on MissingPluginException {
      // Ignore on unsupported test/desktop targets.
    }
  }
}
