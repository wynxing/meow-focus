import 'dart:convert';

enum SharedGoalAvailability {
  ready,
  demo,
  disconnected,
  secureRequired,
  unpaired,
  cooling,
  unsupported,
  pending,
  changed,
}

enum SharedGoalState { none, proposed, active, paused }

enum SharedGoalAction { propose, confirm, pause }

enum SharedGoalOutcome { applied, conflict, notAllowed }

/// Volatile binding for one screen snapshot. Session ID and epochs are not
/// persisted with the intention; they only reject stale in-process replies.
typedef SharedGoalScope = ({
  String serverUrl,
  String serverId,
  String sessionId,
  int userId,
  int coupleId,
  int catId,
  int partnerId,
  int connectionEpoch,
  int householdEpoch,
});

bool validGoalTimezone(String zone) =>
    zone == 'UTC' ||
    (zone.length <= 100 &&
        RegExp(r'^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)+$').hasMatch(zone) &&
        !zone.startsWith('posix/') &&
        !zone.startsWith('right/'));

bool _exactKeys(Map<String, dynamic> json, Set<String> keys) =>
    json.length == keys.length && json.keys.every(keys.contains);

class SharedGoalProgress {
  const SharedGoalProgress({
    required this.date,
    required this.totalMinutes,
    required this.selfMinutes,
    required this.reached,
  });
  final String date;
  final int totalMinutes, selfMinutes;
  final bool reached;

  factory SharedGoalProgress.fromJson(Map<String, dynamic> json, int target) {
    final date = json['date'],
        total = json['total_minutes'],
        self = json['self_minutes'],
        reached = json['reached'];
    if (!_exactKeys(json, {
          'date',
          'total_minutes',
          'self_minutes',
          'reached',
        }) ||
        date is! String ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        DateTime.tryParse('${date}T00:00:00Z')
                ?.toIso8601String()
                .substring(0, 10) !=
            date ||
        total is! int ||
        total < 0 ||
        self is! int ||
        self < 0 ||
        self > total ||
        reached is! bool ||
        reached != (total >= target)) {
      throw const FormatException('Invalid shared goal progress');
    }
    return SharedGoalProgress(
      date: date,
      totalMinutes: total,
      selfMinutes: self,
      reached: reached,
    );
  }
}

class SharedGoalView {
  const SharedGoalView._({
    required this.coupleId,
    required this.revision,
    required this.state,
    this.targetMinutes,
    this.timezone,
    this.proposedBySelf,
    this.activeFrom,
    this.progress,
  });
  final int coupleId, revision;
  final SharedGoalState state;
  final int? targetMinutes;
  final String? timezone;
  final bool? proposedBySelf;
  final DateTime? activeFrom;
  final SharedGoalProgress? progress;

  factory SharedGoalView.fromJson(Map<String, dynamic> json) {
    final cp = json['couple_id'], rev = json['revision'];
    final state = SharedGoalState.values
        .where((s) => s.name == json['state'])
        .firstOrNull;
    if (cp is! int || cp <= 0 || rev is! int || rev < 0 || state == null) {
      throw const FormatException('Invalid shared goal identity');
    }
    final keys = {'couple_id', 'revision', 'state'};
    if (state == SharedGoalState.none) {
      if (rev != 0 || !_exactKeys(json, keys)) {
        throw const FormatException('Unexpected inactive goal data');
      }
      return SharedGoalView._(coupleId: cp, revision: rev, state: state);
    }
    keys.addAll(['target_minutes', 'timezone']);
    final target = json['target_minutes'], zone = json['timezone'];
    if (rev < 1 ||
        target is! int ||
        target < 10 ||
        target > 180 ||
        zone is! String ||
        !validGoalTimezone(zone)) {
      throw const FormatException('Invalid consented goal configuration');
    }
    bool? mine;
    DateTime? since;
    SharedGoalProgress? progress;
    if (state == SharedGoalState.proposed) {
      keys.add('proposed_by_self');
      final who = json['proposed_by_self'];
      if (who is! bool) {
        throw const FormatException('Missing proposal identity');
      }
      mine = who;
    } else if (state == SharedGoalState.active) {
      keys.addAll(['active_from', 'progress']);
      final raw = json['active_from'];
      since = raw is String ? DateTime.tryParse(raw) : null;
      final values = json['progress'];
      if (since == null || !since.isUtc || values is! Map<String, dynamic>) {
        throw const FormatException('Invalid active goal');
      }
      progress = SharedGoalProgress.fromJson(values, target);
    }
    if (!_exactKeys(json, keys)) {
      throw const FormatException('Unexpected shared goal fields');
    }
    return SharedGoalView._(
      coupleId: cp,
      revision: rev,
      state: state,
      targetMinutes: target,
      timezone: zone,
      proposedBySelf: mine,
      activeFrom: since,
      progress: progress,
    );
  }
}

