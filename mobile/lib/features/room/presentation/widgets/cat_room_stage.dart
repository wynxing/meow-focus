import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../../core/assets/asset_manifest.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/paper_ui.dart';

/// Shared geometry for the 1152×2048 room scene so the sunflower bed back layer,
/// contact shadow, cat sprite, and front rim share one contact anchor across all
/// growth stages (1..4) without floating or clipping through the bed base.
class CatRoomAnchorLayout {
  const CatRoomAnchorLayout({
    required this.stage,
    required this.stageScale,
    required this.contactAnchor,
    required this.bedRect,
    required this.shadowRect,
    required this.catRect,
    required this.frontRimPeakY,
    required this.frontRimCenterY,
    required this.headPetZone,
  });

  static const double sceneWidth = 1152.0;
  static const double sceneHeight = 2048.0;

  /// Shared anchor aligned to the woven basket cavity in `home_bg_day.jpg`
  /// (basket spans x: 140..760, y: 1396..1690; bowl starts at y: 1752).
  static const Offset defaultContactAnchor = Offset(450.0, 1592.0);

  /// Sunflower bed cropped layers (`434×403`) placed over the wicker basket
  /// while keeping a clear gap above the ceramic food bowl (`y = 1752`).
  static const Rect defaultBedRect = Rect.fromLTWH(88.0, 1198.0, 718.0, 524.0);

  /// Normalized height of the front rim inside `decor_sunflower_bed_front.png`.
  /// Side petal crests sit at `244/403`, center dip sits at `285/403`.
  static const double _frontRimPeakNormY = 244.0 / 403.0;
  static const double _frontRimCenterNormY = 285.0 / 403.0;

  /// Base cat sprite square size at stage 1 (`1024×1024` v2 transparent masters).
  static const double catBaseSize = 560.0;

  /// Normalized bottom edge of paws/belly across all 5 v2 home cat sprites
  /// (`orange` 0.951, `calico` 0.955, `ragdoll` 0.957, `siamese` 0.963,
  /// `british_shorthair` 0.957).
  static const double catContactNormY = 0.955;

  /// Horizontal center of visible cat bounds (`u ≈ 0.502`).
  static const double catContactNormX = 0.502;

  /// Growth factor applied around [contactAnchor].
  static double scaleForStage(int stage) {
    final clamped = stage.clamp(1, 4);
    return 1.0 + (clamped - 1) * 0.035;
  }

  final int stage;
  final double stageScale;
  final Offset contactAnchor;
  final Rect bedRect;
  final Rect shadowRect;
  final Rect catRect;
  final double frontRimPeakY;
  final double frontRimCenterY;
  final Rect headPetZone;

  factory CatRoomAnchorLayout.forStage(int stage) {
    final clamped = stage.clamp(1, 4);
    final scale = scaleForStage(clamped);
    final anchor = defaultContactAnchor;
    final bed = defaultBedRect;

    final catSide = catBaseSize * scale;
    final catLeft = anchor.dx - catSide * catContactNormX;
    final catTop = anchor.dy - catSide * catContactNormY;
    final catRect = Rect.fromLTWH(catLeft, catTop, catSide, catSide);

    // Contact shadow sits directly on the cushion behind the front rim,
    // constrained to the inner bed cavity width so it never spills off petals.
    final shadowWidth = (448.0 * scale).clamp(400.0, 520.0);
    final shadowHeight = (104.0 * scale).clamp(92.0, 122.0);
    final shadowRect = Rect.fromLTWH(
      anchor.dx - shadowWidth / 2,
      anchor.dy - shadowHeight * 0.72,
      shadowWidth,
      shadowHeight,
    );

    // Interactive petting zone covers the cat head & ears while staying above
    // the front rim and clear of the food bowl hot zone (y >= 1700).
    final headPetZone = Rect.fromLTWH(
      catLeft + catSide * 0.06,
      catTop + catSide * 0.04,
      catSide * 0.58,
      catSide * 0.52,
    );

    return CatRoomAnchorLayout(
      stage: clamped,
      stageScale: scale,
      contactAnchor: anchor,
      bedRect: bed,
      shadowRect: shadowRect,
      catRect: catRect,
      frontRimPeakY: bed.top + bed.height * _frontRimPeakNormY,
      frontRimCenterY: bed.top + bed.height * _frontRimCenterNormY,
      headPetZone: headPetZone,
    );
  }
}

