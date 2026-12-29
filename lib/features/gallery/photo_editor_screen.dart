import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/lumora_icons.dart';
import '../../camera/camera_contract_v1.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';
import '../looks/look_widgets.dart';
import 'photo_viewer_screen.dart';
import 'session_media.dart';

/// Renders a small version of an edit and returns its file, or null if that failed.
typedef EditPreview = Future<String?> Function(
  String sourcePath,
  ImageEditRecipe recipe,
  int lookIndex,
);

/// Renders and stores the full-size edit. Returns false if that failed.
typedef EditSave = Future<bool> Function(
  SessionMediaItem item,
  ImageEditRecipe recipe,
  int lookIndex,
);

enum _Tool {
  looks('Looks', LumoraIcons.sparkle),
  exposure('Light', LumoraIcons.sun, -2, 2),
  contrast('Contrast', LumoraIcons.circleHalf, -0.5, 0.8),
  highlights('Highlights', LumoraIcons.sunHorizon, -1, 1),
  shadows('Shadows', LumoraIcons.moon, -0.5, 0.8),
  warmth('Warmth', LumoraIcons.thermometerSimple, 2800, 8200, 5500),
  tint('Tint', LumoraIcons.palette, -0.5, 0.5),
  smooth('Smooth', LumoraIcons.drop, 0, 1),
  sharpen('Sharpen', LumoraIcons.triangle, 0, 1);

  const _Tool(
    this.label,
    this.icon, [
    this.min = 0,
    this.max = 1,
    this.neutral = 0,
  ]);

  final String label;
  final IconData icon;
  final double min;
  final double max;
  final double neutral;
}

class LumoraPhotoEditor extends StatefulWidget {
  const LumoraPhotoEditor({
    super.key,
    required this.item,
    required this.onPreview,
    required this.onSave,
  });

  final SessionMediaItem item;
  final EditPreview onPreview;
  final EditSave onSave;

  @override
  State<LumoraPhotoEditor> createState() => _LumoraPhotoEditorState();
}

class _LumoraPhotoEditorState extends State<LumoraPhotoEditor> {
  static const Map<_Tool, double> _auto = {
    _Tool.contrast: 0.15,
    _Tool.highlights: -0.2,
    _Tool.shadows: 0.2,
    _Tool.smooth: 0.2,
    _Tool.sharpen: 0.2,
  };

  late final String _source = editSourceOf(widget.item);
  late final Map<_Tool, double> _values = _initialValues();
  late int _look = widget.item.lookIndex;
  late int _turns = widget.item.recipe?.rotationQuarterTurns ?? 0;
  _Tool _tool = _Tool.looks;
  bool _changed = false;
  bool _saving = false;
  bool _showOriginal = false;

  Uint8List? _rendered;
  Timer? _debounce;
  bool _rendering = false;
  bool _renderAgain = false;

  @override
  void initState() {
    super.initState();
    if (widget.item.recipe != null) _schedule(Duration.zero);
  }

  Map<_Tool, double> _initialValues() {
    final r = widget.item.recipe;
    return {
      for (final tool in _Tool.values) tool: tool.neutral,
      _Tool.looks: 1,
      if (r != null) ...{
        _Tool.looks: r.lutIntensity > 0 ? r.lutIntensity : 1,
        _Tool.exposure: r.exposureEv,
        _Tool.contrast: r.contrast,
        _Tool.highlights: r.highlights,
        _Tool.shadows: r.shadows,
        _Tool.warmth: r.wbKelvin,
        _Tool.tint: r.wbTint,
        _Tool.smooth: r.denoiseStrength,
        _Tool.sharpen: r.sharpenAmount,
      },
    };
  }

