import '../knx/group_catalog.dart';
import '../knx/telegram.dart';
import 'cause_chain.dart';

/// One call of a scene address: a recall (the actuators reacted) or a teach-in
/// (DPT 18.001 with bit 7: the actuators store their current state, nothing switches).
class SceneCall {
  const SceneCall(
    this.telegram, {
    required this.scene,
    required this.learn,
    required this.reactions,
    this.byTime = false,
  });

  final Telegram telegram;

  /// Scene number 1–64 as in the ETS; `null` when the value is no scene number
  /// (e.g. a 1-bit trigger named "Szene").
  final int? scene;

  /// Teach-in instead of recall (DPT 18.001, bit 7).
  final bool learn;

  /// Telegrams that followed the call within [CauseChain.window]; empty for a teach-in.
  final List<ChainLink> reactions;

  /// Without a project nobody is known to listen to the address: [reactions]
  /// are all telegrams of other devices shortly after, not proven reactions.
  final bool byTime;

  /// What groups the calls into one [SceneProfile]: the scene number, otherwise the raw value.
  String get key => scene?.toString() ?? 'v${telegram.data.join(',')}';
}

/// How one address reacted to the calls of a scene.
class SceneReaction {
  SceneReaction(this.address, this.device);

  final int address;

  /// The sending device of the first reaction seen.
  final int device;

  /// One per call it reacted to: offset of its first telegram from the call.
  final offsets = <Duration>[];

  /// One per call it reacted to: the last telegram within [CauseChain.window],
  /// the state the scene ended in (a dimmer with a fade time reports 10 %,
  /// 40 %, 80 % on the way; 80 % is what counts).
  final telegrams = <Telegram>[];

  /// One per call it reacted to: when that call came.
  final callTimes = <DateTime>[];

  /// Number of calls it reacted to.
  int get count => offsets.length;

  /// Median offset from the call.
  Duration get median => ([...offsets]..sort())[(offsets.length - 1) ~/ 2];

  /// The end values, distinct and in order of appearance: more than one
  /// means the scene does not always end in the same state.
  List<Telegram> get values => valuesSince(null);

  /// Like [values], but only for calls after [since] (the latest teach-in).
  List<Telegram> valuesSince(DateTime? since) {
    final seen = <String>{};
    return [
      for (final (i, t) in telegrams.indexed)
        if ((since == null || callTimes[i].isAfter(since)) && seen.add(t.data.join(','))) t,
    ];
  }

  /// Number of calls after [since] it reacted to.
  int countSince(DateTime? since) => since == null ? count : callTimes.where((c) => c.isAfter(since)).length;
}

/// What a scene (one scene number of an address) did across all its calls.
class SceneProfile {
  SceneProfile._(this.scene, this.calls, this.learns, this.reactions);

  final int? scene;

  /// Recalls, oldest first.
  final List<SceneCall> calls;

  /// Teach-ins, oldest first.
  final List<SceneCall> learns;

  /// Addresses that reacted, the most regular first, then the fastest.
  final List<SceneReaction> reactions;

  /// The first call, recall or teach-in: label and value of the scene.
  SceneCall get sample => calls.firstOrNull ?? learns.first;

  /// Devices that called the scene, most frequent first.
  List<int> get callers {
    final count = <int, int>{};
    for (final c in [...calls, ...learns]) {
      count[c.telegram.source] = (count[c.telegram.source] ?? 0) + 1;
    }
    return count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!));
  }

  /// Latest call or teach-in.
  DateTime get last => [...calls, ...learns].map((c) => c.telegram.time).reduce((a, b) => a.isAfter(b) ? a : b);

  /// Reactions are only proximity in time (no project).
  bool get byTime => calls.any((c) => c.byTime);

  /// The latest teach-in when recalls followed it: a teach-in changes what the
  /// scene stores on purpose, so only the recalls since then are compared.
  DateTime? get learnedAt {
    final learned = learns.lastOrNull?.telegram.time;
    if (learned == null || !calls.any((c) => c.telegram.time.isAfter(learned))) return null;
    return learned;
  }

  /// Recalls the verdict is about: all, or those since [learnedAt].
  int get comparedCalls {
    final since = learnedAt;
    return since == null ? calls.length : calls.where((c) => c.telegram.time.isAfter(since)).length;
  }

  /// Every regular reaction came on every compared call and always ended in
  /// the same value. An address that answered fewer than half of the calls is
  /// no part of the scene (a motion detector switched another channel of the
  /// same actuator at the same time) and does not tip the verdict.
  bool get steady {
    final since = learnedAt;
    final compared = comparedCalls;
    return reactions.every((r) {
      final count = r.countSince(since);
      if (count * 2 < compared) return true;
      return count == compared && r.valuesSince(since).length == 1;
    });
  }

  /// End values of [r] before [learnedAt] that differ from those after: what
  /// the teach-in changed. Empty without a teach-in between the calls.
  List<Telegram> changedByLearn(SceneReaction r) {
    final since = learnedAt;
    if (since == null) return const [];
    final now = {for (final t in r.valuesSince(since)) t.data.join(',')};
    final seen = <String>{};
    return [
      for (final (i, t) in r.telegrams.indexed)
        if (!r.callTimes[i].isAfter(since) && !now.contains(t.data.join(',')) && seen.add(t.data.join(','))) t,
    ];
  }

  /// Slowest median reaction: how long the scene takes to settle.
  Duration? get settled => reactions.isEmpty ? null : reactions.map((r) => r.median).reduce((a, b) => a > b ? a : b);
}

