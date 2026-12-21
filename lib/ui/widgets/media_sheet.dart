import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../camera/camera_contract_v1.dart';
import '../../camera/lut_presets.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';
import '../lumora_theme.dart';

class SessionMediaItem {
  const SessionMediaItem({
    required this.path,
    required this.title,
    required this.isVideo,
    this.originalPath,
    this.thumbnailPath,
    this.histogram = const [],
    this.isFavorite = false,
  });

  final String path;
  final String title;
  final bool isVideo;
  final String? originalPath;
  final String? thumbnailPath;
  final List<double> histogram;
  final bool isFavorite;

  SessionMediaItem copyWith({
    String? path,
    String? title,
    bool? isVideo,
    String? originalPath,
    String? thumbnailPath,
    List<double>? histogram,
    bool? isFavorite,
  }) {
    return SessionMediaItem(
      path: path ?? this.path,
      title: title ?? this.title,
      isVideo: isVideo ?? this.isVideo,
      originalPath: originalPath ?? this.originalPath,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      histogram: histogram ?? this.histogram,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }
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
    this.onPlayVideo,
  });

  final List<SessionMediaItem> items;
  final Future<void> Function(SessionMediaItem) onSaveToGallery;
  final EnhancePhotoCallback? onEnhanceWithRecipe;
  final ValueChanged<SessionMediaItem>? onPlayVideo;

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
      if (_filter == 'favorites') return item.isFavorite;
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: _AnimatedMediaFilterBar(
              selected: _filter,
              onChanged: (v) => setState(() => _filter = v),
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
                      return InkWell(
                        onTap: item.isVideo
                            ? () => widget.onPlayVideo?.call(item)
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
                        child: _MediaGridTile(item: item),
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
  ValueChanged<SessionMediaItem>? onPlayVideo,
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
                  vertical: 8,
                ),
                child: _AnimatedMediaFilterBar(
                  selected: filter,
                  onChanged: (v) => setSheetState(() => filter = v),
                ),
              ),
              const Divider(height: 1, color: LumoraColors.hairline),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: filtered.isEmpty
                      ? const Center(
                          key: ValueKey('empty'),
                          child: Text(
                            'No captures yet in this category.',
                            style: TextStyle(color: LumoraColors.textSecondary),
                          ),
                        )
                      : isGrid
                          ? GridView.builder(
                              key: const ValueKey('grid'),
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
                                return InkWell(
                                  onTap: item.isVideo
                                      ? () => onPlayVideo?.call(item)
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
                                  child: _MediaGridTile(item: item),
                                );
                              },
                            )
                          : ListView.separated(
                              key: const ValueKey('list'),
                              controller: scrollController,
                              padding: const EdgeInsets.all(16),
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (ctx, index) {
                                final item = filtered[index];
                                final isFav = favorites.contains(item.path);
                                final subtitleLabel = item.isVideo
                                    ? 'MP4 Video • Tap to Play'
                                    : item.path.endsWith('.dng')
                                        ? 'RAW DNG • Uncompressed'
                                        : 'JPEG • Tap to Edit & Grade';
                                return Material(
                                  color: LumoraColors.surfaceElevated,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(
                                      color:
                                          Colors.white.withValues(alpha: 0.08),
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: item.isVideo
                                        ? () => onPlayVideo?.call(item)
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
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 58,
                                            height: 58,
                                            child: _MediaGridTile(item: item),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  item.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: LumoraColors
                                                        .textPrimary,
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  subtitleLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color: LumoraColors.gold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            icon: Icon(
                                              isFav
                                                  ? Icons.favorite_rounded
                                                  : Icons
                                                      .favorite_border_rounded,
                                              color: isFav
                                                  ? LumoraColors.crimson
                                                  : LumoraColors.textSecondary,
                                              size: 20,
                                            ),
                                            onPressed: () {
                                              HapticFeedback.selectionClick();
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
                                              color: LumoraColors.textPrimary,
                                              size: 20,
                                            ),
                                            tooltip: 'Save to Gallery',
                                            onPressed: () =>
                                                onSaveToGallery(item),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _AnimatedMediaFilterBar extends StatelessWidget {
  const _AnimatedMediaFilterBar({
    required this.selected,
    required this.onChanged,
  });

  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: LumoraColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          for (final entry in const [
            ('all', 'All'),
            ('photos', 'Photos'),
            ('videos', 'Videos'),
            ('favorites', 'Favs'),
          ])
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(entry.$1);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: selected == entry.$1
                        ? LumoraColors.gold
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    entry.$2,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: selected == entry.$1
                          ? LumoraColors.obsidian
                          : LumoraColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MediaGridTile extends StatelessWidget {
  const _MediaGridTile({required this.item});

  final SessionMediaItem item;

  @override
  Widget build(BuildContext context) {
    final thumbPath = item.isVideo ? item.thumbnailPath : item.path;
    final file = (thumbPath != null && !thumbPath.endsWith('.dng'))
        ? File(thumbPath)
        : null;
    final hasImage = file != null && file.existsSync();

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasImage)
            Image.file(file, fit: BoxFit.cover)
          else
            Container(
              color: LumoraColors.surfaceElevated,
              child: Icon(
                item.isVideo ? Icons.videocam_rounded : Icons.photo_rounded,
                color: LumoraColors.gold,
              ),
            ),
          if (item.isVideo)
            Center(
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withValues(alpha: 0.58),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.6)),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
        ],
      ),
    );
  }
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
  bool _splitCompare = false;
  bool _editMode = false;
  bool _processing = false;

  double _exposureEv = 0.0;
  double _contrast = 0.15;
  double _highlights = -0.20;
  double _shadows = 0.20;
  double _wbKelvin = 5500.0;
  double _wbTint = 0.0;
  double _denoise = 0.25;
  double _sharpen = 0.20;
  int _lutIndex = 0;
  int _rotationQuarterTurns = 0;
  String? _previewPath;
  Timer? _previewDebounce;

  @override
  void dispose() {
    _previewDebounce?.cancel();
    super.dispose();
  }

  void _scheduleNativePreview() {
    final enhance = widget.onEnhanceWithRecipe;
    final sourcePath = _item.originalPath ?? _item.path;
    if (enhance == null || sourcePath.endsWith('.dng')) return;
    _previewDebounce?.cancel();
    _previewDebounce = Timer(const Duration(milliseconds: 140), () async {
      final preset = lumoraLutPresets[_lutIndex];
      final result = await enhance(
        sourcePath,
        ImageEditRecipe(
          exposureEv: _exposureEv,
          contrast: _contrast,
          highlights: _highlights,
          shadows: _shadows,
          wbKelvin: _wbKelvin,
          wbTint: _wbTint,
          denoiseStrength: _denoise,
          sharpenAmount: _sharpen,
          lutIntensity: preset.cubeText != null ? 1.0 : 0.0,
          maxEdge: 960,
          rotationQuarterTurns: _rotationQuarterTurns,
        ),
        preset.cubeText,
      );
      if (result != null) {
        await FileImage(File(result.path)).evict();
        if (!mounted) return;
        setState(() {
          _previewPath = result.path;
          _item = SessionMediaItem(
            path: _item.path,
            title: _item.title,
            isVideo: _item.isVideo,
            originalPath: _item.originalPath,
            thumbnailPath: _item.thumbnailPath,
            histogram: result.histogram,
          );
        });
      }
    });
  }

  void _resetEdits() {
    HapticFeedback.selectionClick();
    setState(() {
      _exposureEv = 0.0;
      _contrast = 0.0;
      _highlights = 0.0;
      _shadows = 0.0;
      _wbKelvin = 5500.0;
      _wbTint = 0.0;
      _denoise = 0.0;
      _sharpen = 0.0;
      _lutIndex = 0;
      _rotationQuarterTurns = 0;
    });
    _scheduleNativePreview();
  }

  Future<void> _applyAndSave() async {
    final enhance = widget.onEnhanceWithRecipe;
    if (enhance == null) return;
    final sourcePath = _item.originalPath ?? _item.path;
    if (sourcePath.endsWith('.dng')) return;

    _previewDebounce?.cancel();
    setState(() => _processing = true);
    final preset = lumoraLutPresets[_lutIndex];
    final result = await enhance(
      sourcePath,
      ImageEditRecipe(
        exposureEv: _exposureEv,
        contrast: _contrast,
        highlights: _highlights,
        shadows: _shadows,
        wbKelvin: _wbKelvin,
        wbTint: _wbTint,
        denoiseStrength: _denoise,
        sharpenAmount: _sharpen,
        lutIntensity: preset.cubeText != null ? 1.0 : 0.0,
        rotationQuarterTurns: _rotationQuarterTurns,
      ),
      preset.cubeText,
    );
    if (result != null) {
      await FileImage(File(result.path)).evict();
    }
    if (!mounted) return;
    setState(() {
      _processing = false;
      if (result != null) {
        _item = result;
        _previewPath = null;
        _rotationQuarterTurns = 0;
        _showOriginal = false;
        _editMode = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final activePath = (_showOriginal && _item.originalPath != null)
        ? _item.originalPath!
        : ((_editMode && _previewPath != null) ? _previewPath! : _item.path);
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
          if (_item.originalPath != null || _previewPath != null)
            IconButton(
              onPressed: () => setState(() => _splitCompare = !_splitCompare),
              icon: Icon(
                Icons.compare_rounded,
                color: _splitCompare
                    ? LumoraTokens.champagneGold
                    : LumoraTokens.titaniumSilver,
              ),
              tooltip: 'Split Compare',
            ),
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
                      ? GestureDetector(
                          onLongPressStart: (_) =>
                              setState(() => _showOriginal = true),
                          onLongPressEnd: (_) =>
                              setState(() => _showOriginal = false),
                          child: RepaintBoundary(
                            child: (_splitCompare &&
                                    (_item.originalPath != null ||
                                        _previewPath != null) &&
                                    File(_item.originalPath ?? _item.path)
                                        .existsSync())
                                ? LumoraBeforeAfterSlider(
                                    before: Image.file(
                                      File(_item.originalPath ?? _item.path),
                                      fit: BoxFit.contain,
                                      gaplessPlayback: true,
                                    ),
                                    after: Image.file(
                                      file,
                                      fit: BoxFit.contain,
                                      gaplessPlayback: true,
                                    ),
                                  )
                                : Image.file(
                                    file,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                  ),
                          ),
                        )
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
                  onSelected: (_) {
                    setState(() => _lutIndex = i);
                    _scheduleNativePreview();
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          LumoraPremiumSlider(
            label: 'Exposure',
            min: -2.0,
            max: 2.0,
            value: _exposureEv,
            formatValue: (v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}',
            onChanged: (v) {
              setState(() => _exposureEv = v);
              _scheduleNativePreview();
            },
          ),
          LumoraPremiumSlider(
            label: 'Contrast',
            min: -0.5,
            max: 0.8,
            value: _contrast,
            onChanged: (v) {
              setState(() => _contrast = v);
              _scheduleNativePreview();
            },
          ),
          LumoraPremiumSlider(
            label: 'Shadows',
            min: -0.5,
            max: 0.8,
            value: _shadows,
            onChanged: (v) {
              setState(() => _shadows = v);
              _scheduleNativePreview();
            },
          ),
          LumoraPremiumSlider(
            label: 'Temp K',
            min: 2800.0,
            max: 8500.0,
            value: _wbKelvin,
            formatValue: (v) => '${v.round()}K',
            onChanged: (v) {
              setState(() => _wbKelvin = v);
              _scheduleNativePreview();
            },
          ),
          LumoraPremiumSlider(
            label: 'Tint',
            min: -0.5,
            max: 0.5,
            value: _wbTint,
            onChanged: (v) {
              setState(() => _wbTint = v);
              _scheduleNativePreview();
            },
          ),
          LumoraPremiumSlider(
            label: 'Denoise',
            min: 0.0,
            max: 1.0,
            value: _denoise,
            onChanged: (v) {
              setState(() => _denoise = v);
              _scheduleNativePreview();
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              IconButton.outlined(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() => _rotationQuarterTurns = (_rotationQuarterTurns + 1) % 4);
                  _scheduleNativePreview();
                },
                icon: const Icon(Icons.rotate_right_rounded, size: 18),
                tooltip: 'Rotate 90°',
              ),
              const SizedBox(width: 8),
              Expanded(
                child: LumoraPremiumButton(
                  label: 'Reset',
                  icon: Icons.refresh,
                  isPrimary: false,
                  onPressed: _resetEdits,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LumoraPremiumButton(
                  label: 'Save',
                  icon: Icons.check,
                  isLoading: _processing,
                  onPressed: _processing ? null : _applyAndSave,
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
