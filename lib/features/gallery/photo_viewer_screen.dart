import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/lumora_icons.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';
import 'gallery_screen.dart';
import 'photo_editor_screen.dart';
import 'session_media.dart';

/// Full-screen media: swipe between items, pinch to look closer, tap to hide the controls.
class LumoraPhotoViewer extends StatefulWidget {
  const LumoraPhotoViewer({
    super.key,
    required this.media,
    required this.initialPath,
    required this.actions,
  });

  final ValueListenable<List<SessionMediaItem>> media;
  final String initialPath;
  final MediaActions actions;

  @override
  State<LumoraPhotoViewer> createState() => _LumoraPhotoViewerState();
}

class _LumoraPhotoViewerState extends State<LumoraPhotoViewer> {
  late int _index = widget.media.value
      .indexWhere((m) => m.path == widget.initialPath)
      .clamp(0, widget.media.value.length);
  late final PageController _pages = PageController(initialPage: _index);
  bool _controls = true;
  bool _zoomed = false;
  bool _original = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _delete(SessionMediaItem item) async {
    final sure = await confirmLumora(
      context,
      title: item.isVideo ? 'Delete this video?' : 'Delete this photo?',
      message:
          'It is removed from LUMORA for good. A copy already saved to '
          'your phone\'s gallery stays there.',
      action: 'Delete',
    );
    if (!sure || !mounted) return;
    final last = widget.media.value.length <= 1;
    await widget.actions.delete(item);
    if (!mounted) return;
    if (last) {
      Navigator.of(context).pop();
    } else {
      setState(() => _index = _index.clamp(0, widget.media.value.length - 1));
    }
  }

  Future<void> _edit(SessionMediaItem item) async {
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: LumoraMotion.normal,
        pageBuilder: (_, _, _) => LumoraPhotoEditor(
          item: item,
          onPreview: widget.actions.previewEdit,
          onSave: widget.actions.saveEdit,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: buildLumoraTheme(brightness: Brightness.dark),
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: widget.media,
          builder: (context, media, _) {
            if (media.isEmpty) return const SizedBox.shrink();
            final item = media[_index.clamp(0, media.length - 1)];
            final canCompare =
                item.originalPath != null &&
                item.originalPath != item.path &&
                !item.originalPath!.endsWith('.dng');
            return Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  controller: _pages,
                  physics: _zoomed
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  itemCount: media.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) => _Page(
                    item: _original && i == _index
                        ? SessionMediaItem(
                            path: item.originalPath!,
                            title: item.title,
                            isVideo: false,
                          )
                        : media[i],
                    heroTag: media[i].path,
                    onTap: () => setState(() => _controls = !_controls),
                    onZoomed: (zoomed) {
                      if (zoomed != _zoomed) {
                        setState(() => _zoomed = zoomed);
                      }
                    },
                    onPlay: () => widget.actions.playVideo(context, media[i]),
                  ),
                ),
                _Bar(
                  visible: _controls,
                  top: true,
                  children: [
                    LumoraInkButton(
                      icon: LumoraIcons.arrowLeft,
                      label: 'Back',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        '${_index + 1} of ${media.length}',
                        textAlign: TextAlign.center,
                        style: LumoraText.number,
                      ),
                    ),
                    LumoraInkButton(
                      icon: LumoraIcons.trash,
                      label: 'Delete',
                      onTap: () => _delete(item),
                    ),
                  ],
                ),
                _Bar(
                  visible: _controls,
                  top: false,
                  children: [
                    Expanded(
                      child: item.isVideo
                          ? LumoraButton(
                              label: 'Play',
                              icon: LumoraIcons.playFill,
                              onPressed: () =>
                                  widget.actions.playVideo(context, item),
                            )
                          : LumoraButton(
                              label: item.isRaw
                                  ? 'RAW cannot be edited'
                                  : 'Edit',
                              icon: item.isRaw
                                  ? null
                                  : LumoraIcons.slidersHorizontal,
                              onPressed: item.isRaw ? null : () => _edit(item),
                            ),
                    ),
                    if (canCompare) ...[
                      const SizedBox(width: 10),
                      Tooltip(
                        message: 'Hold to see the original',
                        triggerMode: TooltipTriggerMode.manual,
                        child: Listener(
                          onPointerDown: (_) =>
                              setState(() => _original = true),
                          onPointerUp: (_) => setState(() => _original = false),
                          onPointerCancel: (_) =>
                              setState(() => _original = false),
                          child: const _RoundAction(
                            icon: LumoraIcons.squareHalf,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 10),
                    LumoraPress(
                      label: 'Save to gallery',
                      onTap: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final saved = await widget.actions.save(item);
                        messenger
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                saved
                                    ? 'Saved to your gallery'
                                    : 'Could not save. Please try again.',
                              ),
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(seconds: 2),
                            ),
                          );
                      },
                      child: const _RoundAction(
                        icon: LumoraIcons.downloadSimple,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 52,
    height: 52,
    decoration: const BoxDecoration(
      color: LumoraColors.inkHigh,
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: 22, color: Colors.white),
  );
}

/// A plain icon button for dark screens.
class LumoraInkButton extends StatelessWidget {
  const LumoraInkButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => LumoraPress(
    onTap: onTap,
    label: label,
    child: SizedBox.square(
      dimension: 48,
      child: Icon(
        icon,
        color: Colors.white.withValues(alpha: onTap == null ? 0.35 : 1),
      ),
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.visible,
    required this.top,
    required this.children,
  });

  final bool visible;
  final bool top;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context);
    return Align(
      alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          duration: LumoraMotion.normal,
          curve: LumoraMotion.enter,
          offset: visible ? Offset.zero : Offset(0, top ? -1 : 1),
          child: Container(
            padding: top
                ? EdgeInsets.fromLTRB(8, inset.top + 4, 8, 20)
                : EdgeInsets.fromLTRB(20, 32, 20, inset.bottom + 18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                end: top ? Alignment.bottomCenter : Alignment.topCenter,
                colors: const [Color(0xB3000000), Color(0x00000000)],
              ),
            ),
            child: Row(children: children),
          ),
        ),
      ),
    );
  }
}

