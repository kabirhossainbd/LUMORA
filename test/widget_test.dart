import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumora/camera/camera_contract_v1.dart';
import 'package:lumora/commercial/entitlement_service.dart';
import 'package:lumora/main.dart';
import 'package:lumora/ui/widgets/pro_wheel.dart';
import 'package:lumora/ui/widgets/shutter_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(LumoraCameraClient.channelName);

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('LUMORA flagship UI auto-previews, focuses, shoots photo/video, opens Pro Controls & Settings', (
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
              return {'textureId': 42, 'width': 1080, 'height': 1920};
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

    expect(find.text('Capture. Create. Inspire.'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(calls.where((c) => c != 'listSessionMedia'), isEmpty);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Get Started'), findsOneWidget);

    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();

    expect(find.text('Open Camera'), findsOneWidget);
    await tester.tap(find.text('Open Camera'));
    await tester.pumpAndSettle();

    expect(calls, contains('requestPermissions'));
    expect(find.text('LUMORA'), findsOneWidget);
    expect(find.text('PRO'), findsOneWidget);
    expect(find.byType(Texture), findsOneWidget);

    await tester.tap(find.byType(Texture));
    await tester.pumpAndSettle();
    expect(calls, contains('setFocusPoint'));

    await tester.tap(find.text('2x'));
    await tester.pumpAndSettle();
    expect(calls, contains('setZoom'));

    await tester.tap(find.byTooltip('Toggle Torch'));
    await tester.pumpAndSettle();
    expect(calls, contains('setFlashMode'));

    await tester.tap(find.text('Warm Cinema'));
    await tester.pumpAndSettle();
    expect(calls, contains('setLut'));

    // Capture photo via shutter button
    await tester.tap(find.byType(LumoraShutterButton));
    await tester.pumpAndSettle();
    expect(calls, contains('capturePhoto'));

    // Switch to Video mode and record/stop
    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();
    expect(find.text('1080P'), findsOneWidget);
    expect(find.text('30FPS'), findsOneWidget);
    expect(find.text('16M'), findsOneWidget);
    expect(find.text('H.264'), findsOneWidget);
    expect(find.text('MIC'), findsOneWidget);

    await tester.tap(find.text('PRO').last);
    await tester.pumpAndSettle();
    expect(find.byType(LumoraProWheel), findsOneWidget);
    await tester.tap(find.text('PRO').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byType(LumoraShutterButton));
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, contains('startRecording'));
    await tester.tap(find.text('PAUSE'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, contains('pauseRecording'));
    expect(find.text('RESUME'), findsOneWidget);
    await tester.tap(find.text('RESUME'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, contains('resumeRecording'));
    await tester.tap(find.text('MIC'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, contains('setRecordingMuted'));
    expect(find.text('MUTE'), findsOneWidget);
    await tester.tap(find.byType(LumoraShutterButton));
    await tester.pumpAndSettle();
    expect(calls, contains('stopRecording'));

    // Losing the camera saves the recording and shows a notice until it returns
    Future<void> sendCameraState(String state) async {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            LumoraCameraClient.telemetryChannelName,
            const StandardMethodCodec().encodeSuccessEnvelope({
              'level': 'nominal',
              'isThrottlingRecommended': false,
              'cameraState': state,
            }),
            (_) {},
          );
      await tester.pump();
      await tester.pump();
    }

    int stops() => calls.where((c) => c == 'stopRecording').length;
    final stopsBefore = stops();
    await sendCameraState('lost');
    expect(find.text('Reconnecting camera…'), findsOneWidget);
    expect(stops(), stopsBefore);
    await sendCameraState('recovered');

    await tester.tap(find.byType(LumoraShutterButton));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('PAUSE'), findsOneWidget);
    await sendCameraState('lost');
    await tester.pump(const Duration(milliseconds: 300));
    expect(stops(), stopsBefore + 1);
    expect(find.text('PAUSE'), findsNothing);
    await sendCameraState('recovered');
    expect(find.text('Reconnecting camera…'), findsNothing);

    // Toggle inline Pro Wheel (unobstructed live view)
    await tester.tap(find.byTooltip('Pro Controls'));
    await tester.pumpAndSettle();
    expect(find.byType(LumoraProWheel), findsOneWidget);
    await tester.tap(find.text('AUTO'));
    await tester.pumpAndSettle();
    expect(calls, contains('setManualControls'));

    // Open Media sheet
    await tester.tap(find.byKey(const Key('media_library_button')));
    await tester.pumpAndSettle();
    expect(find.text('Session Media (3)'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // Open Settings screen
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('CAPTURE & VIDEO'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Open Mode Selector sheet
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Select Mode'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    // Open Premium screen
    await tester.tap(find.text('PRO').first);
    await tester.pumpAndSettle();
    expect(find.text('LUMORA Pro'), findsOneWidget);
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

  test('CameraCapability only offers recordable video combinations', () {
    final cam = CameraCapability.fromMap({
      'cameraId': '0',
      'targetFpsRanges': [
        [30, 30],
        [60, 60],
      ],
      'videoProfiles': [
        {
          'width': 2560,
          'height': 1440,
          'fps': 30,
          'avc': true,
          'hevc': true,
          'maxBitrate': 30000000,
        },
        {'width': 1920, 'height': 1080, 'fps': 30, 'avc': true, 'hevc': true},
        {'width': 1920, 'height': 1080, 'fps': 60, 'avc': false, 'hevc': true},
      ],
    });
    const fullHd = VideoResolution.fullHd;
    const quadHd = VideoResolution.quadHd;
    expect(cam.videoResolutions, [fullHd, quadHd]);
    expect(cam.videoFrameRates(quadHd), [30]);
    expect(cam.videoFrameRates(fullHd), [30, 60]);
    expect(cam.maxVideoBitrate(quadHd), 30000000);
    expect(cam.maxVideoBitrate(fullHd), isNull);
    expect(cam.supportsVideo(fullHd, 60, codecHevc: false), isFalse);
    expect(cam.supportsVideo(fullHd, 60, codecHevc: true), isTrue);

    final legacy = CameraCapability.fromMap({'cameraId': '1'});
    expect(legacy.videoResolutions, [fullHd]);
    expect(legacy.videoFrameRates(fullHd), contains(30));
  });

  test('RecordedVideo describes the measured output', () {
    final video = RecordedVideo.fromMap({
      'path': '/a.mp4',
      'durationMs': 1000,
      'width': 3840,
      'height': 2160,
      'fps': 29.97,
      'codec': 'hevc',
    });
    expect(video.specLabel, '4K • 29.97 fps • HEVC');
    expect(RecordedVideo.fromMap({'path': '/a.mp4'}).specLabel, isNull);
  });
}