/// Scene inspector: what does each scene of an address really trigger?
///
/// Works in two steps so the long-term history can be read day by day: [calls]
/// for every part, then [profiles] over all calls together.
abstract final class SceneInspector {
  /// Scene number and teach-in bit of [t] on an address with [dpt]. Without a
  /// DPT a one-byte value counts as a scene (the user picked the address as one).
  static ({int? scene, bool learn}) decode(Telegram t, Dpt? dpt) {
    final main = dpt?.main;
    final numbered = main == 17 || main == 18 || (main == null && !t.isSmall && t.data.length == 1);
    if (!numbered || t.data.isEmpty) return (scene: null, learn: false);
    final b = t.data[0];
    // 17.001 has no teach-in; its upper bits are reserved.
    return (scene: (b & 0x3F) + 1, learn: main != 17 && b & 0x80 != 0);
  }

  /// Calls of [address] in [log] (sorted by time, oldest first) with what followed each.
  static List<SceneCall> calls(int address, List<Telegram> log, GroupCatalog catalog) {
    final info = catalog[address];
    final listened = info?.links.any((l) => !l.sends || (l.flags?.write ?? false)) ?? false;
    final result = <SceneCall>[];
    for (var i = 0; i < log.length; i++) {
      final t = log[i];
      if (t.destination != address || t.type != TelegramType.write) continue;
      final (:scene, :learn) = decode(t, info?.dpt);
      if (learn) {
        result.add(SceneCall(t, scene: scene, learn: true, reactions: const []));
        continue;
      }
      // The window of a call ends at the next call of the address: what follows
      // answers that one.
      DateTime? next;
      for (var j = i + 1; j < log.length && !log[j].time.isAfter(t.time.add(CauseChain.window)); j++) {
        if (log[j].destination == address && log[j].type == TelegramType.write) {
          next = log[j].time;
          break;
        }
      }
      final chain = CauseChain.of(t, chainWindow(log, i), catalog);
      bool answers(ChainLink l) {
        final r = l.telegram;
        // Answers to read requests and measured values (power after switching)
        // are no end state of the scene.
        return r.destination != address &&
            r.type != TelegramType.response &&
            !CauseChain.isMeasurement(catalog[r.destination]?.dpt) &&
            (next == null || r.time.isBefore(next));
      }

      final reactions = listened
          ? chain.reactions.where(answers).toList()
          : [
              for (final l in chain.after)
                if (l.telegram.source != t.source && answers(l)) l,
            ];
      result.add(SceneCall(t, scene: scene, learn: false, reactions: reactions, byTime: !listened));
    }
    return result;
  }

  /// One profile per scene number (or value), in scene order.
  static List<SceneProfile> profiles(Iterable<SceneCall> calls) {
    final byKey = <String, List<SceneCall>>{};
    for (final c in calls) {
      (byKey[c.key] ??= []).add(c);
    }
    final result = <SceneProfile>[];
    for (final group in byKey.values) {
      group.sort((a, b) => a.telegram.time.compareTo(b.telegram.time));
      final recalls = [
        for (final c in group)
          if (!c.learn) c,
      ];
      final reactions = <int, SceneReaction>{};
      for (final c in recalls) {
        final first = <int>{};
        for (final l in c.reactions) {
          final t = l.telegram;
          final r = reactions[t.destination] ??= SceneReaction(t.destination, t.source);
          if (first.add(t.destination)) {
            // The offset of the first answer, the value of the last: a dimmer
            // that reports 10 %, 40 %, 80 % on the way counts once, ending at 80 %.
            r
              ..offsets.add(l.offset)
              ..telegrams.add(t)
              ..callTimes.add(c.telegram.time);
          } else {
            r.telegrams.last = t;
          }
        }
      }
      final sorted = reactions.values.toList()
        ..sort((a, b) {
          final byCount = b.count.compareTo(a.count);
          return byCount != 0 ? byCount : a.median.compareTo(b.median);
        });
      result.add(
        SceneProfile._(group.first.scene, recalls, [
          for (final c in group)
            if (c.learn) c,
        ], sorted),
      );
    }
    return result..sort((a, b) {
      final sa = a.scene, sb = b.scene;
      if (sa != null && sb != null) return sa.compareTo(sb);
      if (sa != null || sb != null) return sa != null ? -1 : 1;
      return a.sample.key.compareTo(b.sample.key);
    });
  }
}
