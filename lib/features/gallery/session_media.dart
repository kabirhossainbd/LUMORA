import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/design/lumora_icons.dart';
import '../../camera/camera_contract_v1.dart';
import '../../core/design/lumora_tokens.dart';

class SessionMediaItem {
  const SessionMediaItem({
    required this.path,
    required this.title,
    required this.isVideo,
    this.originalPath,
    this.thumbnailPath,
    this.recipe,
    this.lookIndex = 0,
    this.version = 0,
  });

  final String path;
  final String title;
  final bool isVideo;

  /// The untouched photo behind an edited one. Edits always start from it.
  final String? originalPath;
  final String? thumbnailPath;

  /// The edit that led to [path], while the app stays open.
  final ImageEditRecipe? recipe;
  final int lookIndex;

  /// Grows with each edit, because every edit is written to the same file.
  final int version;

  bool get isRaw => path.endsWith('.dng');

  String? get _imagePath => isVideo ? thumbnailPath : (isRaw ? null : path);

  /// The picture to show, or null when there is none.
  ImageProvider? get image {
    final path = _imagePath;
    if (path == null) return null;
    final file = File(path);
    return file.existsSync() ? _VersionedImage(file, version) : null;
  }
}

/// The file that edits of [item] start from.
String editSourceOf(SessionMediaItem item) {
  final original = item.originalPath;
  return original == null || original.endsWith('.dng') ? item.path : original;
}

class _VersionedImage extends FileImage {
  const _VersionedImage(super.file, this.version);

  final int version;

  @override
  bool operator ==(Object other) =>
      other is _VersionedImage &&
      other.version == version &&
      other.file.path == file.path;

  @override
  int get hashCode => Object.hash(file.path, version);
}

/// A square of the gallery, decoded small so that long lists stay smooth.
class MediaThumb extends StatelessWidget {
  const MediaThumb({super.key, required this.item, this.radius = 16});

  final SessionMediaItem item;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final image = item.image;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: LumoraColors.blush,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (image != null)
              Image(
                image: ResizeImage(image, width: 360),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const _Placeholder(),
                frameBuilder: (context, child, frame, immediate) =>
                    AnimatedOpacity(
                      opacity: immediate || frame != null ? 1 : 0,
                      duration: LumoraMotion.normal,
                      child: child,
                    ),
              )
            else
              _Placeholder(label: item.isRaw ? 'RAW' : null),
            if (item.isVideo)
              const Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: EdgeInsets.all(7),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0x8C000000),
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(3),
                      child: Icon(
                        LumoraIcons.playFill,
                        size: 16,
                        color: Colors.white,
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

class _Placeholder extends StatelessWidget {
  const _Placeholder({this.label});

  final String? label;

  @override
  Widget build(BuildContext context) => Center(
    child: label == null
        ? const Icon(LumoraIcons.image, color: LumoraColors.rose)
        : Text(
            label!,
            style: LumoraText.label.copyWith(color: LumoraColors.rose),
          ),
  );
}
