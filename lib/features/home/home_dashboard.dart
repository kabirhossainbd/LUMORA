import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../camera/lut_presets.dart';
import '../../core/design/lumora_tokens.dart';
import '../../ui/widgets/media_sheet.dart';
import '../camera/mode_selector_sheet.dart';

enum _DashboardTab { home, presets, projects, more }

/// LUMORA Home Dashboard shown after one-time onboarding.
/// All 5 bottom navigation items (Home, Presets, Camera, Projects, More)
/// are 100% functional in-app views.
class LumoraHomeDashboard extends StatefulWidget {
  const LumoraHomeDashboard({
    super.key,
    required this.isPro,
    required this.storageTotalBytes,
    required this.storageUsedBytes,
    required this.photoCount,
    required this.videoCount,
    required this.sessionMedia,
    required this.selectedLutIndex,
    required this.onSelectLutAndOpen,
    required this.onOpenCamera,
    required this.onOpenMode,
    required this.onOpenGallery,
    required this.onOpenFilters,
    required this.onOpenSettings,
    required this.onOpenPremium,
    required this.onOpenModeSheet,
    required this.onOpenTimerCamera,
  });

  final bool isPro;
  final int storageTotalBytes;
  final int storageUsedBytes;
  final int photoCount;
  final int videoCount;
  final List<SessionMediaItem> sessionMedia;
  final int selectedLutIndex;
  final ValueChanged<int> onSelectLutAndOpen;
  final VoidCallback onOpenCamera;
  final ValueChanged<LumoraCameraMode> onOpenMode;
  final VoidCallback onOpenGallery;
  final VoidCallback onOpenFilters;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenPremium;
  final VoidCallback onOpenModeSheet;
  final VoidCallback onOpenTimerCamera;

  @override
  State<LumoraHomeDashboard> createState() => _LumoraHomeDashboardState();
}

class _LumoraHomeDashboardState extends State<LumoraHomeDashboard> {
  final PageController _heroPageController = PageController();
  int _heroPage = 0;
  _DashboardTab _activeTab = _DashboardTab.home;
  int _projectFilter = 0; // 0: All, 1: Photos, 2: Videos

  @override
  void dispose() {
    _heroPageController.dispose();
    super.dispose();
  }

  double get _storageRatio {
    if (widget.storageTotalBytes <= 0) return 0.42;
    return (widget.storageUsedBytes / widget.storageTotalBytes).clamp(0.0, 1.0);
  }

