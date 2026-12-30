import 'dart:math' as math;

/// Local, purely visual companionship. It neither changes the cat's stats nor
/// rewards the owner; not opening the room can never cause a missed moment.
enum CatLifeMoment { quiet, slowBlink, listening, curious, tailPlay, dozing }

/// The little cat responds to the room as presented by the existing model.
/// No new server state or clock-based mood deductions are needed.
class CatLifeContext {
  const CatLifeContext({
    required this.catId,
    required this.breed,
    required this.mood,
    required this.satiety,
    required this.nightLighting,
    this.hasFeatherToy = false,
  });

  final int catId;
  final String breed;
  final int mood;
  final int satiety;
  final bool nightLighting;
  final bool hasFeatherToy;
}

/// Bounded, normalized whole-body rig targets. A single eased strength blends
/// in/out of the original independent blink/ear/tail behavior.
class CatLifeExpression {
  const CatLifeExpression({
    this.moment = CatLifeMoment.quiet,
    this.strength = 0,
    this.lid = 0,
    this.gazeX = 0,
    this.gazeY = 0,
    this.leftEar = 0,
    this.rightEar = 0,
    this.tailEnergy = 0,
    this.headTilt = 0,
    this.headDip = 0,
  });

  static const rest = CatLifeExpression();

  final CatLifeMoment moment;
  final double strength;
  final double lid;
  final double gazeX;
  final double gazeY;
  final double leftEar;
  final double rightEar;
  final double tailEnergy;
  final double headTilt;
  final double headDip;
}

/// Schedules short, coordinated idle moments separated by real breathing room.
/// Uses *visible simulation seconds*, not wall-clock catch-up: leaving the app
/// cannot queue animations or consume interactions. Time of day is sampled
/// only when choosing the next moment, with an injectable clock for tests.
class CatLifeSimulation {
  CatLifeSimulation({
    required CatLifeContext context,
    int? seed,
    DateTime Function()? now,
  }) : _context = context,
       _random = math.Random(seed),
       _now = now ?? DateTime.now {
    _nextIn = _range(3.5, 6);
  }

  CatLifeContext _context;
  final math.Random _random;
  final DateTime Function() _now;
  CatLifeMoment _moment = CatLifeMoment.quiet;
  CatLifeMoment _previous = CatLifeMoment.quiet;
  double _nextIn = 0;
  double _elapsed = 0;
  double _duration = 1;
  double _recentInteraction = 0;
  double _direction = 1;

  CatLifeMoment get moment => _moment;

  double _range(double min, double max) =>
      min + _random.nextDouble() * (max - min);

  void updateContext(CatLifeContext next) {
    if (next.catId != _context.catId || next.breed != _context.breed) {
      cancel();
      _previous = CatLifeMoment.quiet;
      _recentInteraction = 0;
    }
    _context = next;
  }

  /// Petting and prop taps take priority over autonomous behavior. Recent
  /// interaction makes a later warm blink more likely, never immediate spam.
  void noteInteraction() {
    cancel();
    _recentInteraction = 22;
  }

  void cancel() {
    _moment = CatLifeMoment.quiet;
    _elapsed = 0;
    _nextIn = _range(3.5, 6);
  }

  /// The breed differences are deliberately gentle tendencies, not rules.
  /// Each of the five cats can discover every moment.
  Map<CatLifeMoment, double> _weights() {
    final hour = _now().hour;
    final sleepy = _context.nightLighting || hour >= 21 || hour < 6;
    final comfy = _context.mood >= 75 && _context.satiety >= 35;
    final weights = <CatLifeMoment, double>{
      CatLifeMoment.slowBlink: 2.0 + (_recentInteraction > 0 ? 2.0 : 0.0),
      CatLifeMoment.listening: 2.2,
      CatLifeMoment.curious: 2.6,
      CatLifeMoment.tailPlay: comfy ? 3.2 : 1.1,
      CatLifeMoment.dozing: sleepy ? 5.4 : 1.4,
    };

    // All of these are available to all breeds. Only the idle odds differ.
    switch (_context.breed) {
      case 'orange':
        weights[CatLifeMoment.tailPlay] =
            weights[CatLifeMoment.tailPlay]! * 1.35;
        break;
      case 'calico':
        weights[CatLifeMoment.curious] = weights[CatLifeMoment.curious]! * 1.4;
        break;
      case 'ragdoll':
        weights[CatLifeMoment.slowBlink] =
            weights[CatLifeMoment.slowBlink]! * 1.4;
        break;
      case 'siamese':
        weights[CatLifeMoment.listening] =
            weights[CatLifeMoment.listening]! * 1.4;
        break;
      case 'british_shorthair':
        weights[CatLifeMoment.dozing] = weights[CatLifeMoment.dozing]! * 1.4;
        break;
    }
    if (_context.hasFeatherToy && comfy) {
      weights[CatLifeMoment.tailPlay] = weights[CatLifeMoment.tailPlay]! * 1.25;
      weights[CatLifeMoment.curious] = weights[CatLifeMoment.curious]! * 1.15;
    }
    if (sleepy) {
      weights[CatLifeMoment.tailPlay] = weights[CatLifeMoment.tailPlay]! * 0.45;
    }

    // Don't repeat the same vignette in two consecutive moments.
    weights.remove(_previous);
    return weights;
  }