/// Localized soft-body displacement field for petting the cat's crown and ears.
///
/// Eyes (`v ≈ 0.31..0.37`), nose/muzzle (`v ≈ 0.38..0.48`), chest, paws
/// (`v ≈ 0.85..0.96`), body, and tail (`u >= 0.64`) stay strictly locked at
/// `Offset.zero` so facial features and bed contact never warp or float.
class CatHeadDeformField {
  const CatHeadDeformField._();

  /// Head crown center in normalized `[0, 1]` coordinates of `cat_*_home.png`.
  static const Offset crownCenter = Offset(0.335, 0.215);

  /// Hard protection cutoff above the eyes (`v >= 0.305` => zero deformation).
  static const double browCutoffY = 0.305;

  /// Upper crown region reaching full squish compliance.
  static const double crownFullY = 0.165;

  /// Maximum normalized downward squish when fully pressed on the crown.
  static const double maxPressDownNorm = 0.046;

  /// Maximum horizontal ear-splay ratio relative to crown center when pressed.
  static const double maxEarSplayRatio = 0.22;

  /// Maximum normalized follow offset along finger drag.
  static const double maxDragFollowX = 0.042;
  static const double maxDragFollowY = 0.022;

  static double _smoothstep(double edge0, double edge1, double x) {
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  /// Weight in `[0, 1]` strictly isolating the crown & ears from face/body/paws.
  static double regionWeight(Offset uv) {
    if (uv.dy >= browCutoffY || uv.dx <= 0.03 || uv.dx >= 0.64) {
      return 0.0;
    }
    final vMask = _smoothstep(browCutoffY, crownFullY, uv.dy);
    final leftMask = _smoothstep(0.03, 0.11, uv.dx);
    final rightMask = _smoothstep(0.64, 0.54, uv.dx);
    return vMask * leftMask * rightMask;
  }

  /// Computes normalized vertex displacement `(du, dv)` at source coordinate [uv].
  static Offset computeDisplacement(
    Offset uv, {
    required double press,
    required Offset drag,
    required Offset touchUv,
  }) {
    final clampedPress = press.clamp(-0.25, 1.0);
    final dxDrag = drag.dx.clamp(-1.0, 1.0);
    final dyDrag = drag.dy.clamp(-1.0, 1.0);
    if (clampedPress.abs() <= 0.0001 && dxDrag.abs() <= 0.0001 && dyDrag.abs() <= 0.0001) {
      return Offset.zero;
    }

    final baseW = regionWeight(uv);
    if (baseW <= 0.0) {
      return Offset.zero;
    }

    final tx = touchUv.dx.clamp(0.12, 0.54);
    final ty = touchUv.dy.clamp(0.09, 0.27);
    final du = (uv.dx - tx) / 0.19;
    final dv = (uv.dy - ty) / 0.13;
    final prox = math.exp(-0.5 * (du * du + dv * dv));
    final influence = baseW * (0.42 + 0.58 * prox);

    final dispX = influence * (clampedPress * (uv.dx - crownCenter.dx) * maxEarSplayRatio + dxDrag * maxDragFollowX);
    final dispY = influence * (clampedPress * maxPressDownNorm + dyDrag * maxDragFollowY);
    return Offset(dispX, dispY);
  }
}

/// 满屏 2.5D 小屋舞台（改版 v2）：
/// 一张 1152×2048 的手绘场景板铺满屏幕，太阳花猫窝拆分为后层（含内垫）与前缘（三片花瓣），
/// 共用接触锚点夹住接触阴影与猫咪，避免悬空或穿模；摸头采用局部网格柔性形变，
/// 保护五官与爪子，且视觉/触感反馈与 `petCat()` 每日奖励次数解耦。
class CatRoomStage extends StatefulWidget {
  const CatRoomStage({
    super.key,
    required this.cat,
    required this.actionState,
    required this.lightingMode,
    required this.latestNote,
    required this.showStarryWall,
    this.showSunflowerBed = false,
    this.showFeatherToy = false,
    required this.onTapCat,
    required this.onTapBowl,
  });

  final CatState cat;
  final CatActionState actionState;
  final RoomLightingMode lightingMode;
  final String latestNote;
  final bool showStarryWall;
  final bool showSunflowerBed;
  final bool showFeatherToy;
  final VoidCallback onTapCat;
  final VoidCallback onTapBowl;

  @override
  State<CatRoomStage> createState() => _CatRoomStageState();
}

class _CatRoomStageState extends State<CatRoomStage> with TickerProviderStateMixin {
  late final AnimationController _breathCtrl;
  late final AnimationController _pressCtrl;
  late final AnimationController _releaseCtrl;
  late final AnimationController _marksCtrl;