class _Page extends StatefulWidget {
  const _Page({
    required this.item,
    required this.heroTag,
    required this.onTap,
    required this.onZoomed,
    required this.onPlay,
  });

  final SessionMediaItem item;
  final String heroTag;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomed;
  final VoidCallback onPlay;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final TransformationController _zoom = TransformationController();

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.item.image;
    final pixels =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context) *
                1.5)
            .round();
    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTap: () {
        final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.05;
        final size = context.size!;
        _zoom.value = zoomed
            ? Matrix4.identity()
            : (Matrix4.identity()
                ..translateByDouble(
                  -size.width * 0.75,
                  -size.height * 0.75,
                  0,
                  1,
                )
                ..scaleByDouble(2.5, 2.5, 1, 1));
        widget.onZoomed(!zoomed);
      },
      child: InteractiveViewer(
        transformationController: _zoom,
        maxScale: 6,
        panEnabled: true,
        onInteractionEnd: (_) =>
            widget.onZoomed(_zoom.value.getMaxScaleOnAxis() > 1.05),
        child: SizedBox.expand(
          child: Stack(
            alignment: Alignment.center,
            children: [
              Hero(
                tag: widget.heroTag,
                child: image == null
                    ? SizedBox.square(
                        dimension: 220,
                        child: MediaThumb(item: widget.item, radius: 28),
                      )
                    : Image(
                        image: ResizeImage(image, width: pixels),
                        fit: BoxFit.contain,
                        width: double.infinity,
                        height: double.infinity,
                        gaplessPlayback: true,
                      ),
              ),
              if (widget.item.isVideo)
                LumoraPress(
                  onTap: widget.onPlay,
                  label: 'Play video',
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(
                      dimension: 72,
                      child: Icon(
                        LumoraIcons.playFill,
                        size: 40,
                        color: LumoraColors.onPaper,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
