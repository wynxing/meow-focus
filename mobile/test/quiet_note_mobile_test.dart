import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/account/secure_account_api.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/models/shared_goal.dart';
import 'package:meow_focus/core/models/quiet_note.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/providers/quiet_note_controller.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/core/widgets/paper_ui.dart';
import 'package:meow_focus/features/couple/presentation/quiet_note_sheet.dart';

import 'support/ui_test_harness.dart';

const _base = 'https://notes.example.invalid/api/v1';
SecureAccountSession _session(int uid, String server) => SecureAccountSession(
  baseUrl: _base,
  serverId: server,
  userId: uid,
  login: 'fixture',
  sessionId: List.filled(64, 'a').join(),
  accessToken: List.filled(43, 'A').join(),
  refreshToken: List.filled(43, 'B').join(),
  accessExpiresAt: DateTime.now().toUtc().add(const Duration(minutes: 15)),
  absoluteExpiresAt: DateTime.utc(2099),
);

Map<String, dynamic> _board(
  int cp, {
  int rev = 0,
  bool own = false,
  bool other = false,
  String? self,
  String? partner,
}) => {
  'couple_id': cp,
  'revision': rev,
  'self_enabled': own,
  'partner_enabled': other,
  if (self != null)
    'self': {'body': self, 'written_at': '2026-12-28T05:00:00Z'},
  if (partner != null)
    'partner': {'body': partner, 'written_at': '2026-12-28T05:00:00Z'},
};

class _NoteClient extends ApiClient {
  _NoteClient({
    this.uid = 1,
    this.cp = 9,
    this.cat = 11,
    this.partner = 2,
    this.server = 'fixture-instance-one',
  }) {
    view = _board(cp);
  }
  final int uid, cp, cat, partner;
  final String server;
  late Map<String, dynamic> view;
  bool oldBackend = false,
      failRead = false,
      loseBefore = false,
      loseAfter = false,
      oldReceipt = false,
      malformed = false;
  int reads = 0, lookups = 0;
  final writes = <QuietNoteIntent>[];
  final bodies = <String?>[];
  final receipts = <String, Map<String, dynamic>>{};
  Completer<Map<String, dynamic>>? delayedRead;
  DioException _error([int? status, Object? body]) {
    final opts = RequestOptions();
    return DioException(
      requestOptions: opts,
      type: status == null
          ? DioExceptionType.connectionError
          : DioExceptionType.badResponse,
      response: status == null
          ? null
          : Response(requestOptions: opts, statusCode: status, data: body),
    );
  }

  @override
  Future<Map<String, dynamic>> fetchDashboard() async => {
    'couple': {
      'id': cp,
      'status': 'active',
      'user_a_id': uid,
      'user_b_id': partner,
    },
    'cat': {'id': cat, 'couple_id': cp, 'name': '奶糖', 'level': 1, 'stage': 1},
    'self': {'user_id': uid, 'nickname': '我'},
    'partner': {'user_id': partner, 'nickname': '搭档'},
  };
  @override
  Future<Map<String, dynamic>> fetchShop() async => {};
  @override
  Future<Map<String, dynamic>> fetchQuietNotes() async {
    reads++;
    if (oldBackend) throw _error(404, '404 page not found');
    if (failRead) throw _error();
    return delayedRead == null ? Map.of(view) : await delayedRead!.future;
  }

  @override
  Future<Map<String, dynamic>> applyQuietNote(
    QuietNoteIntent intent,
    String? body,
  ) async {
    writes.add(intent);
    bodies.add(body);
    if (loseBefore) throw _error();
    final receipt = receipts.putIfAbsent(intent.requestId, () {
      if (intent.expectedRevision != view['revision']) {
        return {
          'request_id': intent.requestId,
          'outcome': 'conflict',
          'revision': view['revision'],
        };
      }
      final rev = intent.expectedRevision + 1;
      switch (intent.action) {
        case QuietNoteAction.enable:
          view = {...view, 'revision': rev, 'self_enabled': true};
        case QuietNoteAction.disable:
          view = _board(cp, rev: rev);
        case QuietNoteAction.write:
          view = {
            ...view,
            'revision': rev,
            'self': {'body': body, 'written_at': '2026-12-28T05:00:00Z'},
          };
        case QuietNoteAction.retract:
          view = {...view, 'revision': rev}..remove('self');
      }
      return {
        'request_id': intent.requestId,
        'outcome': 'applied',
        'revision': rev,
      };
    });
    if (loseAfter) throw _error();
    if (malformed) return {...receipt, 'request_id': 'incorrect'};
    return receipt;
  }