class SharedGoalCommand {
  const SharedGoalCommand._({
    required this.requestId,
    required this.coupleId,
    required this.expectedRevision,
    required this.action,
    this.targetMinutes,
    this.timezone,
  });
  final String requestId;
  final int coupleId, expectedRevision;
  final SharedGoalAction action;
  final int? targetMinutes;
  final String? timezone;

  factory SharedGoalCommand.create({
    required String requestId,
    required SharedGoalView view,
    required SharedGoalAction action,
    int? targetMinutes,
    String? timezone,
  }) {
    return SharedGoalCommand.fromJson({
      'request_id': requestId,
      'couple_id': view.coupleId,
      'expected_revision': view.revision,
      'action': action.name,
      if (action == SharedGoalAction.propose) ...{
        'target_minutes': targetMinutes,
        'timezone': timezone,
      },
    });
  }

  factory SharedGoalCommand.fromJson(Map<String, dynamic> json) {
    final key = json['request_id'],
        cp = json['couple_id'],
        rev = json['expected_revision'];
    final action = SharedGoalAction.values
        .where((a) => a.name == json['action'])
        .firstOrNull;
    if (key is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(key) ||
        cp is! int ||
        cp <= 0 ||
        rev is! int ||
        rev < 0 ||
        action == null) {
      throw const FormatException('Invalid goal intention');
    }
    final fields = {'request_id', 'couple_id', 'expected_revision', 'action'};
    int? target;
    String? zone;
    if (action == SharedGoalAction.propose) {
      fields.addAll(['target_minutes', 'timezone']);
      final t = json['target_minutes'], z = json['timezone'];
      if (t is! int ||
          t < 10 ||
          t > 180 ||
          z is! String ||
          !validGoalTimezone(z)) {
        throw const FormatException('Invalid proposal');
      }
      target = t;
      zone = z;
    }
    if (!_exactKeys(json, fields)) {
      throw const FormatException('Unexpected goal intention fields');
    }
    return SharedGoalCommand._(
      requestId: key,
      coupleId: cp,
      expectedRevision: rev,
      action: action,
      targetMinutes: target,
      timezone: zone,
    );
  }

  Map<String, dynamic> toJson() => {
    'request_id': requestId,
    'couple_id': coupleId,
    'expected_revision': expectedRevision,
    'action': action.name,
    if (action == SharedGoalAction.propose) ...{
      'target_minutes': targetMinutes,
      'timezone': timezone,
    },
  };
  String encode() => jsonEncode(toJson());
  factory SharedGoalCommand.decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid stored goal intention');
    }
    return SharedGoalCommand.fromJson(decoded);
  }
}

class SharedGoalReceipt {
  const SharedGoalReceipt._(this.outcome, this.revision);
  final SharedGoalOutcome outcome;
  final int revision;
  factory SharedGoalReceipt.fromJson(
    Map<String, dynamic> json,
    SharedGoalCommand cmd,
  ) {
    final rev = json['revision'];
    final outcome = switch (json['outcome']) {
      'applied' => SharedGoalOutcome.applied,
      'conflict' => SharedGoalOutcome.conflict,
      'not_allowed' => SharedGoalOutcome.notAllowed,
      _ => null,
    };
    if (!_exactKeys(json, {'request_id', 'outcome', 'revision'}) ||
        json['request_id'] != cmd.requestId ||
        rev is! int ||
        rev < 0 ||
        outcome == null ||
        (outcome == SharedGoalOutcome.applied &&
            rev != cmd.expectedRevision + 1) ||
        (outcome == SharedGoalOutcome.conflict &&
            rev == cmd.expectedRevision) ||
        (outcome == SharedGoalOutcome.notAllowed &&
            rev != cmd.expectedRevision)) {
      throw const FormatException('Unconfirmed goal receipt');
    }
    return SharedGoalReceipt._(outcome, rev);
  }
}
