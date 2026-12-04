import '../knx/group_catalog.dart';
import '../knx/telegram.dart';
import 'cause_chain.dart';

/// A write to the address in question, with its recognized trigger.
class SwitchEvent {
  const SwitchEvent(this.telegram, this.cause);

  final Telegram telegram;

  /// What made the sender send (logic after presence, command before feedback);
  /// `null` when the sender acted on its own (push button, visualization).
  final ChainLink? cause;

  /// Key of the trigger group: sender plus the address it reacted to.
  (int, int?) get trigger => (telegram.source, cause?.telegram.destination);

  /// Raw value, to filter by value without decoding.
  String get valueKey => telegram.data.join(',');
}

/// All writes to an address from one trigger: the same device, after the same address.
class SwitchTrigger {
  SwitchTrigger._(this.device, this.causeAddress, this.events);

  /// The device that sent.
  final int device;

  /// The address the device reacted to, if recognized.
  final int? causeAddress;

  /// Newest first.
  final List<SwitchEvent> events;

  DateTime get last => events.first.telegram.time;
}

/// "Who switched?": every write to an address with its trigger, grouped by trigger.
///
/// As with the scene inspector in two steps, so the long-term history can be
/// read one day at a time: [events] per part, [group] over all of them.
abstract final class WhoSwitched {
  /// Night as people mean it when the light "comes on by itself": 22:00 to 6:00.
  static bool atNight(DateTime t) => t.hour >= 22 || t.hour < 6;

  /// Writes to [address] in [log] (sorted by time, oldest first).
  static List<SwitchEvent> events(int address, List<Telegram> log, GroupCatalog catalog) => [
    for (var i = 0; i < log.length; i++)
      if (log[i].destination == address && log[i].type == TelegramType.write)
        SwitchEvent(log[i], CauseChain.of(log[i], chainWindow(log, i), catalog).cause),
  ];

  /// Triggers with the most events first; equal ones by the latest event.
  ///
  /// A trigger seen only once is no pattern but most likely chance (a telegram the sender happened
  /// to hear just before): such an event goes to its sender without a trigger.
  static List<SwitchTrigger> group(Iterable<SwitchEvent> events) {
    final all = events.toList();
    final seen = <(int, int?), int>{};
    for (final e in all) {
      seen[e.trigger] = (seen[e.trigger] ?? 0) + 1;
    }
    final byTrigger = <(int, int?), List<SwitchEvent>>{};
    for (final e in all) {
      final single = e.cause != null && seen[e.trigger] == 1;
      final event = single ? SwitchEvent(e.telegram, null) : e;
      (byTrigger[event.trigger] ??= []).add(event);
    }
    return [
      for (final MapEntry(key: (device, cause), value: list) in byTrigger.entries)
        SwitchTrigger._(device, cause, list..sort((a, b) => b.telegram.time.compareTo(a.telegram.time))),
    ]..sort((a, b) {
      final byCount = b.events.length.compareTo(a.events.length);
      return byCount != 0 ? byCount : b.last.compareTo(a.last);
    });
  }
}