  @override
  Future<Map<String, dynamic>> fetchQuietNoteReceipt(
    QuietNoteIntent intent,
  ) async {
    lookups++;
    if (oldReceipt) throw _error(404, '404 page not found');
    return receipts[intent.requestId] ??
        (throw _error(404, {'error': 'receipt_not_found'}));
  }
}

class _NoteApp extends AppController {
  _NoteApp(_NoteClient client, SessionStorage storage, {bool secure = true})
    : super(apiClient: client, storage: storage) {
    if (secure) {
      client.bindAccount(
        _session(client.uid, client.server),
        refresh: (s) async => s,
        onInvalid: () => offline(),
      );
    } else {
      client.currentUserId = client.uid;
      client.authToken = 'legacy-token';
      client.updateBaseUrl(_base);
    }
    state = state.copyWith(
      isOnline: true,
      secureAccount: secure,
      serverUrl: client.baseUrl,
      self: PartnerSummary(
        userId: client.uid,
        nickname: '我',
        coins: 0,
        todayFocusMinutes: 0,
        todayFeedCount: 0,
        isFocusingNow: false,
      ),
    );
  }
  void cooling() => state = state.copyWith(unbindCooling: true);
  void offline() => state = state.copyWith(isOnline: false);
}

Future<_NoteApp> _online(
  _NoteClient client,
  SessionStorage storage, {
  bool secure = true,
}) async {
  final app = _NoteApp(client, storage, secure: secure);
  expect(await app.syncFromServer(), isTrue);
  return app;
}

class _FailJournal extends InMemorySessionStorage {
  @override
  Future<void> saveAction(String scope, String? json) async =>
      throw StateError('fixture storage failure');
}

class _CaptureAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final result = options.method == 'GET'
        ? _board(9)
        : {
            'request_id': (options.data as Map)['request_id'],
            'outcome': 'applied',
            'revision': 1,
          };
    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _frame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

class _RecordingStorage extends InMemorySessionStorage {
  final saved = <String>[];
  @override
  Future<void> saveAction(String scope, String? json) async {
    if (json != null) saved.add(json);
    return super.saveAction(scope, json);
  }
}

