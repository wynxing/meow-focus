import 'dart:convert';
import 'dart:math';

/// Device-side write-ahead record for one focus intention. Never stores a
/// credential; the current authenticated connection must match before any IO.
class FocusRun {
  const FocusRun({
    required this.key,
    required this.online,
    required this.userId,
    required this.serverUrl,
    this.serverId,
    required this.minutes,
    required this.tag,
    required this.noise,
    required this.dualSync,
    required this.phase,
    required this.endsAt,
    this.sessionId,
    this.legacy = false,
  });

  final String key;
  final bool online;
  final int userId;
  final String serverUrl;
  final String? serverId;
  final int minutes;
  final String tag;
  final String noise;
  final bool dualSync;
  final String phase;
  final DateTime endsAt;
  final int? sessionId;
  final bool legacy;

  // Local-only journal owner, deliberately independent of the connection
  // epoch or token. Demo records are never reused as online user records.
  static String ownerKeyFor({
    required bool online,
    required int userId,
    required String serverUrl,
    String? serverId,
  }) => online
      ? base64Url.encode(utf8.encode(jsonEncode([userId, serverUrl, serverId])))
      : 'demo';

  String get ownerKey => ownerKeyFor(
    online: online,
    userId: userId,
    serverUrl: serverUrl,
    serverId: serverId,
  );

  static String newKey() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  FocusRun copyWith({
    String? phase,
    DateTime? endsAt,
    int? sessionId,
    bool? legacy,
  }) => FocusRun(
    key: key,
    online: online,
    userId: userId,
    serverUrl: serverUrl,
    serverId: serverId,
    minutes: minutes,
    tag: tag,
    noise: noise,
    dualSync: dualSync,
    phase: phase ?? this.phase,
    endsAt: endsAt ?? this.endsAt,
    sessionId: sessionId ?? this.sessionId,
    legacy: legacy ?? this.legacy,
  );

  int remaining(DateTime now) => (endsAt.difference(now).inMilliseconds / 1000)
      .ceil()
      .clamp(0, minutes * 60);

  String encode() => jsonEncode({
    'key': key,
    'online': online,
    'user_id': userId,
    'server_url': serverUrl,
    'server_id': serverId,
    'minutes': minutes,
    'tag': tag,
    'noise': noise,
    'dual_sync': dualSync,
    'phase': phase,
    'ends_at': endsAt.toUtc().toIso8601String(),
    'session_id': sessionId,
    'legacy': legacy,
  });

  factory FocusRun.decode(String raw) {
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid focus run');
    }
    final key = data['key'],
        online = data['online'],
        userId = data['user_id'],
        url = data['server_url'],
        instance = data['server_id'],
        minutes = data['minutes'],
        tag = data['tag'],
        noise = data['noise'],
        dual = data['dual_sync'],
        phase = data['phase'],
        end = data['ends_at'],
        sid = data['session_id'],
        legacy = data['legacy'];
    if (key is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(key) ||
        online is! bool ||
        userId is! int ||
        userId <= 0 ||
        url is! String ||
        (instance != null &&
            (instance is! String ||
                !RegExp(r'^[a-zA-Z0-9_-]{16,128}$').hasMatch(instance) ||
                !online)) ||
        minutes is! int ||
        minutes < 10 ||
        minutes > 120 ||
        tag is! String ||
        noise is! String ||
        dual is! bool ||
        phase is! String ||
        !['starting', 'running', 'finish', 'abort'].contains(phase) ||
        end is! String ||
        legacy is! bool ||
        (sid != null && (sid is! int || sid <= 0)) ||
        (online && phase != 'starting' && sid == null) ||
        (!online && (sid != null || phase == 'starting' || legacy))) {
      throw const FormatException('Invalid focus run fields');
    }
    final time = DateTime.tryParse(end);
    if (time == null || !time.isUtc) {
      throw const FormatException('Invalid focus deadline');
    }
    return FocusRun(
      key: key,
      online: online,
      userId: userId,
      serverUrl: url,
      serverId: instance as String?,
      minutes: minutes,
      tag: tag,
      noise: noise,
      dualSync: dual,
      phase: phase,
      endsAt: time,
      sessionId: sid as int?,
      legacy: legacy,
    );
  }
}