  void _startMoment() {
    final weights = _weights();
    final total = weights.values.fold(0.0, (a, b) => a + b);
    var choice = _random.nextDouble() * total;
    for (final entry in weights.entries) {
      choice -= entry.value;
      if (choice <= 0) {
        _moment = entry.key;
        break;
      }
    }
    // Defensive fallback for floating point round-off.
    if (_moment == CatLifeMoment.quiet) _moment = weights.keys.last;
    _previous = _moment;
    _elapsed = 0;
    _direction = _random.nextBool() ? 1 : -1;
    _duration = switch (_moment) {
      CatLifeMoment.slowBlink => _range(1.4, 2.2),
      CatLifeMoment.listening => _range(2.0, 3.0),
      CatLifeMoment.curious => _range(2.8, 4.0),
      CatLifeMoment.tailPlay => _range(2.5, 3.8),
      CatLifeMoment.dozing => _range(4.5, 7.0),
      CatLifeMoment.quiet => 1.0,
    };
  }

  /// Advance only when idle motion is allowed and the user is not interacting.
  CatLifeExpression step(double dt, {required bool allowed}) {
    if (!allowed) {
      if (_moment != CatLifeMoment.quiet) cancel();
      return CatLifeExpression.rest;
    }
    if (!dt.isFinite || dt <= 0) return CatLifeExpression.rest;
    final seconds = dt.clamp(0.0, 0.05);
    _recentInteraction = math.max(0, _recentInteraction - seconds);

    if (_moment == CatLifeMoment.quiet) {
      _nextIn -= seconds;
      if (_nextIn > 0) return CatLifeExpression.rest;
      _startMoment();
    }
    _elapsed += seconds;
    if (_elapsed >= _duration) {
      _moment = CatLifeMoment.quiet;
      _nextIn = _range(5, 11);
      return CatLifeExpression.rest;
    }

    final t = _elapsed / _duration;
    final envelope = _smooth(t / 0.23) * _smooth((1 - t) / 0.29);
    final side = _direction;
    // Compose a small readable action rather than moving every joint together.
    // The rig applies its own existing damped springs and anatomical limits.
    switch (_moment) {
      case CatLifeMoment.slowBlink:
        return CatLifeExpression(
          moment: _moment,
          strength: envelope,
          lid: 0.93,
          gazeY: 0.03,
          leftEar: -0.14,
          rightEar: 0.14,
          headDip: 0.15,
          tailEnergy: 0.08,
        );
      case CatLifeMoment.listening:
        final flick = math.sin(t * math.pi * 3).abs();
        return CatLifeExpression(
          moment: _moment,
          strength: envelope,
          lid: 0.01,
          gazeX: side * 0.55,
          gazeY: -0.12,
          leftEar: side < 0 ? -0.82 * flick : 0.12,
          rightEar: side > 0 ? 0.82 * flick : -0.12,
          tailEnergy: 0.10,
          headTilt: side * 0.29,
        );
      case CatLifeMoment.curious:
        // First notice something above, then look a little downwards.
        return CatLifeExpression(
          moment: _moment,
          strength: envelope,
          gazeX: side * (0.35 + 0.33 * math.sin(t * math.pi)),
          gazeY: -0.22 + 0.46 * _smooth(t),
          headTilt: side * 0.24,
          leftEar: -0.16,
          rightEar: 0.22,
          tailEnergy: 0.18,
        );
      case CatLifeMoment.tailPlay:
        final wave = math.sin(t * 3 * math.pi);
        return CatLifeExpression(
          moment: _moment,
          strength: envelope,
          gazeX: 0.48 + 0.12 * wave,
          gazeY: 0.39,
          leftEar: -0.28,
          rightEar: 0.2,
          tailEnergy: 0.84,
          headTilt: 0.18,
          headDip: 0.22,
        );
      case CatLifeMoment.dozing:
        final drowsy = 0.88 + 0.10 * _smooth(t / 0.40);
        return CatLifeExpression(
          moment: _moment,
          strength: envelope,
          lid: drowsy,
          gazeY: 0.12,
          leftEar: -0.17,
          rightEar: 0.17,
          tailEnergy: 0,
          headDip: 0.34,
        );
      case CatLifeMoment.quiet:
        return CatLifeExpression.rest;
    }
  }

  static double _smooth(double value) {
    final v = value.clamp(0.0, 1.0);
    return v * v * (3 - 2 * v);
  }
}
