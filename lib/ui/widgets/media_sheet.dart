import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../camera/camera_contract_v1.dart';
import '../../camera/lut_presets.dart';
import '../lumora_theme.dart';

class SessionMediaItem {
  const SessionMediaItem({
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

typedef EnhancePhotoCallback = Future<SessionMediaItem?> Function(
  String originalPath,
  ImageEditRecipe recipe,
  String? cubeText,
);

class LumoraGalleryScreen extends StatefulWidget {
  const LumoraGalleryScreen({
    super.key,
    required this.items,
    required this.onSaveToGallery,
    this.onEnhanceWithRecipe,
  });

  final List<SessionMediaItem> items;
  final Future<void> Function(SessionMediaItem) onSaveToGallery;
  final EnhancePhotoCallback? onEnhanceWithRecipe;

  @override
  State<LumoraGalleryScreen> createState() => _LumoraGalleryScreenState();
}

class _LumoraGalleryScreenState extends State<LumoraGalleryScreen> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.items.where((item) {
      if (_filter == 'photos') return !item.isVideo;
      if (_filter == 'videos') return item.isVideo;
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: LumoraColors.obsidian,
      appBar: AppBar(
        backgroundColor: LumoraColors.obsidian,
        surfaceTintColor: Colors.transparent,
        title: Text('Media Gallery (${filtered.length})'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                for (final entry in const [
                  ('all', 'All'),
                  ('photos', 'Photos'),
                  ('videos', 'Videos'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(entry.$2),
                      selected: _filter == entry.$1,
                      onSelected: (_) => setState(() => _filter = entry.$1),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: LumoraColors.hairline),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      'No captures yet in this category.',
                      style: TextStyle(color: LumoraColors.textSecondary),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(16),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (ctx, index) {
                      final item = filtered[index];
                      final file = File(item.path);
                      return InkWell(
                        onTap: item.isVideo
                            ? () => widget.onSaveToGallery(item)
                            : () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => _DarkroomGalleryEditorPage(
                                      initialItem: item,
                                      indexLabel:
                                          '${index + 1}/${filtered.length}',
                                      onSaveToGallery: widget.onSaveToGallery,
                                      onEnhanceWithRecipe:
                                          widget.onEnhanceWithRecipe,
                                    ),
                                  ),
                                );
                              },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: (!item.isVideo && file.existsSync())
                              ? Image.file(file, fit: BoxFit.cover)
                              : Container(
                                  color: LumoraColors.surfaceElevated,
                                  child: Icon(
                                    item.isVideo
                                        ? Icons.videocam_rounded
                                        : Icons.photo_rounded,
                                    color: LumoraColors.gold,
                                  ),
                                ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

void showLumoraMediaSheet(
  BuildContext context, {
  required List<SessionMediaItem> items,
  required Future<void> Function(SessionMediaItem) onSaveToGallery,
  EnhancePhotoCallback? onEnhanceWithRecipe,
}) {
  var filter = 'all'; // all | photos | videos
  var isGrid = false;
  final favorites = <String>{};

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: LumoraColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final filtered = items.where((item) {
          if (filter == 'photos') return !item.isVideo;
          if (filter == 'videos') return item.isVideo;
          return true;
        }).toList();

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.68,
          maxChildSize: 0.92,
          minChildSize: 0.4,
          builder: (ctx, scrollController) => Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: LumoraColors.hairline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Session Media (${filtered.length})',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: () =>
                              setSheetState(() => isGrid = !isGrid),
                          icon: Icon(
                            isGrid
                                ? Icons.view_list_rounded
                                : Icons.grid_view_rounded,
                          ),
                          tooltip: 'Toggle Grid',
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    for (final entry in const [
                      ('all', 'All'),
                      ('photos', 'Photos'),
                      ('videos', 'Videos'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(entry.$2),
                          selected: filter == entry.$1,
                          onSelected: (_) =>
                              setSheetState(() => filter = entry.$1),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, color: LumoraColors.hairline),
              Expanded(
                child: filtered.isEmpty
                    ? const Center(
                        child: Text(
                          'No captures yet in this category.',
                          style: TextStyle(color: LumoraColors.textSecondary),
                        ),
                      )
                    : isGrid
                        ? GridView.builder(
                            controller: scrollController,
                            padding: const EdgeInsets.all(16),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                            ),
                            itemCount: filtered.length,
                            itemBuilder: (ctx, index) {
                              final item = filtered[index];
                              final file = File(item.path);
                              return InkWell(
                                onTap: item.isVideo
                                    ? null
                                    : () {
                                        Navigator.of(ctx).pop();
                                        Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                _DarkroomGalleryEditorPage(
                                              initialItem: item,
                                              indexLabel:
                                                  '${index + 1}/${filtered.length}',
                                              onSaveToGallery: onSaveToGallery,
                                              onEnhanceWithRecipe:
                                                  onEnhanceWithRecipe,
                                            ),
                                          ),
                                        );
                                      },
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: (!item.isVideo && file.existsSync())
                                      ? Image.file(file, fit: BoxFit.cover)
                                      : Container(
                                          color: LumoraColors.surfaceElevated,
                                          child: Icon(
                                            item.isVideo
                                                ? Icons.videocam_rounded
                                                : Icons.photo_rounded,
                                            color: LumoraColors.gold,
                                          ),
                                        ),
                                ),
                              );
                            },
                          )
                        : ListView.separated(
                            controller: scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (ctx, index) {
                              final item = filtered[index];
                              final isFav = favorites.contains(item.path);
                              return Material(
                                color: LumoraColors.surfaceElevated,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: const BorderSide(
                                    color: LumoraColors.hairline,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: LumoraColors.goldSoft,
                                    foregroundColor: LumoraColors.gold,
                                    child: Icon(
                                      item.isVideo
                                          ? Icons.videocam_rounded
                                          : item.originalPath != null
                                              ? Icons.auto_fix_high_rounded
                                              : Icons.photo_rounded,
                                    ),
                                  ),
                                  title: Text(
                                    item.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  subtitle: Text(
                                    item.path,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: LumoraColors.textSecondary,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: Icon(
                                          isFav
                                              ? Icons.favorite
                                              : Icons.favorite_border,
                                          color: isFav
                                              ? LumoraColors.crimson
                                              : LumoraColors.textSecondary,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          setSheetState(() {
                                            if (isFav) {
                                              favorites.remove(item.path);
                                            } else {
                                              favorites.add(item.path);
                                            }
                                          });
                                        },
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.download_rounded,
                                          size: 20,
                                        ),
                                        tooltip: 'Save to Gallery',
                                        onPressed: () => onSaveToGallery(item),
                                      ),
                                    ],
                                  ),
                                  onTap: item.isVideo
                                      ? null
                                      : () {
                                          Navigator.of(ctx).pop();
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  _DarkroomGalleryEditorPage(
                                                initialItem: item,
                                                indexLabel:
                                                    '${index + 1}/${filtered.length}',
                                                onSaveToGallery:
                                                    onSaveToGallery,
                                                onEnhanceWithRecipe:
                                                    onEnhanceWithRecipe,
                                              ),
                                            ),
                                          );
                                        },
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _DarkroomGalleryEditorPage extends StatefulWidget {
  const _DarkroomGalleryEditorPage({
    required this.initialItem,
    required this.indexLabel,
    required this.onSaveToGallery,
    this.onEnhanceWithRecipe,
  });

  final SessionMediaItem initialItem;
  final String indexLabel;
  final Future<void> Function(SessionMediaItem) onSaveToGallery;
  final EnhancePhotoCallback? onEnhanceWithRecipe;

  @override
  State<_DarkroomGalleryEditorPage> createState() =>
      _DarkroomGalleryEditorPageState();
}

class _DarkroomGalleryEditorPageState extends State<_DarkroomGalleryEditorPage> {
  late SessionMediaItem _item = widget.initialItem;
  bool _showOriginal = false;
  bool _editMode = false;
  bool _processing = false;

  double _exposureEv = 0.0;
  double _contrast = 0.15;
  double _highlights = -0.20;
  double _shadows = 0.20;
  double _denoise = 0.25;
  double _sharpen = 0.20;
  int _lutIndex = 0;

  void _resetEdits() {
    HapticFeedback.selectionClick();
    setState(() {
      _exposureEv = 0.0;
      _contrast = 0.0;
      _highlights = 0.0;
      _shadows = 0.0;
      _denoise = 0.0;
      _sharpen = 0.0;
      _lutIndex = 0;
    });
  }

  Future<void> _applyAndSave() async {
    final enhance = widget.onEnhanceWithRecipe;
    if (enhance == null) return;
    final sourcePath = _item.originalPath ?? _item.path;
    if (sourcePath.endsWith('.dng')) return;

    setState(() => _processing = true);
    final preset = lumoraLutPresets[_lutIndex];
    final result = await enhance(
      sourcePath,
      ImageEditRecipe(
        exposureEv: _exposureEv,
        contrast: _contrast,
        highlights: _highlights,
        shadows: _shadows,
        denoiseStrength: _denoise,
        sharpenAmount: _sharpen,
        lutIntensity: preset.cubeText != null ? 1.0 : 0.0,
      ),
      preset.cubeText,
    );
    if (!mounted) return;
    setState(() {
      _processing = false;
      if (result != null) {
        _item = result;
        _showOriginal = false;
        _editMode = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final activePath = (_showOriginal && _item.originalPath != null)
        ? _item.originalPath!
        : _item.path;
    final file = File(activePath);
    final canEdit =
        widget.onEnhanceWithRecipe != null && !activePath.endsWith('.dng');

    return Scaffold(
      backgroundColor: LumoraColors.obsidian,
      appBar: AppBar(
        backgroundColor: LumoraColors.obsidian,
        surfaceTintColor: Colors.transparent,
        title: Text(
          _editMode ? 'Edit' : widget.indexLabel,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (_item.originalPath != null)
            TextButton(
              onPressed: () => setState(() => _showOriginal = !_showOriginal),
              child: Text(
                _showOriginal ? 'Show Enhanced' : 'Original',
                style: const TextStyle(color: LumoraColors.gold),
              ),
            ),
          IconButton(
            onPressed: () => widget.onSaveToGallery(_item),
            icon: const Icon(Icons.download_rounded, color: LumoraColors.gold),
            tooltip: 'Save to Gallery',
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: file.existsSync()
                      ? Image.file(file, fit: BoxFit.contain)
                      : Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            activePath,
                            style: const TextStyle(
                              color: LumoraColors.textSecondary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                ),
                if (_processing)
                  Container(
                    color: Colors.black54,
                    child: const Center(
                      child: CircularProgressIndicator(color: LumoraColors.gold),
                    ),
                  ),
              ],
            ),
          ),
          if (!_showOriginal && _item.histogram.isNotEmpty)
            Container(
              height: 44,
              margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: LumoraColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: LumoraColors.hairline),
              ),
              child: CustomPaint(
                size: const Size(double.infinity, 36),
                painter: _HistogramPainter(_item.histogram),
              ),
            ),
          if (_editMode)
            _buildEditDeck()
          else
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              decoration: const BoxDecoration(
                color: LumoraColors.surface,
                border: Border(top: BorderSide(color: LumoraColors.hairline)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  if (canEdit)
                    _BottomAction(
                      icon: Icons.tune_rounded,
                      label: 'Edit',
                      onTap: () => setState(() => _editMode = true),
                    ),
                  _BottomAction(
                    icon: Icons.download_rounded,
                    label: 'Save',
                    onTap: () => widget.onSaveToGallery(_item),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEditDeck() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      decoration: const BoxDecoration(
        color: LumoraColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: LumoraColors.hairline)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: lumoraLutPresets.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (ctx, i) {
                final selected = _lutIndex == i;
                return ChoiceChip(
                  label: Text(lumoraLutPresets[i].name),
                  selected: selected,
                  onSelected: (_) => setState(() => _lutIndex = i),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          _EditSlider(
            label: 'Exposure',
            min: -2.0,
            max: 2.0,
            value: _exposureEv,
            onChanged: (v) => setState(() => _exposureEv = v),
          ),
          _EditSlider(
            label: 'Contrast',
            min: -0.5,
            max: 0.8,
            value: _contrast,
            onChanged: (v) => setState(() => _contrast = v),
          ),
          _EditSlider(
            label: 'Shadows',
            min: -0.5,
            max: 0.8,
            value: _shadows,
            onChanged: (v) => setState(() => _shadows = v),
          ),
          _EditSlider(
            label: 'Denoise',
            min: 0.0,
            max: 1.0,
            value: _denoise,
            onChanged: (v) => setState(() => _denoise = v),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _resetEdits,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Reset'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: LumoraColors.accentBlue,
                    foregroundColor: LumoraColors.textPrimary,
                  ),
                  onPressed: _processing ? null : _applyAndSave,
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text(
                    'Save',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BottomAction extends StatelessWidget {
  const _BottomAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: LumoraColors.textPrimary),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: LumoraColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditSlider extends StatelessWidget {
  const _EditSlider({
    required this.label,
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double min;
  final double max;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 68,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: LumoraColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            min: min,
            max: max,
            value: value.clamp(min, max),
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            value.toStringAsFixed(2),
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontSize: 11,
              color: LumoraColors.gold,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _HistogramPainter extends CustomPainter {
  _HistogramPainter(this.bins);

  final List<double> bins;

  @override
  void paint(Canvas canvas, Size size) {
    if (bins.isEmpty) return;
    final barWidth = size.width / bins.length;
    final paint = Paint()..color = LumoraColors.gold;
    for (var i = 0; i < bins.length; i++) {
      final h = (bins[i].clamp(0.0, 1.0)) * size.height;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * barWidth, size.height - h, barWidth - 1, h),
          const Radius.circular(1.5),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HistogramPainter oldDelegate) =>
      oldDelegate.bins != bins;
}