  String _formatGb(int bytes) {
    if (bytes <= 0) return '--';
    final gb = bytes / (1024 * 1024 * 1024);
    return '${gb.toStringAsFixed(gb >= 100 ? 0 : 1)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final pct = (_storageRatio * 100).round();
    final hasStorage = widget.storageTotalBytes > 0;
    final storageSub = hasStorage
        ? '${_formatGb(widget.storageUsedBytes)} / ${_formatGb(widget.storageTotalBytes)}'
        : 'Device Storage';

    return Scaffold(
      backgroundColor: LumoraTokens.obsidianBlack,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Top Brand Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: LumoraTokens.champagneGold.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: LumoraTokens.champagneGold.withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Icon(
                      Icons.camera_alt_outlined,
                      color: LumoraTokens.champagneGold,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'LUMORA',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: LumoraTokens.pureWhite,
                            height: 1.1,
                          ),
                        ),
                        Text(
                          'Capture. Create. Inspire.',
                          style: TextStyle(
                            fontFamily: LumoraTokens.fontFamily,
                            fontSize: 11,
                            color: LumoraTokens.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.onOpenPremium();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: widget.isPro
                            ? LumoraTokens.champagneGold.withValues(alpha: 0.18)
                            : LumoraTokens.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: LumoraTokens.champagneGold.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.workspace_premium_rounded,
                            color: LumoraTokens.champagneGold,
                            size: 15,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            widget.isPro ? 'Pro Active' : 'Pro',
                            style: const TextStyle(
                              fontFamily: LumoraTokens.fontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: LumoraTokens.champagneGold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      widget.onOpenSettings();
                    },
                    icon: const Icon(
                      Icons.settings_outlined,
                      color: LumoraTokens.titaniumSilver,
                      size: 22,
                    ),
                    tooltip: 'Settings',
                  ),
                ],
              ),
            ),
            // Tab Body with smooth motion transition
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.025),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: switch (_activeTab) {
                  _DashboardTab.home => ListView(
                      key: const ValueKey('tab_home'),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      children: [
                        _buildHeroBanner(),
                        const SizedBox(height: 14),
                        _buildFeatureGrid(),
                        const SizedBox(height: 14),
                        _buildQuickToolsCard(),
                        const SizedBox(height: 14),
                        _buildStorageStatsCard(pct, storageSub),
                        const SizedBox(height: 14),
                        _buildProBanner(),
                      ],
                    ),
                  _DashboardTab.presets => KeyedSubtree(
                      key: const ValueKey('tab_presets'),
                      child: _buildPresetsTab(),
                    ),
                  _DashboardTab.projects => KeyedSubtree(
                      key: const ValueKey('tab_projects'),
                      child: _buildProjectsTab(),
                    ),
                  _DashboardTab.more => KeyedSubtree(
                      key: const ValueKey('tab_more'),
                      child: _buildMoreTab(),
                    ),
                },
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomNavBar(context),
    );
  }

  Widget _buildHeroBanner() {
    const slides = [
      (
        'Premium Camera',
        'Professional\nCamera Experience',
        'Shoot. Edit. Inspire.',
      ),
      (
        'Pro Controls',
        '50x Hybrid Zoom\n& Manual Wheel',
        'ISO. Shutter. WB. Focus.',
      ),
      (
        'Cinema LUTs',
        'Real-Time 3D\nColor Grading',
        'GPU Accelerated 10-bit Look.',
      ),
      (
        'Privacy First',
        '100% On-Device\nRAW & 4K Engine',
        'Zero Cloud Upload.',
      ),
    ];

    return Container(
      height: 186,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/home_hero_bg.png',
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1A2236), Color(0xFF0A0D14)],
                ),
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Color(0xEB080A0F),
                  Color(0xB8080A0F),
                  Color(0x22080A0F),
                ],
                stops: [0.0, 0.56, 1.0],
              ),
            ),
          ),
          PageView.builder(
            controller: _heroPageController,
            itemCount: slides.length,
            onPageChanged: (i) => setState(() => _heroPage = i),
            itemBuilder: (context, i) {
              final s = slides[i];
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: LumoraTokens.champagneGold.withValues(
                            alpha: 0.65,
                          ),
                        ),
                      ),
                      child: Text(
                        s.$1,
                        style: const TextStyle(
                          fontFamily: LumoraTokens.fontFamily,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: LumoraTokens.champagneGold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      s.$2,
                      style: const TextStyle(
                        fontFamily: LumoraTokens.fontFamily,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: LumoraTokens.pureWhite,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.$3,
                      style: const TextStyle(
                        fontFamily: LumoraTokens.fontFamily,
                        fontSize: 12,
                        color: LumoraTokens.titaniumSilver,
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        widget.onOpenCamera();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          gradient: LumoraTokens.goldGradient,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.photo_camera_rounded,
                              size: 15,
                              color: LumoraTokens.obsidianBlack,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Open Camera',
                              style: TextStyle(
                                fontFamily: LumoraTokens.fontFamily,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: LumoraTokens.obsidianBlack,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 14,
                              color: LumoraTokens.obsidianBlack,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          Positioned(
            right: 14,
            bottom: 14,
            child: Row(
              children: List.generate(slides.length, (i) {
                final active = _heroPage == i;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: active ? 14 : 5,
                  height: 5,
                  margin: const EdgeInsets.only(left: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: active
                        ? LumoraTokens.champagneGold
                        : Colors.white.withValues(alpha: 0.35),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeatureGrid() {
    final cards = [
      (
        'Camera',
        'Pro Mode & More',
        const _LensGridIcon(),
        () => widget.onOpenMode(LumoraCameraMode.pro),
      ),
      (
        'Video',
        'Cinematic Recording',
        const _VideoGridIcon(),
        () => widget.onOpenMode(LumoraCameraMode.video),
      ),
      (
        'Gallery',
        'Your Memories',
        const _GalleryGridIcon(),
        widget.onOpenGallery,
      ),
      (
        'Photo Editor',
        'Professional Tools',
        const _EditorGridIcon(),
        widget.onOpenGallery,
      ),
      (
        'Color Grading',
        'Film Look & LUT',
        const _ColorGradingGridIcon(),
        widget.onOpenFilters,
      ),
      (
        'Timer',
        'Self & Interval',
        const _TimerGridIcon(),
        widget.onOpenTimerCamera,
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: cards.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.92,
      ),
      itemBuilder: (context, i) {
        final item = cards[i];
        return _SpringPressCard(
          onTap: () {
            HapticFeedback.selectionClick();
            item.$4();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF1A202D),
                  LumoraTokens.surface,
                ],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(height: 42, child: Center(child: item.$3)),
                const SizedBox(height: 8),
                Text(
                  item.$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: LumoraTokens.pureWhite,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        item.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: LumoraTokens.fontFamily,
                          fontSize: 9.5,
                          color: LumoraTokens.secondaryText,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 12,
                      color: LumoraTokens.secondaryText,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildQuickToolsCard() {
    final tools = [
      (
        'HDR',
        Icons.wb_sunny_rounded,
        LumoraTokens.champagneGold,
        () => widget.onOpenMode(LumoraCameraMode.photo),
      ),
      (
        'Panorama',
        Icons.landscape_rounded,
        const Color(0xFF60A5FA),
        widget.onOpenModeSheet,
      ),
      (
        'Night',
        Icons.nightlight_round,
        const Color(0xFFFBBF24),
        () => widget.onOpenMode(LumoraCameraMode.night),
      ),
      (
        'Macro',
        Icons.local_florist_rounded,
        const Color(0xFFFACC15),
        () => widget.onOpenMode(LumoraCameraMode.macro),
      ),
      (
        'Slow-Mo',
        Icons.fast_forward_rounded,
        LumoraTokens.champagneGold,
        () => widget.onOpenMode(LumoraCameraMode.slowMo),
      ),
      (
        'Portrait',
        Icons.portrait_rounded,
        const Color(0xFF34D399),
        () => widget.onOpenMode(LumoraCameraMode.portrait),
      ),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: LumoraTokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(
                Icons.bolt_rounded,
                color: LumoraTokens.champagneGold,
                size: 18,
              ),
              const SizedBox(width: 6),
              const Text(
                'Quick Tools',
                style: TextStyle(
                  fontFamily: LumoraTokens.fontFamily,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: LumoraTokens.pureWhite,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  widget.onOpenModeSheet();
                },
                child: const Row(
                  children: [
                    Text(
                      'View All',
                      style: TextStyle(
                        fontFamily: LumoraTokens.fontFamily,
                        fontSize: 11.5,
                        color: LumoraTokens.titaniumSilver,
                      ),
                    ),
                    SizedBox(width: 3),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 13,
                      color: LumoraTokens.titaniumSilver,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final t in tools)
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      t.$4();
                    },
                    child: Column(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: LumoraTokens.elevatedSurface,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Icon(t.$2, color: t.$3, size: 20),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          t.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: LumoraTokens.fontFamily,
                            fontSize: 10,
                            color: LumoraTokens.titaniumSilver,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStorageStatsCard(int pct, String storageSub) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: LumoraTokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            height: 46,
            child: CustomPaint(
              painter: _StorageRingPainter(ratio: _storageRatio),
              child: const Center(
                child: Icon(
                  Icons.sd_storage_outlined,
                  color: Color(0xFF4ADE80),
                  size: 18,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Storage',
                  style: TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 11,
                    color: LumoraTokens.secondaryText,
                  ),
                ),
                Text(
                  '$pct%',
                  style: const TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: LumoraTokens.pureWhite,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  storageSub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 10,
                    color: LumoraTokens.secondaryText,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 36,
            color: LumoraTokens.divider,
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Photos',
                    style: TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 11,
                      color: LumoraTokens.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(
                        Icons.photo_outlined,
                        color: Color(0xFF8B6CFF),
                        size: 16,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${widget.photoCount}',
                        style: const TextStyle(
                          fontFamily: LumoraTokens.fontFamily,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: LumoraTokens.pureWhite,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const Text(
                    'Session',
                    style: TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 10,
                      color: LumoraTokens.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            width: 1,
            height: 36,
            color: LumoraTokens.divider,
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Videos',
                    style: TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 11,
                      color: LumoraTokens.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(
                        Icons.videocam_outlined,
                        color: Color(0xFF60A5FA),
                        size: 16,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${widget.videoCount}',
                        style: const TextStyle(
                          fontFamily: LumoraTokens.fontFamily,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: LumoraTokens.pureWhite,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const Text(
                    'Session',
                    style: TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 10,
                      color: LumoraTokens.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProBanner() {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onOpenPremium();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Color(0xFF141822),
              Color(0xFF282012),
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: LumoraTokens.champagneGold.withValues(alpha: 0.28),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: LumoraTokens.champagneGold,
              ),
              child: const Icon(
                Icons.star_rounded,
                size: 15,
                color: LumoraTokens.obsidianBlack,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'All Studio Tools Unlocked',
                    style: TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: LumoraTokens.pureWhite,
                    ),
                  ),
                  const Text(
                    '100% Free • 3D LUTs, RAW & Pro Controls',
                    style: TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 11,
                      color: LumoraTokens.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                gradient: LumoraTokens.goldGradient,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Open',
                    style: TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: LumoraTokens.obsidianBlack,
                    ),
                  ),
                  SizedBox(width: 4),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 14,
                    color: LumoraTokens.obsidianBlack,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPresetsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              '3D .CUBE LUT Presets',
              style: TextStyle(
                fontFamily: LumoraTokens.fontFamily,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: LumoraTokens.pureWhite,
              ),
            ),
            TextButton(
              onPressed: widget.onOpenFilters,
              child: const Text(
                'Full Studio',
                style: TextStyle(
                  fontFamily: LumoraTokens.fontFamily,
                  color: LumoraTokens.champagneGold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: lumoraLutPresets.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.55,
          ),
          itemBuilder: (context, i) {
            final preset = lumoraLutPresets[i];
            final selected = i == widget.selectedLutIndex;
            return GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onSelectLutAndOpen(i);
              },
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: LumoraTokens.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected
                        ? LumoraTokens.champagneGold
                        : Colors.white.withValues(alpha: 0.08),
                    width: selected ? 1.5 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: switch (preset.id) {
                              'warm_cinema' => const Color(0xFFD6B779),
                              'teal_orange' => const Color(0xFF38BDF8),
                              'mono' => const Color(0xFF9CA3AF),
                              'golden_hour' => const Color(0xFFF59E0B),
                              'cyber_violet' => const Color(0xFF8B6CFF),
                              _ => LumoraTokens.titaniumSilver,
                            },
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (selected)
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 16,
                            color: LumoraTokens.champagneGold,
                          )
                        else
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 14,
                            color: LumoraTokens.secondaryText,
                          ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      preset.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: LumoraTokens.fontFamily,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: LumoraTokens.pureWhite,
                      ),
                    ),
                    Text(
                      preset.cubeText == null ? 'Original Sensor' : '3D LUT Grade',
                      style: const TextStyle(
                        fontFamily: LumoraTokens.fontFamily,
                        fontSize: 10.5,
                        color: LumoraTokens.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildProjectsTab() {
    final items = widget.sessionMedia.where((item) {
      if (_projectFilter == 1) return !item.isVideo;
      if (_projectFilter == 2) return item.isVideo;
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        Row(
          children: [
            const Text(
              'Recent Projects',
              style: TextStyle(
                fontFamily: LumoraTokens.fontFamily,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: LumoraTokens.pureWhite,
              ),
            ),
            const Spacer(),
            for (final (idx, label) in [
              (0, 'All'),
              (1, 'Photos'),
              (2, 'Videos'),
            ])
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _projectFilter = idx);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _projectFilter == idx
                          ? LumoraTokens.champagneGold
                          : LumoraTokens.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontFamily: LumoraTokens.fontFamily,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _projectFilter == idx
                            ? LumoraTokens.obsidianBlack
                            : LumoraTokens.titaniumSilver,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (items.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: LumoraTokens.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.photo_library_outlined,
                  color: LumoraTokens.champagneGold,
                  size: 36,
                ),
                const SizedBox(height: 10),
                const Text(
                  'No captures in this session yet',
                  style: TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: LumoraTokens.pureWhite,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Tap Open Camera to shoot photos, RAW DNG, or 4K/1080p video.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 12,
                    color: LumoraTokens.secondaryText,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: widget.onOpenCamera,
                  style: FilledButton.styleFrom(
                    backgroundColor: LumoraTokens.champagneGold,
                    foregroundColor: LumoraTokens.obsidianBlack,
                  ),
                  icon: const Icon(Icons.photo_camera_rounded, size: 18),
                  label: const Text('Open Camera'),
                ),
              ],
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemBuilder: (context, i) {
              final item = items[i];
              final thumbPath = item.isVideo ? item.thumbnailPath : item.path;
              final isImg = thumbPath != null && !thumbPath.endsWith('.dng');
              final file = isImg ? File(thumbPath) : null;
              final hasImg = file != null && file.existsSync();
              return GestureDetector(
                onTap: widget.onOpenGallery,
                child: Container(
                  decoration: BoxDecoration(
                    color: LumoraTokens.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                    image: hasImg
                        ? DecorationImage(
                            image: FileImage(file),
                            fit: BoxFit.cover,
                          )
                        : null,
                  ),
                  child: item.isVideo
                      ? Center(
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(alpha: 0.58),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        )
                      : (hasImg
                          ? null
                          : const Center(
                              child: Icon(
                                Icons.raw_on_rounded,
                                color: LumoraTokens.champagneGold,
                              ),
                            )),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildMoreTab() {
    final actions = [
      (
        'Camera Modes',
        'Photo, Pro, Video, Portrait, Night, Macro, Slow-Mo',
        Icons.camera_outlined,
        widget.onOpenModeSheet,
      ),
      (
        'Settings',
        'Video preset, Grid, Focus Peaking, Zebras, Storage',
        Icons.settings_outlined,
        widget.onOpenSettings,
      ),
      (
        'Pro Studio',
        widget.isPro ? 'Pro Studio Unlocked' : 'Unlock 3D LUTs, RAW & 60fps',
        Icons.workspace_premium_rounded,
        widget.onOpenPremium,
      ),
      (
        'Media Gallery & Editor',
        'View, enhance with C++17 & export photos/videos',
        Icons.auto_fix_high_outlined,
        widget.onOpenGallery,
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        const Text(
          'Studio & Tools',
          style: TextStyle(
            fontFamily: LumoraTokens.fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: LumoraTokens.pureWhite,
          ),
        ),
        const SizedBox(height: 12),
        for (final a in actions)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: LumoraTokens.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () {
                  HapticFeedback.selectionClick();
                  a.$4();
                },
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: LumoraTokens.champagneGold.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(a.$3, color: LumoraTokens.champagneGold, size: 20),
                ),
                title: Text(
                  a.$1,
                  style: const TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: LumoraTokens.pureWhite,
                  ),
                ),
                subtitle: Text(
                  a.$2,
                  style: const TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 11.5,
                    color: LumoraTokens.secondaryText,
                  ),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: LumoraTokens.titaniumSilver,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBottomNavBar(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0A0C12),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 66,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(
                icon: Icons.home_rounded,
                label: 'Home',
                active: _activeTab == _DashboardTab.home,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeTab = _DashboardTab.home);
                },
              ),
              _NavItem(
                icon: Icons.grid_view_rounded,
                label: 'Presets',
                active: _activeTab == _DashboardTab.presets,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeTab = _DashboardTab.presets);
                },
              ),
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  widget.onOpenCamera();
                },
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: LumoraTokens.obsidianBlack,
                    border: Border.all(
                      color: LumoraTokens.champagneGold,
                      width: 2.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: LumoraTokens.champagneGold.withValues(alpha: 0.22),
                        blurRadius: 14,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.photo_camera_rounded,
                    color: LumoraTokens.champagneGold,
                    size: 24,
                  ),
                ),
              ),
              _NavItem(
                icon: Icons.folder_outlined,
                label: 'Projects',
                active: _activeTab == _DashboardTab.projects,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeTab = _DashboardTab.projects);
                },
              ),
              _NavItem(
                icon: Icons.more_horiz_rounded,
                label: 'More',
                active: _activeTab == _DashboardTab.more,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeTab = _DashboardTab.more);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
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
    final color = active
        ? LumoraTokens.champagneGold
        : LumoraTokens.secondaryText;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              scale: active ? 1.12 : 1.0,
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              style: TextStyle(
                fontFamily: LumoraTokens.fontFamily,
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
              child: Text(label),
            ),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: active ? 18 : 0,
              height: 2.2,
              decoration: BoxDecoration(
                color: LumoraTokens.champagneGold,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StorageRingPainter extends CustomPainter {
  _StorageRingPainter({required this.ratio});

  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.43;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..color = LumoraTokens.elevatedSurface,
    );

    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * ratio,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(
          colors: [
            Color(0xFF4ADE80),
            Color(0xFF38BDF8),
            Color(0xFF4ADE80),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _StorageRingPainter oldDelegate) =>
      oldDelegate.ratio != ratio;
}

class _LensGridIcon extends StatelessWidget {
  const _LensGridIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF394152), Color(0xFF1A1F2B)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Center(
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(
              colors: [
                Color(0xFF60A5FA),
                Color(0xFF1E293B),
                Color(0xFF0B0E14),
              ],
            ),
            border: Border.all(color: LumoraTokens.titaniumSilver, width: 1.8),
          ),
        ),
      ),
    );
  }
}

class _VideoGridIcon extends StatelessWidget {
  const _VideoGridIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 32,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF8EA4C8), Color(0xFF283244)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: const Icon(
        Icons.videocam_rounded,
        color: Colors.white,
        size: 20,
      ),
    );
  }
}

class _GalleryGridIcon extends StatelessWidget {
  const _GalleryGridIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF60A5FA), Color(0xFF3B82F6)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
      ),
      child: const Icon(
        Icons.photo_outlined,
        color: Colors.white,
        size: 22,
      ),
    );
  }
}

class _EditorGridIcon extends StatelessWidget {
  const _EditorGridIcon();

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF60A5FA),
          Color(0xFFD6B779),
        ],
      ).createShader(bounds),
      child: const Icon(
        Icons.auto_fix_high_rounded,
        color: Colors.white,
        size: 32,
      ),
    );
  }
}

class _ColorGradingGridIcon extends StatelessWidget {
  const _ColorGradingGridIcon();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 38,
      height: 38,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 2,
            child: _circle(const Color(0xFFFACC15)),
          ),
          Positioned(
            bottom: 3,
            left: 3,
            child: _circle(const Color(0xFF38BDF8)),
          ),
          Positioned(
            bottom: 3,
            right: 3,
            child: _circle(const Color(0xFFF87171)),
          ),
        ],
      ),
    );
  }

  Widget _circle(Color c) => Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c.withValues(alpha: 0.72),
          border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
        ),
      );
}

class _SpringPressCard extends StatefulWidget {
  const _SpringPressCard({
    required this.onTap,
    required this.child,
  });

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_SpringPressCard> createState() => _SpringPressCardState();
}

class _SpringPressCardState extends State<_SpringPressCard> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _down = false),
      child: AnimatedScale(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        scale: _down ? 0.95 : 1.0,
        child: widget.child,
      ),
    );
  }
}

class _TimerGridIcon extends StatelessWidget {
  const _TimerGridIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: LumoraTokens.champagneGold.withValues(alpha: 0.85),
          width: 2.2,
        ),
        color: const Color(0xFF10141D),
      ),
      child: const Icon(
        Icons.schedule_rounded,
        color: Color(0xFF60A5FA),
        size: 20,
      ),
    );
  }
}
