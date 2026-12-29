import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/design/lumora_icons.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';
import 'photo_editor_screen.dart';
import 'photo_viewer_screen.dart';
import 'session_media.dart';

/// What the gallery can do with a photo or video.
class MediaActions {
  const MediaActions({
    required this.save,
    required this.delete,
    required this.playVideo,
    required this.previewEdit,
    required this.saveEdit,
  });

  /// Copies to the phone's own gallery. Returns false if that failed.
  final Future<bool> Function(SessionMediaItem item) save;
  final Future<void> Function(SessionMediaItem item) delete;
  final void Function(BuildContext context, SessionMediaItem item) playVideo;
  final EditPreview previewEdit;
  final EditSave saveEdit;
}

enum _Filter { all, photos, videos }

class LumoraGalleryScreen extends StatefulWidget {
  const LumoraGalleryScreen({
    super.key,
    required this.media,
    required this.actions,
  });

  final ValueListenable<List<SessionMediaItem>> media;
  final MediaActions actions;

  @override
  State<LumoraGalleryScreen> createState() => _LumoraGalleryScreenState();
}

class _LumoraGalleryScreenState extends State<LumoraGalleryScreen> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gallery')),
    body: ValueListenableBuilder(
      valueListenable: widget.media,
      builder: (context, media, _) {
        final items = switch (_filter) {
          _Filter.all => media,
          _Filter.photos => media.where((m) => !m.isVideo).toList(),
          _Filter.videos => media.where((m) => m.isVideo).toList(),
        };
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: LumoraSegments(
                items: const {
                  _Filter.all: 'All',
                  _Filter.photos: 'Photos',
                  _Filter.videos: 'Videos',
                },
                selected: _filter,
                onChanged: (f) => setState(() => _filter = f),
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: LumoraMotion.normal,
                // Both grids hold the same pictures while they cross-fade; only the
                // new one may fly into the viewer.
                layoutBuilder: (current, previous) => Stack(
                  children: [
                    for (final old in previous)
                      HeroMode(key: old.key, enabled: false, child: old),
                    if (current != null)
                      HeroMode(key: current.key, child: current),
                  ],
                ),
                child: items.isEmpty
                    ? _Empty(key: ValueKey(_filter), filter: _filter)
                    : GridView.builder(
                        key: ValueKey(_filter),
                        padding: EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          MediaQuery.paddingOf(context).bottom + 16,
                        ),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 150,
                              mainAxisSpacing: 6,
                              crossAxisSpacing: 6,
                              childAspectRatio: 0.8,
                            ),
                        itemCount: items.length,
                        itemBuilder: (context, i) => LumoraPress(
                          scale: 0.95,
                          onTap: () => openLumoraMedia(
                            context,
                            media: widget.media,
                            item: items[i],
                            actions: widget.actions,
                          ),
                          child: Hero(
                            tag: items[i].path,
                            child: MediaThumb(item: items[i]),
                          ),
                        ),
                      ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({super.key, required this.filter});

  final _Filter filter;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(40, 0, 40, 80),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: LumoraColors.blush,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Icon(
              filter == _Filter.videos
                  ? LumoraIcons.videoCamera
                  : LumoraIcons.image,
              size: 36,
              color: LumoraColors.rose,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            filter == _Filter.videos ? 'No videos yet' : 'No photos yet',
            style: LumoraText.title.copyWith(color: LumoraColors.onPaper),
          ),
          const SizedBox(height: 6),
          Text(
            'What you capture with LUMORA shows up here.',
            textAlign: TextAlign.center,
            style: LumoraText.body.copyWith(color: LumoraColors.onPaperMuted),
          ),
        ],
      ),
    ),
  );
}

/// Opens a photo in the viewer, or plays a video.
void openLumoraMedia(
  BuildContext context, {
  required ValueListenable<List<SessionMediaItem>> media,
  required SessionMediaItem item,
  required MediaActions actions,
}) {
  if (item.isVideo) {
    actions.playVideo(context, item);
    return;
  }
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: LumoraMotion.normal,
      reverseTransitionDuration: LumoraMotion.normal,
      pageBuilder: (_, _, _) => LumoraPhotoViewer(
        media: media,
        initialPath: item.path,
        actions: actions,
      ),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}
