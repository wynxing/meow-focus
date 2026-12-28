import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/quiet_note.dart';
import '../../../core/models/shared_goal.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/providers/quiet_note_controller.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/paper_ui.dart';

final _noteProvider = FutureProvider.autoDispose<QuietNoteSnapshot>((ref) {
  final app = ref.watch(appControllerProvider.notifier);
  // Unrelated timer, mood and shop state changes must not destroy a draft.
  ref.watch(
    appControllerProvider.select(
      (_) => (app.currentGoalScope, app.goalAvailability),
    ),
  );
  final lifecycle = WidgetsBinding.instance.lifecycleState;
  if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
    return const QuietNoteSnapshot.unavailable(
      SharedGoalAvailability.disconnected,
    );
  }
  return ref.read(quietNoteControllerProvider).fetch();
});

Future<void> showQuietNoteSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const QuietNoteSheet(),
    );

class QuietNoteSheet extends ConsumerStatefulWidget {
  const QuietNoteSheet({super.key});
  @override
  ConsumerState<QuietNoteSheet> createState() => _QuietNoteSheetState();
}

class _QuietNoteSheetState extends ConsumerState<QuietNoteSheet>
    with WidgetsBindingObserver {
  Timer? _refresh;
  bool _foreground = true, _busy = false, _confirming = false;
  int _visibilityEpoch = 0;
  String? _notice;
  SharedGoalScope? _noticeScope, _maskedScope;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _startRefresh();
  }

  void _startRefresh() {
    _refresh?.cancel();
    if (!_foreground) return;
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _foreground && !_busy && !_confirming) {
        ref.invalidate(_noteProvider);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (!mounted || foreground == _foreground) return;
    setState(() {
      _foreground = foreground;
      _visibilityEpoch++;
      _notice = null;
      _noticeScope = null;
    });
    // The content widget (including its unsaved text field) is unmounted
    // while backgrounded. On resume the first frame is a fresh fetch.
    ref.invalidate(_noteProvider);
    _startRefresh();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _privacy(QuietNoteAction? action) =>
      action == QuietNoteAction.disable || action == QuietNoteAction.retract;

  Future<void> _run(
    Future<String> Function() action, {
    bool mask = false,
  }) async {
    if (_busy || !_foreground) return;
    final scope = ref.read(appControllerProvider.notifier).currentGoalScope;
    final epoch = _visibilityEpoch;
    setState(() {
      if (mask) _maskedScope = scope;
      _busy = true;
      _notice = null;
    });
    String result;
    try {
      result = await action();
    } catch (_) {
      result = '暂时无法确认操作，请检查连接。';
    }
    if (!mounted) return;
    ref.invalidate(_noteProvider);
    setState(() {
      _busy = false;
      final current = ref.read(appControllerProvider.notifier).currentGoalScope;
      _noticeScope = current;
      _notice = current == scope && _foreground && epoch == _visibilityEpoch
          ? result
          : null;
    });
  }

  Future<void> _choose(
    QuietNoteSnapshot snapshot,
    QuietNoteAction action,
  ) async {
    if (_busy || _confirming || !_foreground) return;
    final controller = ref.read(quietNoteControllerProvider);
    final epoch = _visibilityEpoch;
    final title = switch (action) {
      QuietNoteAction.enable => '开启小屋便签？',
      QuietNoteAction.disable => '关闭小屋便签？',
      QuietNoteAction.retract => '撤回我的便签？',
      QuietNoteAction.write => '',
    };
    final detail = switch (action) {
      QuietNoteAction.enable => '双方都开启才会共享最新的一条便签。不推送、不显示已读，不增加金币。你随时可以关闭。',
      QuietNoteAction.disable =>
        '关闭会撤回双方同意，隐藏全部便签。重新开启须双方再次同意，旧便签不会恢复。关闭并不等于删除数据库中的旧文本。',
      QuietNoteAction.retract => '只撤回你自己留下的最近一条便签，包括当前小屋关闭时仍留存的内容，不会删除搭档的便签。',
      QuietNoteAction.write => '',
    };
    if (action == QuietNoteAction.write) return;
    _confirming = true;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(detail)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    _confirming = false;
    if (yes != true ||
        !mounted ||
        !_foreground ||
        epoch != _visibilityEpoch ||
        !controller.isCurrent(snapshot)) {
      return;
    }
    await _run(
      () => controller.submit(
        snapshot,
        action,
        stillVisible: () => mounted && _foreground && epoch == _visibilityEpoch,
      ),
      mask: _privacy(action),
    );
  }

  void _write(QuietNoteSnapshot snapshot, String body) {
    final controller = ref.read(quietNoteControllerProvider);
    final epoch = _visibilityEpoch;
    if (!validQuietNoteText(body) || !controller.isCurrent(snapshot)) return;
    _run(
      () => controller.submit(
        snapshot,
        QuietNoteAction.write,
        body: body,
        stillVisible: () => mounted && _foreground && epoch == _visibilityEpoch,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appControllerProvider);
    final controller = ref.watch(quietNoteControllerProvider);
    final current = ref.read(appControllerProvider.notifier).currentGoalScope;
    final report = _foreground ? ref.watch(_noteProvider) : null;
    final pending = controller.hasPending;
    final isMasked = _maskedScope != null && _maskedScope == current;
    final notice = _noticeScope == current && _foreground && !_busy
        ? _notice
        : null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .92,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: InkPanel(
              radius: 24,
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      PaperIconButton(
                        tooltip: '返回我们',
                        size: 34,
                        onPressed: () => Navigator.of(context).pop(),
                        child: const RisoGlyph(RisoGlyphKind.back, size: 17),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          '小屋便签',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.risoInk,
                          ),
                        ),
                      ),
                      PaperIconButton(
                        tooltip: '刷新小屋便签',
                        size: 34,
                        onPressed: report == null || report.isLoading || _busy
                            ? null
                            : () => ref.invalidate(_noteProvider),
                        child: const RisoGlyph(RisoGlyphKind.refresh, size: 17),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (notice != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(notice, textAlign: TextAlign.center),
                            ),
                          if (!_foreground)
                            const Text(
                              '回到应用后重新读取便签。',
                              textAlign: TextAlign.center,
                            )
                          else if (_busy)
                            const Column(
                              children: [
                                CircularProgressIndicator(),
                                SizedBox(height: 12),
                                Text('正在确认便签操作…'),
                              ],
                            )
                          else if (pending)
                            _message(
                              '有一笔待确认的便签操作，暂不显示内容。断网时不能确认服务器已关闭或撤回。',
                              action: '确认上一笔',
                              onPressed: () => _run(
                                controller.reconcile,
                                mask: _privacy(controller.pendingAction),
                              ),
                            )
                          else
                            report!.when(
                              skipLoadingOnRefresh: false,
                              skipLoadingOnReload: false,
                              skipError: false,
                              loading: () => const Center(
                                child: CircularProgressIndicator(),
                              ),
                              error: (_, __) => _message(
                                '暂时无法读取便签，请检查网络。',
                                action: '重新读取',
                                onPressed: () => ref.invalidate(_noteProvider),
                              ),
                              data: (snapshot) {
                                if (!controller.isCurrent(snapshot)) {
                                  return _message(
                                    switch (snapshot.availability) {
                                      SharedGoalAvailability.demo =>
                                        '本地演示没有真实小屋便签。安全账号配对后可以开启。',
                                      SharedGoalAvailability.disconnected =>
                                        '线上连接未恢复，便签暂不展示。',
                                      SharedGoalAvailability.secureRequired =>
                                        '便签需要安全账号 HTTPS 登录，不支持旧昵称连接。',
                                      SharedGoalAvailability.unpaired =>
                                        '等待搭档加入当前小屋后再开启便签。',
                                      SharedGoalAvailability.cooling =>
                                        '解绑冷静期内不共享便签。',
                                      SharedGoalAvailability.unsupported =>
                                        '当前服务端尚未支持小屋便签，不会提交旧接口。',
                                      SharedGoalAvailability.pending =>
                                        '上一笔便签未确认，请重新读取。',
                                      SharedGoalAvailability.changed =>
                                        '账号、小屋或便签版本已变化，请重新读取。',
                                      SharedGoalAvailability.ready =>
                                        '小屋连接正在变化，请重新读取。',
                                    },
                                    action: '重新读取',
                                    onPressed: () =>
                                        ref.invalidate(_noteProvider),
                                  );
                                }
                                return _NoteContent(
                                  key: ValueKey((
                                    current,
                                    snapshot.view!.revision,
                                  )),
                                  view: snapshot.view!,
                                  masked: isMasked,
                                  choose: (action) => _choose(snapshot, action),
                                  reveal: () =>
                                      setState(() => _maskedScope = null),
                                  write: (body) => _write(snapshot, body),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _message(
    String message, {
    required String action,
    required VoidCallback onPressed,
  }) => Column(
    children: [
      const RisoGlyph(RisoGlyphKind.heart, size: 32),
      const SizedBox(height: 12),
      Text(message, textAlign: TextAlign.center),
      const SizedBox(height: 14),
      PaperButton(label: action, expand: true, onPressed: onPressed),
    ],
  );
}

class _NoteContent extends StatefulWidget {
  const _NoteContent({
    super.key,
    required this.view,
    required this.masked,
    required this.choose,
    required this.reveal,
    required this.write,
  });
  final QuietNoteView view;
  final bool masked;
  final ValueChanged<QuietNoteAction> choose;
  final VoidCallback reveal;
  final ValueChanged<String> write;
  @override
  State<_NoteContent> createState() => _NoteContentState();
}

class _NoteContentState extends State<_NoteContent> {
  final _draft = TextEditingController();
  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final draft = _draft.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkPanel(
          radius: 16,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                view.active
                    ? '给彼此留一句话'
                    : view.selfEnabled
                    ? '等待搭档开启'
                    : view.partnerEnabled
                    ? '搭档已开启便签'
                    : '小屋便签未开启',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: AppTheme.risoInk,
                ),
              ),
              const SizedBox(height: 6),
              const Text('每人仅一条最新便签，无提醒、无已读。双方自愿开启，不需要同时在线。'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (!view.selfEnabled)
          PaperButton(
            label: '开启便签',
            expand: true,
            onPressed: () => widget.choose(QuietNoteAction.enable),
          ),
        if (view.active && widget.masked) ...[
          const Text('隐私操作后，本机暂时隐藏正文。请核实上方回执及当前状态，仍可关闭或撤回。'),
          const SizedBox(height: 8),
          PaperButton(
            label: '查看当前便签',
            primary: false,
            expand: true,
            onPressed: widget.reveal,
          ),
        ],
        if (view.active && !widget.masked) ...[
          _card('搭档的便签', view.partner, AppTheme.risoTerracotta),
          const SizedBox(height: 10),
          _card('我的便签', view.self, AppTheme.risoPowderBlue),
          const SizedBox(height: 12),
          const Text('写一句新的话（替换自己以前留下的便签）'),
          const SizedBox(height: 6),
          TextField(
            controller: _draft,
            maxLines: 1,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: '例如：今天也辛苦啦'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 4),
          Text(
            '${draft.runes.length}/60 个 Unicode 字符',
            textAlign: TextAlign.end,
          ),
          if (draft.isNotEmpty && !validQuietNoteText(draft))
            const Text('请使用 1–60 个有效单行字符，不要前后留空。'),
          const SizedBox(height: 8),
          PaperButton(
            label: view.self == null ? '留下便签' : '替换我的便签',
            expand: true,
            onPressed: !validQuietNoteText(draft)
                ? null
                : () {
                    final body = _draft.text;
                    _draft.clear();
                    FocusScope.of(context).unfocus();
                    widget.write(body);
                  },
          ),
          const SizedBox(height: 8),
          const Text(
            '草稿仅在此页临时保留，刷新、退出或连接变化后不会保存；发送后断网可确认原回执。',
            style: TextStyle(fontSize: 12),
          ),
        ],
        const SizedBox(height: 12),
        PaperButton(
          label: '撤回我的便签',
          primary: false,
          expand: true,
          onPressed: () => widget.choose(QuietNoteAction.retract),
        ),
        if (view.selfEnabled || view.partnerEnabled) ...[
          const SizedBox(height: 8),
          PaperButton(
            label: '关闭便签',
            primary: false,
            expand: true,
            onPressed: () => widget.choose(QuietNoteAction.disable),
          ),
        ],
      ],
    );
  }

  Widget _card(String title, QuietNote? note, Color color) => InkPanel(
    radius: 16,
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.circle, color: color, size: 12),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          note?.body ?? '还没有便签',
          style: const TextStyle(fontSize: 16, height: 1.35),
        ),
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(
            _localStamp(note.writtenAt),
            style: const TextStyle(fontSize: 11),
          ),
        ],
      ],
    ),
  );

  static String _localStamp(DateTime utc) {
    final t = utc.toLocal();
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${pad(t.month)}-${pad(t.day)} ${pad(t.hour)}:${pad(t.minute)} · 本地时间';
  }
}