  // Active petting gesture state (independent from daily reward quota).
  int? _activePointerId;
  bool _rewardSettledForPointer = false;
  Offset _pointerDownLocal = Offset.zero;
  Offset _touchUv = CatHeadDeformField.crownCenter;
  Offset _dragTarget = Offset.zero;
  Offset _dragCurrent = Offset.zero;

  // Recovery snapshot so releasing mid-press or mid-drag eases smoothly from current state.
  double _releaseStartPress = 0.0;
  Offset _releaseStartDrag = Offset.zero;
  bool _isHolding = false;

  // Cached decoded cat ui.Image and static mesh shader/texCoords for Canvas.drawVertices.
  ui.Image? _catImage;
  ui.ImageShader? _catShader;
  Float32List? _catTexCoords;
  ImageStream? _catImageStream;
  ImageStreamListener? _catImageListener;
  String? _loadedAsset;

  @override
  void initState() {
    super.initState();
    _breathCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))..repeat(reverse: true);
    _pressCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 140));
    _releaseCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));
    _marksCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));

    _releaseCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && !_isHolding && mounted) {
        _releaseStartPress = 0.0;
        _releaseStartDrag = Offset.zero;
        _dragCurrent = Offset.zero;
      }
    });
  }

  void _updateCachedCatImage(ui.Image? image) {
    if (identical(_catImage, image)) return;
    _catShader?.dispose();
    _catImage = image;
    if (image == null) {
      _catShader = null;
      _catTexCoords = null;
      return;
    }
    _catShader = ui.ImageShader(
      image,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.high,
    );
    _catTexCoords = _CatSoftHeadPainter.buildTexCoords(
      image.width.toDouble(),
      image.height.toDouble(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveCatImage();
  }

  @override
  void didUpdateWidget(covariant CatRoomStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cat.breed != widget.cat.breed) {
      _resolveCatImage();
    }
  }

  void _resolveCatImage() {
    final asset = AssetManifest.v2CatAsset(widget.cat.breed, study: false);
    if (_loadedAsset == asset && _catImageStream != null) return;
    _loadedAsset = asset;
    _detachImageStream();
    final provider = AssetImage(asset);
    final stream = provider.resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (info, synchronousCall) {
        if (!mounted) return;
        if (synchronousCall) {
          _updateCachedCatImage(info.image);
        } else {
          setState(() => _updateCachedCatImage(info.image));
        }
      },
      onError: (_, __) {
        if (mounted) setState(() => _updateCachedCatImage(null));
      },
    );
    _catImageStream = stream;
    _catImageListener = listener;
    stream.addListener(listener);
  }

  void _detachImageStream() {
    if (_catImageStream != null && _catImageListener != null) {
      _catImageStream!.removeListener(_catImageListener!);
    }
    _catImageStream = null;
    _catImageListener = null;
  }

  @override
  void dispose() {
    _detachImageStream();
    _catShader?.dispose();
    _catShader = null;
    _catTexCoords = null;
    _breathCtrl.dispose();
    _pressCtrl.dispose();
    _releaseCtrl.dispose();
    _marksCtrl.dispose();
    super.dispose();
  }

  double get _currentPressAmount {
    if (_isHolding) {
      return Curves.easeOutCubic.transform(_pressCtrl.value);
    }
    if (_releaseCtrl.isAnimating || _releaseStartPress.abs() > 0.0001) {
      final elastic = Curves.elasticOut.transform(_releaseCtrl.value);
      final remaining = (1.0 - elastic).clamp(-0.22, 1.0);
      return (_releaseStartPress * remaining).clamp(-0.22, 1.0);
    }
    return 0.0;
  }

  Offset get _currentDragAmount {
    if (_isHolding) {
      return _dragCurrent;
    }
    if (_releaseCtrl.isAnimating || _releaseStartDrag != Offset.zero) {
      final elastic = Curves.elasticOut.transform(_releaseCtrl.value);
      final remaining = (1.0 - elastic).clamp(-0.28, 1.0);
      return _releaseStartDrag * remaining;
    }
    return Offset.zero;
  }

  Offset _localToCatUv(Offset localInZone, Rect zone, Rect catRect) {
    final scenePt = Offset(zone.left + localInZone.dx, zone.top + localInZone.dy);
    final u = ((scenePt.dx - catRect.left) / catRect.width).clamp(0.0, 1.0);
    final v = ((scenePt.dy - catRect.top) / catRect.height).clamp(0.0, 1.0);
    return Offset(u, v);
  }

  void _handlePointerDown(PointerDownEvent event, CatRoomAnchorLayout layout) {
    if (_activePointerId != null) return;
    _activePointerId = event.pointer;
    _rewardSettledForPointer = false;
    _pointerDownLocal = event.localPosition;
    _touchUv = _localToCatUv(event.localPosition, layout.headPetZone, layout.catRect);
    _dragTarget = Offset.zero;
    _dragCurrent = Offset.zero;
    _isHolding = true;
    _releaseCtrl.stop();
    _releaseStartPress = 0.0;
    _releaseStartDrag = Offset.zero;
    _pressCtrl.forward(from: 0);
    _marksCtrl.forward(from: 0);
    setState(() {});
  }

  void _handlePointerMove(PointerMoveEvent event, CatRoomAnchorLayout layout) {
    if (event.pointer != _activePointerId) return;
    final delta = event.localPosition - _pointerDownLocal;
    final normX = (delta.dx / (layout.headPetZone.width * 0.42)).clamp(-1.0, 1.0);
    final normY = (delta.dy / (layout.headPetZone.height * 0.42)).clamp(-1.0, 1.0);
    setState(() {
      _touchUv = _localToCatUv(event.localPosition, layout.headPetZone, layout.catRect);
      _dragTarget = Offset(normX, normY);
      _dragCurrent = _dragTarget;
    });
  }

  void _finishGesture({required bool settleReward}) {
    final shouldReward = settleReward && !_rewardSettledForPointer;
    _rewardSettledForPointer = true;
    _activePointerId = null;
    _releaseStartPress = _currentPressAmount;
    _releaseStartDrag = _dragCurrent;
    _isHolding = false;
    _pressCtrl.stop();
    _dragTarget = Offset.zero;
    _releaseCtrl.forward(from: 0);
    if (shouldReward) {
      widget.onTapCat();
    }
    setState(() {});
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointerId) return;
    _finishGesture(settleReward: true);
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointerId) return;
    _finishGesture(settleReward: false);
  }

  void _handleSemanticPet() {
    _touchUv = CatHeadDeformField.crownCenter;
    _isHolding = false;
    _releaseStartPress = 1.0;
    _releaseStartDrag = Offset.zero;
    _releaseCtrl.forward(from: 0);
    _marksCtrl.forward(from: 0);
    widget.onTapCat();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isNight = widget.lightingMode == RoomLightingMode.night;
    final catAsset = AssetManifest.v2CatAsset(widget.cat.breed, study: false);
    final layout = CatRoomAnchorLayout.forStage(widget.cat.stage);

    final scene = SizedBox(
      width: CatRoomAnchorLayout.sceneWidth,
      height: CatRoomAnchorLayout.sceneHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Image.asset(
              AssetManifest.v2HomeBackground,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => const ColoredBox(color: AppTheme.risoPaper),
            ),
          ),
          // 1. 太阳花猫窝后层（含后瓣与陶土内垫），位于接触阴影与猫咪下方
          if (widget.showSunflowerBed)
            Positioned.fromRect(
              key: const ValueKey('sunflower-bed-back'),
              rect: layout.bedRect,
              child: Image.asset(
                AssetManifest.v2SunflowerBedBack,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.high,
              ),
            ),
          if (widget.showStarryWall)
            Positioned(
              left: 838,
              top: 562,
              width: 244,
              height: 244,
              child: Image.asset(AssetManifest.v2ItemIcons['decor_starry_wall']!, fit: BoxFit.contain),
            ),
          if (widget.showFeatherToy)
            Positioned(
              left: 858,
              top: 1452,
              width: 218,
              height: 218,
              child: Transform.rotate(
                angle: -0.25,
                child: Image.asset(AssetManifest.v2ItemIcons['toy_feather']!, fit: BoxFit.contain),
              ),
            ),
          // 2. 接触阴影（共用 contactAnchor，位于猫与窝前缘之间，压住贴纸感）
          Positioned.fromRect(
            key: const ValueKey('cat-contact-shadow'),
            rect: layout.shadowRect,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.risoInk.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.all(
                    Radius.elliptical(layout.shadowRect.width / 2, layout.shadowRect.height / 2),
                  ),
                ),
              ),
            ),
          ),
          // 3. 猫咪本体：底部接触点锁在 contactAnchor，呼吸轻微起伏，摸头走局部顶点柔性形变
          Positioned.fromRect(
            key: const ValueKey('cat-sprite-layer'),
            rect: layout.catRect,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([_breathCtrl, _pressCtrl, _releaseCtrl]),
                builder: (context, _) {
                  final breath = 1.0 + 0.01 * math.sin(_breathCtrl.value * math.pi);
                  final press = _currentPressAmount;
                  final drag = _currentDragAmount;
                  return Transform.scale(
                    scaleY: breath,
                    scaleX: 1.0 + (breath - 1.0) * 0.4,
                    alignment: const Alignment(0.0, CatRoomAnchorLayout.catContactNormY * 2 - 1),
                    child: _catImage != null && _catShader != null && _catTexCoords != null
                        ? CustomPaint(
                            key: const ValueKey('cat-soft-head-view'),
                            painter: _CatSoftHeadPainter(
                              image: _catImage!,
                              shader: _catShader!,
                              texCoords: _catTexCoords!,
                              press: press,
                              drag: drag,
                              touchUv: _touchUv,
                            ),
                          )
                        : Image.asset(
                            catAsset,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.high,
                          ),
                  );
                },
              ),
            ),
          ),
          // 4. 太阳花猫窝前缘（三片前景花瓣），压在猫咪与接触阴影前方，自然托住爪底
          if (widget.showSunflowerBed)
            Positioned.fromRect(
              key: const ValueKey('sunflower-bed-front'),
              rect: layout.bedRect,
              child: IgnorePointer(
                child: Image.asset(
                  AssetManifest.v2SunflowerBedFront,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          // 5. 摸头波纹与小脚印反馈（独立于每日奖励次数）
          Positioned.fromRect(
            rect: layout.catRect,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([_pressCtrl, _marksCtrl]),
                builder: (context, _) {
                  final active = _isHolding || _marksCtrl.isAnimating;
                  if (!active) return const SizedBox.shrink();
                  final t = _marksCtrl.isAnimating ? _marksCtrl.value : 0.25;
                  final origin = Offset(
                    _touchUv.dx * layout.catRect.width,
                    _touchUv.dy * layout.catRect.height,
                  );
                  return CustomPaint(
                    painter: _PetMarksPainter(t, origin, holding: _isHolding),
                  );
                },
              ),
            ),
          ),
          // 6. 摸头交互热区（覆盖头部与耳朵，使用 Listener 直接响应按住/滑动/松手/取消）
          Positioned.fromRect(
            rect: layout.headPetZone,
            child: Semantics(
              button: true,
              label: '摸摸猫头',
              onTap: _handleSemanticPet,
              child: Listener(
                key: const ValueKey('room-cat-pet-zone'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => _handlePointerDown(e, layout),
                onPointerMove: (e) => _handlePointerMove(e, layout),
                onPointerUp: _handlePointerUp,
                onPointerCancel: _handlePointerCancel,
                child: const SizedBox.expand(),
              ),
            ),
          ),
          // 食盆热区（画面下方偏左的白色瓷碗）
          Positioned(
            left: 250,
            top: 1700,
            width: 430,
            height: 290,
            child: Semantics(
              button: true,
              label: '喂食',
              child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: widget.onTapBowl),
            ),
          ),
          if (widget.latestNote.trim().isNotEmpty)
            Positioned(
              left: 520,
              top: 890,
              width: 300,
              child: Transform.rotate(
                angle: 0.025,
                child: InkPanel(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
                  radius: 16,
                  child: Text(
                    widget.latestNote,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: 'MeowSans', fontSize: 34, height: 1.25, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                  ),
                ),
              ),
            ),
          const Positioned.fill(child: PaperGrain(opacity: 0.42)),
        ],
      ),
    );

    final tinted = isNight
        ? ColorFiltered(
            colorFilter: const ColorFilter.matrix([
              0.66, 0, 0, 0, 14,
              0, 0.62, 0, 0, 16,
              0, 0, 0.72, 0, 36,
              0, 0, 0, 1, 0,
            ]),
            child: scene,
          )
        : scene;

    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        alignment: Alignment.center,
        child: tinted,
      ),
    );
  }
}

