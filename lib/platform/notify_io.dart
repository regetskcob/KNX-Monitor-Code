import 'native_bridge.dart';
import 'notify.dart' show NotificationKind;

Future<void> sendNotification({
  required String id,
  required String title,
  required String body,
  bool silent = false,
  NotificationKind kind = NotificationKind.alert,
}) => NativeBridge.notify(id: id, title: title, body: body, silent: silent, kind: kind.name);

Future<void> requestNotificationPermission() => NativeBridge.notifyPermission();
