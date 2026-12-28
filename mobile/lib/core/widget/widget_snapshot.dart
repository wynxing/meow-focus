/// The Android launcher is not an authenticated business client. Only this
/// closed, display-only schema may cross that boundary. No identifiers,
/// login material, free text, note content, history or partner information.
const widgetBreeds = {
  'orange',
  'calico',
  'ragdoll',
  'siamese',
  'british_shorthair',
};

enum WidgetCatVibe { resting, needsCare, playful }

class WidgetCatEvidence {
  const WidgetCatEvidence._(this.breed, this.vibe, this.observedAt);
  final String breed;
  final WidgetCatVibe vibe;
  final DateTime observedAt;

  /// Call ONLY for a verified, current secure-household dashboard after the
  /// actual response arrived. Never derive from UI fallback or demo defaults.
  static WidgetCatEvidence? fromVerifiedDashboard(
    Map<String, dynamic> cat,
    DateTime observedAt,
  ) {
    final breed = cat['breed'],
        mood = cat['mood'],
        status = cat['visual_status'];
    final satiety = cat['satiety'];
    if (breed is! String ||
        !widgetBreeds.contains(breed) ||
        mood is! int ||
        mood < 0 ||
        mood > 100 ||
        satiety is! int ||
        satiety < 0 ||
        satiety > 100 ||
        !{
          'energetic',
          'peckish',
          'hungry_alert',
          'hiding_box',
        }.contains(status) ||
        observedAt.millisecondsSinceEpoch <= 0) {
      return null;
    }
    final vibe =
        satiety <= 20 || status == 'hungry_alert' || status == 'hiding_box'
        ? WidgetCatVibe.needsCare
        : mood >= 90
        ? WidgetCatVibe.playful
        : WidgetCatVibe.resting;
    return WidgetCatEvidence._(breed, vibe, observedAt.toUtc());
  }
}

class WidgetFocusEvidence {
  const WidgetFocusEvidence._(this.confirmedAt, this.deadline);
  final DateTime confirmedAt, deadline;

  /// Call only after the original server start/recovery was acknowledged and
  /// the durable timer is actively running under the same secure account.
  /// An implausibly future deadline or a deadline already due is not a timer.
  static WidgetFocusEvidence? fromConfirmedRun({
    required DateTime confirmedAt,
    required DateTime deadline,
    required int targetMinutes,
  }) {
    final remaining = deadline.difference(confirmedAt);
    if (targetMinutes < 10 ||
        targetMinutes > 120 ||
        confirmedAt.millisecondsSinceEpoch <= 0 ||
        remaining <= Duration.zero ||
        remaining > Duration(minutes: targetMinutes)) {
      return null;
    }
    return WidgetFocusEvidence._(confirmedAt.toUtc(), deadline.toUtc());
  }
}

/// Observation, not promise of online/realtime status. The native widget must
/// display both actual observed times and compute only estimated remainder
/// from the original deadline. It cannot decide that a focus session completed.
class WidgetSnapshot {
  const WidgetSnapshot._(this.cat, this.focus);
  final WidgetCatEvidence cat;
  final WidgetFocusEvidence? focus;
  static const maxCatAge = Duration(hours: 24);

  static WidgetSnapshot? project({
    required bool currentSecureHousehold,
    required WidgetCatEvidence? cat,
    required WidgetFocusEvidence? focus,
    required DateTime now,
  }) {
    if (!currentSecureHousehold || cat == null) return null;
    final age = now.difference(cat.observedAt);
    if (age.isNegative || age >= maxCatAge) return null;
    // A focus record from the future (e.g. wall-clock rollback) is not shown.
    // At expiry the cached real deadline may produce 0 until the app refreshes;
    // no completion is asserted.
    final safeFocus = focus != null && !now.isBefore(focus.confirmedAt)
        ? focus
        : null;
    return WidgetSnapshot._(cat, safeFocus);
  }

  int? estimatedRemainingSeconds(DateTime now) {
    final run = focus;
    if (run == null || now.isBefore(run.confirmedAt)) return null;
    final remaining = (run.deadline.difference(now).inMilliseconds / 1000)
        .ceil();
    return remaining.clamp(0, 120 * 60);
  }

  Map<String, Object> toWire() => {
    'schema': 1,
    'breed': cat.breed,
    'vibe': cat.vibe.name,
    'cat_observed_at_ms': cat.observedAt.millisecondsSinceEpoch,
    if (focus != null) ...{
      'focus_confirmed_at_ms': focus!.confirmedAt.millisecondsSinceEpoch,
      'focus_deadline_ms': focus!.deadline.millisecondsSinceEpoch,
    },
  };
}