class _CatSoftHeadPainter extends CustomPainter {
  _CatSoftHeadPainter({
    required this.image,
    required this.shader,
    required this.texCoords,
    required this.press,
    required this.drag,
    required this.touchUv,
  });

  static const int _grid = 18;
  static const int _vertexCount = (_grid + 1) * (_grid + 1);

  static final List<Offset> _baseUvs = _buildBaseUvs();
  static final Uint16List _indices = _buildIndices();

  static List<Offset> _buildBaseUvs() {
    final list = <Offset>[];
    for (var r = 0; r <= _grid; r++) {
      final v = r / _grid;
      for (var c = 0; c <= _grid; c++) {
        list.add(Offset(c / _grid, v));
      }
    }
    return List.unmodifiable(list);
  }

  static Uint16List _buildIndices() {
    final indices = Uint16List(_grid * _grid * 6);
    var ii = 0;
    for (var r = 0; r < _grid; r++) {
      for (var c = 0; c < _grid; c++) {
        final tl = r * (_grid + 1) + c;
        final tr = tl + 1;
        final bl = tl + (_grid + 1);
        final br = bl + 1;
        indices[ii++] = tl;
        indices[ii++] = tr;
        indices[ii++] = bl;
        indices[ii++] = tr;
        indices[ii++] = br;
        indices[ii++] = bl;
      }
    }
    return indices;
  }

