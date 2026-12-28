import 'dart:convert';

import 'package:flutter/services.dart';

import 'widget_snapshot.dart';

abstract interface class WidgetSnapshotSink {
  /// Replace the entire stored snapshot. null clears it. Native must reject
  /// unrecognized schema/fields and keep no backup of prior account states.
  Future<void> replace(Map<String, Object>? snapshot);
}

class AndroidWidgetSnapshotSink implements WidgetSnapshotSink {
  const AndroidWidgetSnapshotSink({
    MethodChannel channel = const MethodChannel('meow_focus/widget'),
  }) : _channel = channel;
  final MethodChannel _channel;

  @override
  Future<void> replace(Map<String, Object>? snapshot) async {
    await _channel.invokeMethod<void>('replaceSnapshot', snapshot);
  }
}

/// Serialize bridge writes, drop superseded queued DISPLAY snapshots but never
/// skip a privacy clear barrier. Never enqueue timer seconds: the wire data
/// contains immutable real observations and one deadline. Retry failed writes
/// on the next explicit update/resume; never log body/transport exceptions.
class WidgetSnapshotPublisher {
  WidgetSnapshotPublisher(this._sink);
  final WidgetSnapshotSink _sink;
  Future<void> _tail = Future<void>.value();
  String? _desired;
  bool _hasDesired = false;
  int _generation = 0;

  Future<bool> update(WidgetSnapshot? snapshot, {bool force = false}) {
    final wire = snapshot?.toWire();
    final fingerprint = jsonEncode(wire);
    if (!force && _hasDesired && _desired == fingerprint) {
      // A duplicate may still be in flight; wait for its outcome.
      return _tail.then((_) => _hasDesired && _desired == fingerprint);
    }
    _hasDesired = true;
    _desired = fingerprint;
    final generation = ++_generation;
    final work = _tail.then((_) async {
      if (wire != null && generation != _generation) return false;
      try {
        await _sink.replace(wire);
        return true;
      } catch (_) {
        if (generation == _generation) {
          _hasDesired = false;
          _desired = null;
        }
        return false;
      }
    });
    _tail = work.then<void>((_) {});
    return work;
  }
}

/// Only the two existing sibling app pages can be opened by a widget click.
/// A forged/malformed platform message cannot become an arbitrary route.
String? widgetDestination(Object? value) =>
    value is String && (value == '/room' || value == '/focus') ? value : null;

class AndroidWidgetRouteBridge {
  const AndroidWidgetRouteBridge({
    MethodChannel channel = const MethodChannel('meow_focus/widget'),
  }) : _channel = channel;
  final MethodChannel _channel;

  Future<String?> consumeLaunchRoute() async {
    try {
      return widgetDestination(
        await _channel.invokeMethod<Object?>('consumeLaunchRoute'),
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasWidgets() async {
    try {
      return await _channel.invokeMethod<bool>('hasWidgets') == true;
    } catch (_) {
      return false;
    }
  }

  void listen(Future<void> Function()? onAvailable) {
    _channel.setMethodCallHandler(
      onAvailable == null
          ? null
          : (call) async {
              if (call.method == 'routeAvailable') await onAvailable();
            },
    );
  }
}
