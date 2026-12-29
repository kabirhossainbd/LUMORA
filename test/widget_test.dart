import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumora/camera/camera_contract_v1.dart';
import 'package:lumora/commercial/entitlement_service.dart';
import 'package:lumora/core/components/lumora_components.dart';
import 'package:lumora/features/gallery/session_media.dart';
import 'package:lumora/main.dart';
import 'package:lumora/ui/widgets/pro_wheel.dart';
import 'package:lumora/ui/widgets/shutter_button.dart';
import 'package:lumora/ui/widgets/zoom_arc_wheel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(LumoraCameraClient.channelName);
  const telemetry = MethodChannel(LumoraCameraClient.telemetryChannelName);

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(telemetry, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'The whole app works from the intro to photo, video, gallery, editor and settings',
    (tester) async {
      final calls = <String>[];
      Map<Object?, Object?> beauty = {};
      Object? frame;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            if (call.method == 'setBeauty') beauty = call.arguments as Map;
            if (call.method == 'setFrame') {
              frame = (call.arguments as Map)['png'];
            }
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
                  'originalPath': '/tmp/lumora_${calls.length}.jpg',
                  'width': 4032,
                  'height': 3024,
                };
              case 'processPhoto':
                final source =
                    (call.arguments as Map)['originalPath'] as String;
                return {
                  'originalPath': source,
                  'processedPath': source.replaceFirst(
                    '.jpg',
                    '_processed.jpg',
                  ),
                  'sidecarPath': '/tmp/lumora_original.lumora.json',
                  'width': 4032,
                  'height': 3024,
                  'histogram': [0.1, 0.5, 1.0, 0.4],
                };
              case 'stopRecording':
                return {
                  'path': '/tmp/lumora_${calls.length}.mp4',
                  'durationMs': 1500,
                };
              case 'saveToGallery':
                return '/tmp/saved_to_gallery';
              default:
                return null;
            }
          });

      // Endless demo animations would keep pumpAndSettle waiting.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      // A small phone: 360 x 800.
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      int count(String method) => calls.where((c) => c == method).length;

      await tester.pumpWidget(const LumoraApp());
      await tester.pumpAndSettle();

      // Intro
      expect(find.text('See the look first'), findsOneWidget);
      expect(calls.where((c) => c != 'listSessionMedia'), isEmpty);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(calls, contains('setOnboardingSeen'));

      // Home to camera
      expect(find.text('Recent'), findsOneWidget);
      expect(calls, isNot(contains('requestPermissions')));
      await tester.tap(find.byTooltip('Open Camera'));
      await tester.pumpAndSettle();
      expect(calls, contains('requestPermissions'));
      expect(find.byType(Texture), findsOneWidget);

      // Focus, zoom and light
      await tester.tap(find.byType(Texture));
      await tester.pumpAndSettle();
      expect(calls, contains('setFocusPoint'));
      expect(calls, isNot(contains('setZoom')));
      await tester.tap(find.text('2'));
      await tester.pumpAndSettle();
      expect(calls, contains('setZoom'));
      expect(find.text('2×'), findsOneWidget);
      await tester.tap(find.text('2×'));
      await tester.pumpAndSettle();
      expect(find.byType(LumoraZoomArcWheel), findsOneWidget);
      await tester.tap(find.byTooltip('Light'));
      await tester.pumpAndSettle();
      expect(calls, contains('setFlashMode'));

      // Beauty
      await tester.tap(find.text('Beauty'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(LumoraSlider), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(beauty['smooth'], greaterThan(0));
      await tester.tap(find.text('Bright'));
      await tester.pumpAndSettle();
      expect(beauty['brightAll'], isFalse);
      await tester.tap(find.text('Whole photo'));
      await tester.pumpAndSettle();
      expect(beauty['brightAll'], isTrue);
      expect(find.text('Show your face to the camera'), findsNothing);
      await tester.tap(find.text('Shape'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eyes'));
      await tester.pumpAndSettle();
      expect(beauty['eyes'], 0.4);
      expect(find.text('Show your face to the camera'), findsOneWidget);
      await tester.tap(find.text('Makeup'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Lipstick color 4'));
      await tester.pumpAndSettle();
      expect(beauty['lipstick'], 0.7);
      expect(beauty['lipColor'], 0xFFA0184F);
      await tester.tap(find.byTooltip('Reset'));
      await tester.pumpAndSettle();
      expect(beauty['lipstick'], 0);
      expect(beauty['eyes'], 0.4);
      await tester.tap(find.text('Filter'));
      await tester.pumpAndSettle();
      expect(find.text('Rosy'), findsOneWidget);
      await tester.tap(find.text('Frame'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('White'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();
      expect((frame! as Uint8List).sublist(1, 4), 'PNG'.codeUnits);
      await tester.runAsync(() async {
        await tester.tap(find.text('None'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(frame, isNull);

      // A photo without a look is saved as it is
      await tester.tap(find.byType(LumoraShutterButton));
      await tester.pumpAndSettle();
      expect(count('capturePhoto'), 1);
      expect(calls, isNot(contains('processPhoto')));
      expect(count('saveToGallery'), 1);

      // A look is drawn into the saved photo
      await tester.tap(find.text('Looks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Peach'));
      await tester.pumpAndSettle();
      expect(calls, contains('setLut'));
      await tester.tap(find.byType(LumoraShutterButton));
      await tester.pumpAndSettle();
      expect(count('capturePhoto'), 2);
      expect(count('processPhoto'), 1);
      expect(count('saveToGallery'), 2);

      // Video settings
      await tester.tap(find.text('Video'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1080p 30'));
      await tester.pumpAndSettle();
      expect(find.text('16 Mbps'), findsOneWidget);
      expect(find.text('H.264'), findsOneWidget);
      await tester.tap(find.text('60 fps'));
      await tester.pumpAndSettle();
      expect(find.text('1080p 60'), findsOneWidget);

      // Record, pause, mute, stop
      await tester.tap(find.byType(LumoraShutterButton));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(calls, contains('startRecording'));
      await tester.tap(find.text('Pause'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls, contains('pauseRecording'));
      await tester.tap(find.text('Resume'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls, contains('resumeRecording'));
      await tester.tap(find.text('Mute'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls, contains('setRecordingMuted'));
      expect(find.text('Unmute'), findsOneWidget);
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

      final stopsBefore = count('stopRecording');
      await sendCameraState('lost');
      expect(find.text('Reconnecting camera…'), findsOneWidget);
      expect(count('stopRecording'), stopsBefore);
      await sendCameraState('recovered');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(LumoraShutterButton));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Pause'), findsOneWidget);
      await sendCameraState('lost');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(count('stopRecording'), stopsBefore + 1);
      expect(find.text('Pause'), findsNothing);
      await sendCameraState('recovered');
      expect(find.text('Reconnecting camera…'), findsNothing);
      await tester.pumpAndSettle();

      // Swiping the picture changes the mode; Pro opens the manual wheel
      await tester.fling(find.byType(Texture), const Offset(-200, 0), 800);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Self-timer'), findsOneWidget);
      await tester.tap(find.byTooltip('More tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual'));
      await tester.pumpAndSettle();
      expect(find.byType(LumoraProWheel), findsOneWidget);
      await tester.tap(find.text('Auto'));
      await tester.pumpAndSettle();
      expect(calls, contains('setManualControls'));

      // Gallery: two photos and two videos
      await tester.tap(find.byTooltip('Gallery'));
      await tester.pumpAndSettle();
      expect(find.byType(MediaThumb), findsNWidgets(4));
      await tester.tap(find.text('Photos'));
      await tester.pumpAndSettle();
      expect(find.byType(MediaThumb), findsNWidgets(2));

      // Viewer, editor and its unsaved-changes question
      await tester.tap(find.byType(MediaThumb).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contrast'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(LumoraSlider), const Offset(60, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      final edits = count('processPhoto');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(count('processPhoto'), edits + 1);
      expect(find.text('Contrast'), findsNothing);

      // Delete asks first
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('deleteMediaFile')));
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(calls, contains('deleteMediaFile'));
      await tester.tap(find.byTooltip('Back').last);
      await tester.pumpAndSettle();
      expect(find.byType(MediaThumb), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Settings and Pro
      await tester.tap(find.byTooltip('More tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Viewfinder'), findsOneWidget);
      await tester.tap(find.text('LUMORA Pro'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn Pro off'));
      await tester.pumpAndSettle();
      expect(find.text('Turn Pro on'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Without Pro, a look leads to the Pro page
      await tester.tap(find.text('Looks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Peach'));
      await tester.pumpAndSettle();
      expect(find.text('Turn Pro on'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Back home
      await tester.tap(find.byTooltip('Home'));
      await tester.pumpAndSettle();
      expect(find.text('Recent'), findsOneWidget);
      expect(calls, contains('stopPreview'));
    },
  );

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