  static Float32List buildTexCoords(double srcWidth, double srcHeight) {
    final coords = Float32List(_vertexCount * 2);
    for (var i = 0; i < _vertexCount; i++) {
      final uv = _baseUvs[i];
      coords[i * 2] = uv.dx * srcWidth;
      coords[i * 2 + 1] = uv.dy * srcHeight;
    }
    return coords;
  }

  final ui.Image image;
  final ui.ImageShader shader;
  final Float32List texCoords;
  final double press;
  final Offset drag;
  final Offset touchUv;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final dst = _containRect(src.size, size);

    final isResting = press.abs() <= 0.0001 && drag.dx.abs() <= 0.0001 && drag.dy.abs() <= 0.0001;
    if (isResting) {
      canvas.drawImageRect(
        image,
        src,
        dst,
        Paint()..filterQuality = FilterQuality.high,
      );
      return;
    }

    final positions = Float32List(_vertexCount * 2);
    for (var i = 0; i < _vertexCount; i++) {
      final uv = _baseUvs[i];
      final disp = CatHeadDeformField.computeDisplacement(
        uv,
        press: press,
        drag: drag,
        touchUv: touchUv,
      );
      positions[i * 2] = dst.left + (uv.dx + disp.dx) * dst.width;
      positions[i * 2 + 1] = dst.top + (uv.dy + disp.dy) * dst.height;
    }

    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: texCoords,
      indices: _indices,
    );
    canvas.drawVertices(
      vertices,
      BlendMode.srcOver,
      Paint()
        ..shader = shader
        ..filterQuality = FilterQuality.high,
    );
    vertices.dispose();
  }

  Rect _containRect(Size input, Size output) {
    final fitted = applyBoxFit(BoxFit.contain, input, output);
    final destSize = fitted.destination;
    return Alignment.center.inscribe(destSize, Offset.zero & output);
  }

  @override
  bool shouldRepaint(covariant _CatSoftHeadPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.shader != shader ||
      oldDelegate.texCoords != texCoords ||
      oldDelegate.press != press ||
      oldDelegate.drag != drag ||
      oldDelegate.touchUv != touchUv;
}

