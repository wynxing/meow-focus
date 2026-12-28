import 'dart:convert';

enum QuietNoteAction { enable, disable, write, retract }

enum QuietNoteOutcome { applied, conflict, notAllowed }

bool _keys(Map<String, dynamic> json, Set<String> keys) =>
    json.length == keys.length && json.keys.every(keys.contains);

/// Validate the transport boundary without truncating or transforming the
/// author's exact input. The server additionally checks Unicode categories.
bool validQuietNoteText(String text) {
  if (text.isEmpty || text.trim() != text) return false;
  final units = text.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (++i >= units.length || units[i] < 0xdc00 || units[i] > 0xdfff) {
        return false;
      }
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      return false;
    }
  }
  if (text.runes.length > 60 || utf8.encode(text).length > 240) return false;
  for (final c in text.runes) {
    if (c <= 0x1f ||
        (c >= 0x7f && c <= 0x9f) ||
        c == 0x061c ||
        c == 0x200e ||
        c == 0x200f ||
        (c >= 0x2028 && c <= 0x202e) ||
        (c >= 0x2060 && c <= 0x206f) ||
        c == 0xfeff) {
      return false;
    }
  }
  return true;
}

class QuietNote {
  const QuietNote._(this.body, this.writtenAt);
  final String body;
  final DateTime writtenAt;
  factory QuietNote.fromJson(Map<String, dynamic> json) {
    final body = json['body'], raw = json['written_at'];
    final date = raw is String ? DateTime.tryParse(raw) : null;
    if (!_keys(json, {'body', 'written_at'}) ||
        body is! String ||
        !validQuietNoteText(body) ||
        date == null ||
        !date.isUtc ||
        raw is! String ||
        !raw.endsWith('Z')) {
      throw const FormatException('Invalid quiet note');
    }
    return QuietNote._(body, date);
  }
}

class QuietNoteView {
  const QuietNoteView._(
    this.coupleId,
    this.revision,
    this.selfEnabled,
    this.partnerEnabled,
    this.self,
    this.partner,
  );
  final int coupleId, revision;
  final bool selfEnabled, partnerEnabled;
  final QuietNote? self, partner;
  bool get active => selfEnabled && partnerEnabled;
  factory QuietNoteView.fromJson(Map<String, dynamic> json) {
    final id = json['couple_id'], rev = json['revision'];
    final own = json['self_enabled'], other = json['partner_enabled'];
    if (id is! int ||
        id <= 0 ||
        rev is! int ||
        rev < 0 ||
        own is! bool ||
        other is! bool ||
        (rev == 0 && (own || other)) ||
        (rev < 2 && own && other)) {
      throw const FormatException('Invalid quiet note board');
    }
    final allowed = {
      'couple_id',
      'revision',
      'self_enabled',
      'partner_enabled',
    };
    QuietNote? parse(String key) {
      if (!json.containsKey(key)) return null;
      final raw = json[key];
      if (!own || !other || raw is! Map<String, dynamic>) {
        throw const FormatException('Unexpected quiet note content');
      }
      allowed.add(key);
      return QuietNote.fromJson(raw);
    }

    final self = parse('self'), partner = parse('partner');
    if (!_keys(json, allowed)) {
      throw const FormatException('Unexpected quiet note board fields');
    }
    return QuietNoteView._(id, rev, own, other, self, partner);
  }
}

/// Persist only this metadata, NEVER the note text or a hash of the text.
/// After a lost response, its receipt can be checked even across restart.
class QuietNoteIntent {
  const QuietNoteIntent._(
    this.requestId,
    this.coupleId,
    this.expectedRevision,
    this.action,
  );
  final String requestId;
  final int coupleId, expectedRevision;
  final QuietNoteAction action;

  factory QuietNoteIntent.create(
    String requestId,
    QuietNoteView view,
    QuietNoteAction action,
  ) => QuietNoteIntent.fromJson({
    'request_id': requestId,
    'couple_id': view.coupleId,
    'expected_revision': view.revision,
    'action': action.name,
  });

  factory QuietNoteIntent.fromJson(Map<String, dynamic> json) {
    final id = json['request_id'],
        cp = json['couple_id'],
        rev = json['expected_revision'];
    final action = QuietNoteAction.values
        .where((a) => a.name == json['action'])
        .firstOrNull;
    if (!_keys(json, {
          'request_id',
          'couple_id',
          'expected_revision',
          'action',
        }) ||
        id is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
        cp is! int ||
        cp <= 0 ||
        rev is! int ||
        rev < 0 ||
        action == null) {
      throw const FormatException('Invalid quiet note intent');
    }
    return QuietNoteIntent._(id, cp, rev, action);
  }

  Map<String, dynamic> metadata() => {
    'request_id': requestId,
    'couple_id': coupleId,
    'expected_revision': expectedRevision,
    'action': action.name,
  };

  Map<String, dynamic> command(String? body) {
    if (action == QuietNoteAction.write
        ? body == null || !validQuietNoteText(body)
        : body != null) {
      throw const FormatException('Invalid quiet note command');
    }
    return {...metadata(), if (action == QuietNoteAction.write) 'body': body};
  }

  String encode() => jsonEncode(metadata());
  factory QuietNoteIntent.decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid stored quiet note intent');
    }
    return QuietNoteIntent.fromJson(decoded);
  }
}

class QuietNoteReceipt {
  const QuietNoteReceipt._(this.outcome, this.revision);
  final QuietNoteOutcome outcome;
  final int revision;
  factory QuietNoteReceipt.fromJson(
    Map<String, dynamic> json,
    QuietNoteIntent intent,
  ) {
    final rev = json['revision'];
    final outcome = switch (json['outcome']) {
      'applied' => QuietNoteOutcome.applied,
      'conflict' => QuietNoteOutcome.conflict,
      'not_allowed' => QuietNoteOutcome.notAllowed,
      _ => null,
    };
    if (!_keys(json, {'request_id', 'outcome', 'revision'}) ||
        json['request_id'] != intent.requestId ||
        rev is! int ||
        rev < 0 ||
        outcome == null ||
        (outcome == QuietNoteOutcome.applied &&
            rev != intent.expectedRevision + 1) ||
        (outcome == QuietNoteOutcome.conflict &&
            rev == intent.expectedRevision) ||
        (outcome == QuietNoteOutcome.notAllowed &&
            rev != intent.expectedRevision)) {
      throw const FormatException('Invalid quiet note receipt');
    }
    return QuietNoteReceipt._(outcome, rev);
  }
}