void main() {
  setUpAll(loadMeowFonts);

  test(
    'strict scalar validation and metadata never includes authored text',
    () {
      final active = QuietNoteView.fromJson(
        _board(9, rev: 2, own: true, other: true, partner: '早安🐱'),
      );
      expect(active.partner!.body, '早安🐱');
      expect(validQuietNoteText(List.filled(60, '🐱').join()), isTrue);
      expect(validQuietNoteText(List.filled(61, '猫').join()), isFalse);
      expect(validQuietNoteText(String.fromCharCode(0xD800)), isFalse);
      expect(validQuietNoteText('猫\u202e'), isFalse);
      expect(validQuietNoteText('猫\n好'), isFalse);
      expect(validQuietNoteText(' 猫'), isFalse);
      expect(
        () => QuietNoteView.fromJson(
          _board(9, rev: 1, own: true, partner: 'private'),
        ),
        throwsFormatException,
      );
      expect(
        () => QuietNoteView.fromJson({..._board(9), 'partner_id': 2}),
        throwsFormatException,
      );
      final intent = QuietNoteIntent.create(
        List.filled(32, 'a').join(),
        active,
        QuietNoteAction.write,
      );
      expect(intent.command('我的话')['body'], '我的话');
      expect(intent.encode(), isNot(contains('body')));
      expect(
        QuietNoteIntent.decode(intent.encode()).metadata(),
        intent.metadata(),
      );
      expect(
        () =>
            QuietNoteIntent.fromJson({...intent.metadata(), 'body': 'secret'}),
        throwsFormatException,
      );
      expect(
        () => QuietNoteReceipt.fromJson({
          'request_id': intent.requestId,
          'outcome': 'applied',
          'revision': 7,
        }, intent),
        throwsFormatException,
      );
    },
  );

  test(
    'real client only HTTPS secure routes and exact command bodies',
    () async {
      final api = ApiClient();
      final adapter = _CaptureAdapter();
      api.dio.httpClientAdapter = adapter;
      api.authToken = 'legacy-token';
      final intent = QuietNoteIntent.create(
        List.filled(32, 'a').join(),
        QuietNoteView.fromJson(_board(9, rev: 2, own: true, other: true)),
        QuietNoteAction.write,
      );
      await expectLater(api.fetchQuietNotes(), throwsA(isA<AccountFailure>()));
      await expectLater(
        api.applyQuietNote(intent, '猫'),
        throwsA(isA<AccountFailure>()),
      );
      expect(adapter.requests, isEmpty);
      final session = _session(1, 'fixture-instance-one');
      api.bindAccount(session, refresh: (s) async => s, onInvalid: () {});
      await api.fetchQuietNotes();
      await api.applyQuietNote(intent, '猫');
      await api.fetchQuietNoteReceipt(intent);
      expect(adapter.requests.map((r) => r.uri.path), [
        '/api/v1/couples/quiet-notes',
        '/api/v1/couples/quiet-notes/command',
        '/api/v1/couples/quiet-notes/receipts/9/${intent.requestId}',
      ]);
      expect(
        adapter.requests.every(
          (r) =>
              r.uri.scheme == 'https' &&
              !r.followRedirects &&
              r.headers['Authorization'] == 'Bearer ${session.accessToken}',
        ),
        isTrue,
      );
      expect(adapter.requests[1].data, intent.command('猫'));
    },
  );

  test('lost write after commit persists only metadata, restart receipt confirms without replay', () async {
    final storage = _RecordingStorage();
    final client = _NoteClient()
      ..view = _board(9, rev: 2, own: true, other: true)
      ..loseAfter = true;
    var app = await _online(client, storage);
    var controller = QuietNoteController(app);
    const body = '仅内存的一句私密便签';
    expect(
      await controller.submit(
        await controller.fetch(),
        QuietNoteAction.write,
        body: body,
      ),
      contains('暂未确认'),
    );
    final intent = client.writes.single;
    final metadata = jsonDecode(storage.saved.single);
    expect(metadata, intent.metadata());
    expect(storage.saved.single, isNot(contains(body)));
    expect(controller.hasPending, isTrue);
    controller.dispose();
    app.dispose();
    client.loseAfter = false;
    app = await _online(client, storage);
    controller = QuietNoteController(app);
    final reads = client.reads;
    expect(
      (await controller.fetch()).availability,
      SharedGoalAvailability.pending,
    );
    expect(client.reads, reads);
    expect(client.lookups, 0);
    expect(await controller.reconcile(), contains('上一笔已确认'));
    expect(client.writes, hasLength(1));
    expect(client.lookups, 1);
    expect(controller.hasPending, isFalse);
    expect((await controller.fetch()).view!.self!.body, body);
    controller.dispose();
    app.dispose();
  });

  test(
    'absent or old receipt never automatically replays even before commit',
    () async {
      final storage = _RecordingStorage();
      final client = _NoteClient()
        ..view = _board(9, rev: 2, own: true, other: true)
        ..loseBefore = true;
      final app = await _online(client, storage);
      final controller = QuietNoteController(app);
      await controller.submit(
        await controller.fetch(),
        QuietNoteAction.write,
        body: '第一次',
      );
      expect(controller.hasPending, isTrue);
      client.oldReceipt = true;
      expect(await controller.reconcile(), contains('未重新提交'));
      expect(controller.hasPending, isTrue);
      client.oldReceipt = false;
      client.loseBefore = false;
      expect(await controller.reconcile(), contains('重新输入'));
      expect(controller.hasPending, isFalse);
      expect(client.writes, hasLength(1));
      final oldId = client.writes.single.requestId;
      await controller.submit(
        await controller.fetch(),
        QuietNoteAction.write,
        body: '新决定',
      );
      expect(client.writes, hasLength(2));
      expect(client.writes.last.requestId, isNot(oldId));
      expect(client.bodies.last, '新决定');
      expect(
        storage.saved.every((s) => !s.contains('第一次') && !s.contains('新决定')),
        isTrue,
      );
      app.dispose();
    },
  );

  test('journal failure and lost visibility prevent network write; pending scope does not transfer', () async {
    final client = _NoteClient();
    final bad = await _online(client, _FailJournal());
    final broken = QuietNoteController(bad);
    expect(
      await broken.submit(await broken.fetch(), QuietNoteAction.enable),
      contains('未能安全保存'),
    );
    expect(client.writes, isEmpty);
    bad.dispose();
    final storage = _RecordingStorage();
    final app = await _online(client, storage);
    final controller = QuietNoteController(app);
    await controller.submit(
      await controller.fetch(),
      QuietNoteAction.enable,
      stillVisible: () => false,
    );
    expect(controller.hasPending, isTrue);
    expect(client.writes, isEmpty);
    controller.dispose();
    app.dispose();
    for (final changed in [
      _NoteClient(uid: 3),
      _NoteClient(server: 'other-instance'),
      _NoteClient(cp: 10, cat: 12),
      _NoteClient(partner: 3),
    ]) {
      final next = await _online(changed, storage);
      final c = QuietNoteController(next);
      expect(c.hasPending, isFalse);
      expect(await c.reconcile(), contains('没有待确认'));
      expect(changed.lookups, 0);
      expect(changed.writes, isEmpty);
      next.dispose();
    }
  });

  test('offline/cooling epochs discard in-flight old text and legacy or unsupported never writes', () async {
    final client = _NoteClient();
    final app = await _online(client, InMemorySessionStorage());
    final c = QuietNoteController(app);
    final first = await c.fetch();
    client.delayedRead = Completer();
    final read = c.fetch();
    app.cooling();
    expect(await app.syncFromServer(), isTrue);
    client.delayedRead!.complete(
      _board(9, rev: 3, own: true, other: true, partner: 'old content'),
    );
    expect((await read).availability, SharedGoalAvailability.changed);
    expect(c.isCurrent(first), isFalse);
    await c.submit(first, QuietNoteAction.enable);
    expect(client.writes, isEmpty);
    app.dispose();
    final old = _NoteClient();
    final legacyApp = await _online(
      old,
      InMemorySessionStorage(),
      secure: false,
    );
    final legacy = QuietNoteController(legacyApp);
    final unavailable = await legacy.fetch();
    expect(unavailable.availability, SharedGoalAvailability.secureRequired);
    await legacy.submit(unavailable, QuietNoteAction.enable);
    expect(old.reads, 0);
    expect(old.writes, isEmpty);
    legacyApp.dispose();
    final oldServer = _NoteClient()..oldBackend = true;
    final oldApp = await _online(oldServer, InMemorySessionStorage());
    final oldController = QuietNoteController(oldApp);
    expect(
      (await oldController.fetch()).availability,
      SharedGoalAvailability.unsupported,
    );
    expect(oldServer.writes, isEmpty);
    oldApp.dispose();
  });

  testWidgets(
    'demo entry opens without fictional notes and Back returns to We',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpMeowRoute(
        tester,
        seeded: roomPairedDay(),
        path: '/couple',
        size: tinyPhone,
        textScale: 1.3,
      );
      final entry = find.text('小屋便签');
      await tester.scrollUntilVisible(
        entry,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(entry);
      await _frame(tester);
      final sheet = find.byType(QuietNoteSheet);
      expect(sheet, findsOneWidget);
      expect(find.textContaining('本地演示没有真实小屋便签'), findsOneWidget);
      expect(find.text('开启便签'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(await tester.binding.handlePopRoute(), true);
      await _frame(tester);
      expect(sheet, findsNothing);
    },
  );

  testWidgets(
    'small large-text consent and send, lost close response masks content and confirms receipt',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = tinyPhone;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final client = _NoteClient()..view = _board(9, rev: 1, other: true);
      final storage = _RecordingStorage();
      final app = await _online(client, storage);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith((ref) => app)],
          child: const MaterialApp(home: Scaffold(body: QuietNoteSheet())),
        ),
      );
      await _frame(tester);
      expect(find.text('搭档已开启便签'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('开启便签'));
      await _frame(tester);
      expect(find.text('开启小屋便签？'), findsOneWidget);
      expect(client.writes, isEmpty);
      await tester.tap(find.text('确认'));
      await _frame(tester);
      expect(client.writes.single.action, QuietNoteAction.enable);
      final field = find.byType(TextField);
      await tester.scrollUntilVisible(
        field,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, '给你留个好心情🐱');
      // Let onChanged rebuild the previously disabled send button before
      // testing the actual gesture; scrollUntilVisible can return immediately
      // when the already-laid-out target happens to be inside the viewport.
      await _frame(tester);
      final submit = find.text('留下便签');
      expect(tester.widget<TextField>(field).controller!.text, '给你留个好心情🐱');
      final submitButton = find.ancestor(
        of: submit,
        matching: find.byType(PaperButton),
      );
      expect(tester.widget<PaperButton>(submitButton).onPressed, isNotNull);
      await tester.scrollUntilVisible(
        submit,
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(submit);
      await _frame(tester);
      expect(submit.hitTestable(), findsOneWidget);
      await tester.tap(submit);
      await _frame(tester);
      expect(client.writes.last.action, QuietNoteAction.write);
      expect(storage.saved.every((s) => !s.contains('给你留个好心情')), isTrue);
      expect(find.text('给你留个好心情🐱'), findsOneWidget);
      final close = find.text('关闭便签');
      await tester.scrollUntilVisible(
        close,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(close);
      await _frame(tester);
      expect(find.text('关闭小屋便签？'), findsOneWidget);
      client.loseAfter = true;
      await tester.tap(find.text('确认'));
      await _frame(tester);
      expect(client.writes.last.action, QuietNoteAction.disable);
      expect(find.text('给你留个好心情🐱'), findsNothing);
      expect(find.text('确认上一笔'), findsOneWidget);
      client.loseAfter = false;
      await tester.tap(find.text('确认上一笔'));
      await _frame(tester);
      expect(client.writes, hasLength(3));
      expect(client.lookups, 1);
      expect(find.text('小屋便签未开启'), findsOneWidget);
      expect(find.text('给你留个好心情🐱'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frame(tester);
    },
  );

  testWidgets(
    'privacy conflict and background mask stale text and drop unsaved draft',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final client = _NoteClient()
        ..view = _board(
          9,
          rev: 4,
          own: true,
          other: true,
          self: '我的旧便签',
          partner: '搭档旧便签',
        );
      final app = await _online(client, InMemorySessionStorage());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith((ref) => app)],
          child: const MaterialApp(home: Scaffold(body: QuietNoteSheet())),
        ),
      );
      await _frame(tester);
      expect(find.text('搭档旧便签'), findsOneWidget);
      final field = find.byType(TextField);
      await tester.scrollUntilVisible(
        field,
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, '未提交草稿');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await _frame(tester);
      expect(find.text('搭档旧便签'), findsNothing);
      expect(find.text('未提交草稿'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _frame(tester);
      expect(find.text('未提交草稿'), findsNothing);
      final close = find.text('关闭便签');
      await tester.scrollUntilVisible(
        close,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(close);
      await _frame(tester);
      client.view = _board(
        9,
        rev: 5,
        own: true,
        other: true,
        self: '我的旧便签',
        partner: '搭档新便签',
      );
      await tester.tap(find.text('确认'));
      await _frame(tester);
      expect(find.textContaining('本次操作未生效'), findsOneWidget);
      expect(find.text('搭档新便签'), findsNothing);
      expect(find.text('查看当前便签'), findsOneWidget);
      expect(find.text('关闭便签'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frame(tester);
    },
  );
}