  ImageEditRecipe _recipe({int maxEdge = 0}) => ImageEditRecipe(
    exposureEv: _values[_Tool.exposure]!,
    contrast: _values[_Tool.contrast]!,
    highlights: _values[_Tool.highlights]!,
    shadows: _values[_Tool.shadows]!,
    wbKelvin: _values[_Tool.warmth]!,
    wbTint: _values[_Tool.tint]!,
    denoiseStrength: _values[_Tool.smooth]!,
    sharpenAmount: _values[_Tool.sharpen]!,
    lutIntensity: _look == 0 ? 0 : _values[_Tool.looks]!,
    maxEdge: maxEdge,
    rotationQuarterTurns: _turns,
  );

  void _change(VoidCallback change) {
    setState(() {
      change();
      _changed = true;
    });
    _schedule(const Duration(milliseconds: 60));
  }

  void _schedule(Duration delay) {
    // Not started again while it runs, so the photo follows during a long drag too.
    if (_debounce?.isActive ?? false) return;
    _debounce = Timer(delay, _render);
  }

  /// One render at a time; changes made meanwhile are drawn right after it.
  Future<void> _render() async {
    if (_rendering) {
      _renderAgain = true;
      return;
    }
    _rendering = true;
    final path = await widget.onPreview(_source, _recipe(maxEdge: 960), _look);
    // Every preview has the same file name, so it is shown from memory.
    final bytes = path == null ? null : await File(path).readAsBytes();
    _rendering = false;
    if (!mounted) return;
    if (bytes != null) setState(() => _rendered = bytes);
    if (_renderAgain) {
      _renderAgain = false;
      unawaited(_render());
    }
  }

  void _reset() => _change(() {
    for (final tool in _Tool.values) {
      _values[tool] = tool.neutral;
    }
    _values[_Tool.looks] = 1;
    _look = 0;
    _turns = 0;
  });

