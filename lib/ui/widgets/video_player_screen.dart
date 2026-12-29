import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/lumora_icons.dart';
import '../../camera/camera_contract_v1.dart';
import '../../core/design/lumora_tokens.dart';

/// Clean, symmetrical LUMORA Cinema Video Player backed by Android hardware
/// SurfaceTexture with unified bottom transport dock and premium typography.
class LumoraVideoPlayerScreen extends StatefulWidget {
  const LumoraVideoPlayerScreen({
    super.key,
    required this.cameraClient,
    required this.videoPath,
    required this.title,
    required this.onSaveToGallery,
  });

  final LumoraCameraClient cameraClient;
  final String videoPath;
  final String title;
  final Future<void> Function() onSaveToGallery;

  @override
  State<LumoraVideoPlayerScreen> createState() =>
      _LumoraVideoPlayerScreenState();
}

class _LumoraVideoPlayerScreenState extends State<LumoraVideoPlayerScreen> {
  VideoTextureSession? _session;
  String? _error;
  bool _playing = true;
  bool _muted = false;
  bool _looping = true;
  double _speed = 1.0;
  bool _showControls = true;
  bool _seeking = false;

  final ValueNotifier<int> _posNotifier = ValueNotifier<int>(0);
  Timer? _pollTimer;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    try {
      final session = await widget.cameraClient.openVideoTexture(
        widget.videoPath,
      );
      if (!mounted) return;
      if (session == null) {
        setState(() => _error = 'Video texture player unavailable.');
        return;
      }
      setState(() => _session = session);
      _startPolling();
      _scheduleAutoHide();
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message ?? 'Failed to open video');
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 100), (_) async {
      if (!mounted || _seeking || _session == null) return;
      final state = await widget.cameraClient.getVideoTexturePosition();
      if (!mounted) return;
      _posNotifier.value = state.positionMs;
      if (state.isPlaying != _playing) {
        setState(() => _playing = state.isPlaying);
      }
    });
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    if (_playing) {
      _hideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && _playing) {
          setState(() => _showControls = false);
        }
      });
    }
  }

  void _toggleControls() {
    HapticFeedback.selectionClick();
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleAutoHide();
  }

  Future<void> _togglePlayPause() async {
    HapticFeedback.lightImpact();
    final next = !_playing;
    setState(() => _playing = next);
    await widget.cameraClient.setVideoTexturePlayback(playing: next);
    _scheduleAutoHide();
  }

  Future<void> _toggleMute() async {
    HapticFeedback.selectionClick();
    final next = !_muted;
    setState(() => _muted = next);
    await widget.cameraClient.setVideoTexturePlayback(muted: next);
    _scheduleAutoHide();
  }

  Future<void> _toggleLoop() async {
    HapticFeedback.selectionClick();
    final next = !_looping;
    setState(() => _looping = next);
    await widget.cameraClient.setVideoTexturePlayback(looping: next);
    _scheduleAutoHide();
  }

  Future<void> _cycleSpeed() async {
    HapticFeedback.selectionClick();
    const speeds = [0.5, 1.0, 1.5, 2.0];
    final idx = speeds.indexWhere((s) => (s - _speed).abs() < 0.05);
    final next = speeds[(idx + 1) % speeds.length];
    setState(() => _speed = next);
    await widget.cameraClient.setVideoTexturePlayback(speed: next);
    _scheduleAutoHide();
  }

  Future<void> _skipBy(int deltaMs) async {
    final session = _session;
    if (session == null) return;
    HapticFeedback.selectionClick();
    final target = (_posNotifier.value + deltaMs).clamp(
      0,
      session.durationMs.clamp(1, 3600000),
    );
    _posNotifier.value = target;
    await widget.cameraClient.seekVideoTexture(target);
    _scheduleAutoHide();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _hideTimer?.cancel();
    _posNotifier.dispose();
    widget.cameraClient.closeVideoTexture();
    super.dispose();
  }

  String _fmtMs(int ms) {
    final total = (ms ~/ 1000).clamp(0, 35999);
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: LumoraColors.ink,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (_error != null)
              Center(
                child: Text(
                  _error!,
                  style: const TextStyle(color: LumoraColors.onInkMuted),
                ),
              )
            else if (session == null)
              const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LumoraIcons.filmSlate,
                      color: LumoraColors.rose,
                      size: 40,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Loading video',
                      style: TextStyle(
                        fontFamily: LumoraText.numberFamily,
                        fontSize: 11,
                        color: LumoraColors.onInkMuted,
                      ),
                    ),
                  ],
                ),
              )
            else
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTap: _togglePlayPause,
                child: InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 4.0,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: session.width / session.height,
                      child: RepaintBoundary(
                        child: Texture(textureId: session.textureId),
                      ),
                    ),
                  ),
                ),
              ),

            // Unified Floating Studio Controls
            IgnorePointer(
              ignoring: !_showControls,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                opacity: _showControls ? 1.0 : 0.0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                    child: Column(
                      children: [
                        // Clean Top Bar
                        Row(
                          children: [
                            _GlassIconCircle(
                              icon: LumoraIcons.arrowLeft,
                              onTap: () => Navigator.of(context).pop(),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: LumoraText.numberFamily,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: LumoraColors.onInkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            _GlassIconCircle(
                              icon: _muted
                                  ? LumoraIcons.speakerSlash
                                  : LumoraIcons.speakerHigh,
                              accent: _muted,
                              onTap: _toggleMute,
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () async {
                                HapticFeedback.lightImpact();
                                await widget.onSaveToGallery();
                              },
                              child: Container(
                                height: 40,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                decoration: BoxDecoration(
                                  gradient: LumoraColors.brand,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LumoraIcons.downloadSimple,
                                      size: 16,
                                      color: LumoraColors.onInk,
                                    ),
                                    SizedBox(width: 5),
                                    Text(
                                      'Save',
                                      style: TextStyle(
                                        fontFamily: LumoraText.numberFamily,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: LumoraColors.onInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        // Center Play/Pause Glass Button
                        if (session != null)
                          GestureDetector(
                            onTap: _togglePlayPause,
                            child: AnimatedScale(
                              duration: const Duration(milliseconds: 180),
                              scale: _playing ? 0.94 : 1.04,
                              child: Container(
                                width: 68,
                                height: 68,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: LumoraColors.inkRaised.withValues(
                                    alpha: 0.80,
                                  ),
                                  border: Border.all(
                                    color: Colors.transparent,
                                    width: 0,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: LumoraColors.rose.withValues(
                                        alpha: 0.22,
                                      ),
                                      blurRadius: 18,
                                    ),
                                  ],
                                ),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  child: Icon(
                                    _playing
                                        ? LumoraIcons.pauseFill
                                        : LumoraIcons.playFill,
                                    key: ValueKey(_playing),
                                    color: LumoraColors.rose,
                                    size: 34,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        const Spacer(),
                        // Symmetrical Bottom Transport Dock
                        if (session != null)
                          Container(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                            decoration: BoxDecoration(
                              color: LumoraColors.inkRaised.withValues(
                                alpha: 0.88,
                              ),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.10),
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ValueListenableBuilder<int>(
                                  valueListenable: _posNotifier,
                                  builder: (context, posMs, _) {
                                    final maxMs = session.durationMs.clamp(
                                      1,
                                      3600000,
                                    );
                                    final cur = posMs.clamp(0, maxMs);
                                    return Row(
                                      children: [
                                        Text(
                                          _fmtMs(cur),
                                          style: const TextStyle(
                                            fontFamily: LumoraText.numberFamily,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: LumoraColors.onInk,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          child: SliderTheme(
                                            data: SliderTheme.of(context).copyWith(
                                              trackHeight: 3.0,
                                              thumbShape:
                                                  const RoundSliderThumbShape(
                                                    enabledThumbRadius: 6.0,
                                                  ),
                                              overlayShape:
                                                  const RoundSliderOverlayShape(
                                                    overlayRadius: 12,
                                                  ),
                                              activeTrackColor:
                                                  LumoraColors.rose,
                                              inactiveTrackColor:
                                                  LumoraColors.inkHigh,
                                              thumbColor: LumoraColors.rose,
                                            ),
                                            child: Slider(
                                              min: 0,
                                              max: maxMs.toDouble(),
                                              value: cur.toDouble(),
                                              onChangeStart: (_) {
                                                _seeking = true;
                                                _hideTimer?.cancel();
                                              },
                                              onChanged: (v) {
                                                _posNotifier.value = v.round();
                                              },
                                              onChangeEnd: (v) async {
                                                await widget.cameraClient
                                                    .seekVideoTexture(
                                                      v.round(),
                                                    );
                                                _seeking = false;
                                                _scheduleAutoHide();
                                              },
                                            ),
                                          ),
                                        ),
                                        Text(
                                          _fmtMs(maxMs),
                                          style: const TextStyle(
                                            fontFamily: LumoraText.numberFamily,
                                            fontSize: 11.5,
                                            color: LumoraColors.onInkMuted,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _DockAction(
                                        icon: LumoraIcons.clockCounterClockwise,
                                        label: '-5s',
                                        active: false,
                                        onTap: () => _skipBy(-5000),
                                      ),
                                    ),
                                    Expanded(
                                      child: _DockAction(
                                        icon: LumoraIcons.gauge,
                                        label: '${_speed}x',
                                        active: (_speed - 1.0).abs() > 0.05,
                                        onTap: _cycleSpeed,
                                      ),
                                    ),
                                    Expanded(
                                      child: _DockAction(
                                        icon: LumoraIcons.repeat,
                                        label: _looping ? 'Loop' : 'Once',
                                        active: _looping,
                                        onTap: _toggleLoop,
                                      ),
                                    ),
                                    Expanded(
                                      child: _DockAction(
                                        icon: LumoraIcons.clockClockwise,
                                        label: '+5s',
                                        active: false,
                                        onTap: () => _skipBy(5000),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassIconCircle extends StatelessWidget {
  const _GlassIconCircle({
    required this.icon,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: LumoraColors.inkRaised.withValues(alpha: 0.78),
          border: Border.all(
            color: accent
                ? LumoraColors.recording.withValues(alpha: 0.6)
                : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Icon(
          icon,
          size: 19,
          color: accent ? LumoraColors.recording : LumoraColors.onInk,
        ),
      ),
    );
  }
}

class _DockAction extends StatelessWidget {
  const _DockAction({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? LumoraColors.rose : LumoraColors.onInkMuted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontFamily: LumoraText.numberFamily,
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
