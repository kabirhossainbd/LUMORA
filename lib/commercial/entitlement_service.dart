import 'dart:convert';

import '../camera/camera_contract_v1.dart';

enum LumoraTier { free, proStudio }

enum LumoraFeature {
  manualControls,
  cubeLut3d,
  nonDestructiveEnhance,
  cinematicVideo,
  compatibilityExport,
}

/// Subscription-ready entitlement boundary (local-first, privacy-first).
/// Designed to be backed by StoreKit 2 / Google Play Billing in release builds.
class EntitlementService {
  EntitlementService({LumoraTier initialTier = LumoraTier.proStudio})
    : _tier = initialTier;

  LumoraTier _tier;

  LumoraTier get currentTier => _tier;

  void setTier(LumoraTier tier) {
    _tier = tier;
  }

  bool isFeatureEnabled(LumoraFeature feature) {
    switch (_tier) {
      case LumoraTier.proStudio:
        return true;
      case LumoraTier.free:
        return feature == LumoraFeature.manualControls ||
            feature == LumoraFeature.compatibilityExport;
    }
  }
}

/// Builds a privacy-first local JSON device compatibility report without
/// collecting any PII, location, or network identifiers.
class CompatibilityReportExporter {
  static String toPrettyJson({
    required PlatformInfo platformInfo,
    required DeviceCapabilityReport report,
  }) {
    final payload = <String, Object?>{
      'schemaVersion': '1.0.0',
      'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'platform': {
        'os': platformInfo.platform,
        'osVersion': platformInfo.osVersion,
        'contractVersion': platformInfo.contractVersion,
        'engineVersion': platformInfo.engineVersion,
      },
      'deviceModel': report.deviceModel,
      'cameraCount': report.cameras.length,
      'cameras': report.cameras
          .map(
            (c) => <String, Object?>{
              'cameraId': c.cameraId,
              'facing': c.facing,
              'hardwareLevel': c.hardwareLevel,
              'supportsManualSensor': c.supportsManualSensor,
              'supportsManualPostProcessing': c.supportsManualPostProcessing,
              'supportsRaw': c.supportsRaw,
              'supportsLogicalMultiCamera': c.supportsLogicalMultiCamera,
              'flashSupported': c.flashSupported,
              'isoRange': c.isoRange,
              'exposureTimeRangeNs': c.exposureTimeRangeNs,
              'focalLengthsMm': c.focalLengthsMm,
              'targetFpsRanges': c.targetFpsRanges,
            },
          )
          .toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }
}