  Future<void> _save() async {
    _debounce?.cancel();
    setState(() => _saving = true);
    final saved = await widget.onSave(widget.item, _recipe(), _look);
    if (!mounted) return;
    if (saved) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop();
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save this edit. Please try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _close() async {
    if (_saving) return;
    final leave =
        !_changed ||
        await confirmLumora(
          context,
          title: 'Discard changes?',
          message: 'Your edit is not saved yet.',
          action: 'Discard',
        );
    if (leave && mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  String _format(double v) => switch (_tool) {
    _Tool.warmth => '${v.round()}K',
    _Tool.exposure => '${v > 0.04 ? '+' : ''}${v.toStringAsFixed(1)}',
    _ => '${v > 0.004 && _tool.min < 0 ? '+' : ''}${(v * 100).round()}',
  };

  @override
  Widget build(BuildContext context) => Theme(
    data: buildLumoraTheme(brightness: Brightness.dark),
    child: PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                _header(),
                Expanded(child: _picture()),
                _controls(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 16, 8),
    child: Row(
      children: [
        LumoraInkButton(icon: LumoraIcons.x, label: 'Close', onTap: _close),
        LumoraInkButton(
          icon: LumoraIcons.arrowCounterClockwise,
          label: 'Reset all',
          onTap: _saving ? null : _reset,
        ),
        LumoraInkButton(
          icon: LumoraIcons.arrowClockwise,
          label: 'Rotate',
          onTap: _saving
              ? null
              : () => _change(() => _turns = (_turns + 1) % 4),
        ),
        LumoraInkButton(
          icon: LumoraIcons.magicWand,
          label: 'Auto',
          onTap: _saving ? null : () => _change(() => _values.addAll(_auto)),
        ),
        const Spacer(),
        SizedBox(
          height: 44,
          child: LumoraButton(
            label: 'Save',
            busy: _saving,
            onPressed: _changed ? _save : null,
          ),
        ),
      ],
    ),
  );

  Widget _picture() {
    final shown = _showOriginal ? null : _rendered;
    final original = FileImage(
      File(
        _showOriginal || widget.item.recipe == null
            ? _source
            : widget.item.path,
      ),
    );
    return Listener(
      onPointerDown: (_) => setState(() => _showOriginal = true),
      onPointerUp: (_) => setState(() => _showOriginal = false),
      onPointerCancel: (_) => setState(() => _showOriginal = false),
      // Fills the space; otherwise the picture would shrink to the size of the label.
      child: SizedBox.expand(
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: _saving ? 0.45 : 1,
                duration: LumoraMotion.normal,
                child: shown == null
                    ? Image(
                        image: ResizeImage(original, height: 1600),
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const Center(
                          child: Text(
                            'This photo cannot be opened.',
                            style: LumoraText.body,
                          ),
                        ),
                      )
                    : Image.memory(
                        shown,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AnimatedOpacity(
                opacity: _showOriginal && _changed ? 1 : 0,
                duration: LumoraMotion.quick,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: LumoraColors.veilStrong,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Text('Original', style: LumoraText.label),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls() => AbsorbPointer(
    absorbing: _saving,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        AnimatedSize(
          duration: LumoraMotion.normal,
          curve: LumoraMotion.enter,
          alignment: Alignment.bottomCenter,
          child: _tool == _Tool.looks
              ? LookStrip(
                  selected: _look,
                  image: FileImage(File(_source)),
                  onSelected: (i) => _change(() => _look = i),
                )
              : const SizedBox(width: double.infinity),
        ),
        SizedBox(
          height: LumoraSlider.height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _tool == _Tool.looks && _look == 0
                ? const Center(
                    child: Text(
                      'Hold the photo to see the original',
                      style: TextStyle(
                        fontFamily: LumoraText.family,
                        fontSize: 12.5,
                        color: LumoraColors.onInkMuted,
                      ),
                    ),
                  )
                : LumoraSlider(
                    label: _tool.label,
                    value: _values[_tool]!,
                    min: _tool.min,
                    max: _tool.max,
                    neutral: _tool.neutral,
                    format: _format,
                    onChanged: (v) => _change(() => _values[_tool] = v),
                  ),
          ),
        ),
        SizedBox(
          height: 92,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final tool in _Tool.values)
                _ToolButton(
                  tool: tool,
                  selected: tool == _tool,
                  amount: tool == _Tool.looks
                      ? (_look == 0 ? 0 : _values[tool]!)
                      : _amount(tool),
                  onTap: () => setState(() => _tool = tool),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  /// How far a tool is from neutral, from -1 to 1.
  double _amount(_Tool tool) {
    final offset = _values[tool]! - tool.neutral;
    final reach = offset < 0
        ? tool.neutral - tool.min
        : tool.max - tool.neutral;
    return reach == 0 ? 0 : offset / reach;
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.tool,
    required this.selected,
    required this.amount,
    required this.onTap,
  });

  final _Tool tool;
  final bool selected;
  final double amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LumoraPress(
    onTap: onTap,
    child: SizedBox(
      width: 74,
      child: Column(
        children: [
          const SizedBox(height: 6),
          CustomPaint(
            foregroundPainter: _RingPainter(amount),
            child: AnimatedContainer(
              duration: LumoraMotion.normal,
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: selected ? Colors.white : LumoraColors.inkRaised,
                shape: BoxShape.circle,
              ),
              child: Icon(
                tool.icon,
                size: 22,
                color: selected ? LumoraColors.onPaper : Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            tool.label,
            maxLines: 1,
            style: LumoraText.small.copyWith(
              color: selected ? Colors.white : LumoraColors.onInkMuted,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Shows at a glance which tools are in use, and how much.
class _RingPainter extends CustomPainter {
  const _RingPainter(this.amount);

  final double amount;

  @override
  void paint(Canvas canvas, Size size) {
    if (amount.abs() < 0.01) return;
    canvas.drawArc(
      (Offset.zero & size).deflate(1.25),
      -math.pi / 2,
      amount.clamp(-1.0, 1.0) * 2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = LumoraColors.rose,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.amount != amount;
}
