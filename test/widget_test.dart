import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumora/camera/camera_contract_v1.dart';
import 'package:lumora/commercial/entitlement_service.dart';
import 'package:lumora/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(LumoraCameraClient.channelName);

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('requests permissions, probes hardware, previews, captures photo and video', (
    tester,
  ) async {
    final calls = <String>[];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'requestPermissions':
              return {'camera': true, 'microphone': true};
            case 'getPlatformInfo':
              return {
                'contractVersion': '1.0.0',
                'platform': 'android',
                'engineVersion': '0.1.0',
                'osVersion': 'Android 15 (API 35)',
              };
            case 'probeCapabilities':
              return {
                'contractVersion': '1.0.0',
                'platform': 'android',
                'deviceModel': 'Test Device',
                'cameras': [
                  {
                    'cameraId': '0',
                    'facing': 'back',
                    'hardwareLevel': 'level_3',
                    'supportsManualSensor': true,
                    'supportsManualPostProcessing': true,
                    'supportsRaw': true,
                    'supportsLogicalMultiCamera': false,
                    'flashSupported': true,
                    'isoRange': [50, 6400],
                    'exposureTimeRangeNs': [10000, 1000000000],
                    'focalLengthsMm': [4.2],
                    'targetFpsRanges': [
                      [30, 30],
                      [60, 60],
                    ],
                  },
                ],
              };
            case 'startPreview':
              return {'textureId': 42, 'width': 1920, 'height': 1080};
            case 'setLut':
            case 'setManualControls':
            case 'setFocusPoint':
            case 'setFlashMode':
            case 'setZoom':
            case 'stopPreview':
            case 'startRecording':
              return null;
            case 'capturePhoto':
              return {
                'originalPath': '/tmp/lumora_original.jpg',
                'width': 4032,
                'height': 3024,
              };
            case 'processPhoto':
              return {
                'originalPath': '/tmp/lumora_original.jpg',
                'processedPath': '/tmp/lumora_original_processed.jpg',
                'sidecarPath': '/tmp/lumora_original.lumora.json',
                'width': 4032,
                'height': 3024,
                'histogram': [0.1, 0.5, 1.0, 0.4],
              };
            case 'stopRecording':
              return {
                'path': '/tmp/lumora_vid.mp4',
                'durationMs': 1500,
              };
            case 'saveToGallery':
              return '/tmp/saved_to_gallery';
            default:
              return null;
          }
        });

    await tester.pumpWidget(const LumoraApp());
    await tester.pumpAndSettle();

    expect(calls.first, 'requestPermissions');
    expect(find.textContaining('Engine v0.1.0'), findsOneWidget);
    expect(find.textContaining('Camera 0 (BACK)'), findsOneWidget);

    await tester.tap(find.text('Viewfinder'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start Preview (BACK)'));
    await tester.pumpAndSettle();
    expect(find.byType(Texture), findsOneWidget);
    expect(find.textContaining('Thermal:'), findsOneWidget);
    expect(find.text('RAW'), findsOneWidget);

    await tester.tap(find.byType(Texture));
    await tester.pumpAndSettle();
    expect(calls, contains('setFocusPoint'));

    await tester.tap(find.text('1.0x'));
    await tester.pumpAndSettle();
    expect(calls, contains('setZoom'));
    expect(find.text('2.0x'), findsOneWidget);

    await tester.tap(find.byTooltip('Toggle Torch'));
    await tester.pumpAndSettle();
    expect(calls, contains('setFlashMode'));

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(calls, contains('setLut'));

    await tester.tap(find.text('Photo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('/tmp/lumora_original.jpg'), findsOneWidget);

    await tester.tap(find.text('Enhance'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('/tmp/lumora_original_processed.jpg'),
      findsOneWidget,
    );

    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    expect(calls, contains('startRecording'));

    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(find.textContaining('/tmp/lumora_vid.mp4'), findsOneWidget);

    await tester.tap(find.text('Media'));
    await tester.pumpAndSettle();
    expect(find.text('VIDEO (1500 ms)'), findsOneWidget);
    expect(find.text('ENHANCED (4032x3024)'), findsOneWidget);

    await tester.tap(find.text('ENHANCED (4032x3024)'));
    await tester.pumpAndSettle();
    expect(find.text('Save to Gallery'), findsOneWidget);
  });

  test('EntitlementService gates pro features and CompatibilityReportExporter outputs valid JSON', () {
    final entitlements = EntitlementService(initialTier: LumoraTier.free);
    expect(entitlements.isFeatureEnabled(LumoraFeature.manualControls), isTrue);
    expect(entitlements.isFeatureEnabled(LumoraFeature.cubeLut3d), isFalse);

    entitlements.setTier(LumoraTier.proStudio);
    expect(entitlements.isFeatureEnabled(LumoraFeature.cubeLut3d), isTrue);
    expect(entitlements.isFeatureEnabled(LumoraFeature.cinematicVideo), isTrue);

    const info = PlatformInfo(
      contractVersion: '1.0.0',
      platform: 'android',
      engineVersion: '0.1.0',
      osVersion: 'Android 15',
    );
    const report = DeviceCapabilityReport(
      contractVersion: '1.0.0',
      platform: 'android',
      deviceModel: 'Test Phone',
      cameras: [],
    );
    final jsonText = CompatibilityReportExporter.toPrettyJson(
      platformInfo: info,
      report: report,
    );
    final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
    expect(decoded['schemaVersion'], '1.0.0');
    expect(decoded['deviceModel'], 'Test Phone');
  });
}
