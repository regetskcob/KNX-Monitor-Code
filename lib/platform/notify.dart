import 'notify_io.dart' if (dart.library.js_interop) 'notify_web.dart' as impl;

/// What a notification is about; Android sorts it into its own channel.
enum NotificationKind {
  /// Alarm or finding on the bus: high importance, lock screen says "alarm triggered".
  alert,

  /// Quiet note (e.g. something new to read): default importance, neutral lock screen text.
  notice,
}

/// Show a notification: locally on iOS, in the Home Assistant add-on as an HA notification (and
/// optionally push via the add-on server). [silent]: without system sound – the app plays its own
/// (watcher).
Future<void> sendNotification({
  required String id,
  required String title,
  required String body,
  bool silent = false,
  NotificationKind kind = NotificationKind.alert,
}) => impl.sendNotification(id: id, title: title, body: body, silent: silent, kind: kind);

/// Ask for permission once (iOS only).
Future<void> requestNotificationPermission() => impl.requestNotificationPermission();
