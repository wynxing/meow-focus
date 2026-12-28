import '../providers/app_providers.dart';
import 'widget_snapshot.dart';

/// Production adapter: the app's verified current household and acknowledged
/// durable timer are the only inputs. Calling this does not start, resume,
/// settle, poll or otherwise modify a focus session.
WidgetSnapshot? projectCurrentWidget(
  AppController app,
  FocusTimerNotifier timer, {
  required DateTime now,
}) => WidgetSnapshot.project(
  currentSecureHousehold: app.currentGoalScope != null,
  cat: app.currentWidgetCatEvidence,
  focus: timer.currentWidgetFocusEvidence,
  now: now,
);