class _PetMarksPainter extends CustomPainter {
  _PetMarksPainter(this.t, this.origin, {required this.holding});

  final double t;
  final Offset origin;
  final bool holding;

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = holding ? 0.88 : (1 - t).clamp(0.0, 1.0);
    final paint = Paint()
      ..color = AppTheme.risoTerracottaDeep.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    final center = Offset(origin.dx.clamp(60.0, size.width - 60), origin.dy.clamp(60.0, size.height - 60));
    final radius = 26 + 42 * t;
    for (var i = 0; i < 3; i++) {
      final a0 = -math.pi * 0.85 + i * 0.5;
      final a1 = a0 + 0.32;
      final refract = Path()..arcTo(Rect.fromCircle(center: center, radius: radius + i * 14), a0, a1 - a0, false);
      canvas.drawPath(refract, paint);
    }
    final pawPaint = Paint()..color = AppTheme.risoInk.withValues(alpha: opacity * 0.85);
    final pawCenter = Offset(center.dx + 78 * t, center.dy - 96 * t);
    canvas.drawCircle(pawCenter, 10, pawPaint);
    for (final d in [const Offset(-15, -13), const Offset(0, -20), const Offset(15, -13)]) {
      canvas.drawCircle(pawCenter + d, 5.5, pawPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PetMarksPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.origin != origin || oldDelegate.holding != holding;
}
