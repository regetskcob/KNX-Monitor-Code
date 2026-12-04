import '../catalog_store.dart';
import '../knx/group_catalog.dart' show DeviceInfo;
import '../knx/telegram.dart';
import 'commissioning.dart' show isStatusGroup;
import 'device_art.dart' show deviceChannels;
import 'device_channels.dart';
import 'device_shapes.dart';
import 'history_store.dart';
import 'history_window.dart' show HistoryReader;
import 'locks.dart';
import 'object_groups.dart';

/// What switches the load of a channel, and so what wears out.
enum ContactKind {
  /// Mechanical relay: every switching operation costs a little contact life.
  relay,

  /// Semiconductor output (triac, MOSFET): no contact wear worth counting.
  electronic,
}

/// Thresholds and assumptions of the switching-cycle counter, deliberately
/// cautious and stated openly in the app.
abstract final class CycleRules {
  /// Assumed electrical life of a relay of a KNX switch actuator at rated
  /// load, in switching operations. Data sheets of common switch actuators
  /// name 100,000 (10^5) for resistive load (AC1); the project does not know
  /// the product data, so this is the assumption for every relay channel.
  static const relayLife = 100000;

  /// Days of the long-term history that are read at most.
  static const historyDays = 30;

  /// Only for telegrams without [Coverage] (history of an older version, a
  /// recording, a server without signs of life): there the recording itself
  /// says nothing about gaps, so a silence has to be guessed at. Otherwise the
  /// signs of life decide, and a quiet bus counts as observed however long.
  ///
  /// Silence on the whole bus longer than this always counts as "not
  /// observed" (app closed, box switched off): the time does not count and the
  /// state of every channel is unknown afterwards.
  static const gap = Duration(hours: 6);

  /// A shorter silence counts as "not observed" too when it is much longer
  /// than the usual distance between telegrams of the installation
  /// ([gapFactor] times the average of the part read), but never below
  /// [minGap]: a history kept on the device has a pause between two sessions
  /// of the app, and a busy bus is never silent for half an hour.
  static const gapFactor = 30;
  static const minGap = Duration(minutes: 30);

  /// Silence that counts as "not observed" in a part of the bus traffic with
  /// [count] telegrams over [span].
  static Duration gapFor(int count, Duration span) {
    if (count < 2) return gap;
    final usual = span * gapFactor ~/ (count - 1);
    return usual < minGap ? minGap : (usual > gap ? gap : usual);
  }

  /// Average per day and the projection need at least this much observed time.
  static const minObserved = Duration(hours: 24);

  /// Window and count from which a channel counts as flapping.
  static const burstWindow = Duration(minutes: 10);
  static const burstCount = 20;

  /// A relay whose assumed life would be used up in fewer years than this at
  /// the observed rate gets a wear hint.
  static const lifeWarnYears = 3;
}

/// A channel whose switching operations are counted.
class CycleSource {
  const CycleSource({
    required this.device,
    required this.label,
    required this.addresses,
    required this.fromStatus,
    required this.contact,
    this.title,
  });

  /// Individual address of the actuator.
  final int device;

  /// Channel label ("A", "3"); empty for a channel without one.
  final String label;

  /// Name of the channel from the group addresses, if known.
  final String? title;

  /// Group addresses whose values make up the channel state: the status
  /// feedback if the project has one, otherwise all switching commands.
  final List<int> addresses;

  /// Whether [addresses] are the status feedback (the relay's own report)
  /// rather than the commands sent to it.
  final bool fromStatus;
  final ContactKind contact;

  /// Stable identity within one installation.
  String get key => '$device/$label';
}

/// Product names of devices that are not switch actuators although they have
/// switching inputs on a DIN rail (logic, gateways, controllers).
final _notActuator = RegExp(
  r'logik|logic|gateway|router|schnittstelle|interface|dali|controller|regler|zeitschaltuhr|timer|'
  r'koppler|coupler|spannungsversorgung|power supply|netzteil|visu|server',
  caseSensitive: false,
);

/// Product names of semiconductor outputs.
final _electronic = RegExp(
  r'elektronisch|electronic|triac|halbleiter|semiconductor|mosfet|dimm|heizungsaktor|heating actuator|'
  r'thermoelektr|thermoelectr',
  caseSensitive: false,
);

/// Whether [pattern] matches the device: the manufacturer's product text if
/// known; otherwise the name the user gave it, as whole words only, so a room
/// in the name ("Schaltaktor Serverraum") does not decide.
bool _deviceMatches(RegExp pattern, DeviceInfo? info) {
  final product = info?.product?.trim() ?? '';
  if (product.isNotEmpty) return pattern.hasMatch(product);
  final name = info?.name ?? '';
  return RegExp(r'\b(?:' + pattern.pattern + r')\b', caseSensitive: false).hasMatch(name);
}

/// A receiving switching command of a channel: DPT 1, not a lock, not up/down
/// or step (1.008, 1.007) of a blind.
bool _isCommand(DeviceObject o, CatalogStore c) {
  final g = c.info(o.address);
  final dpt = c.dptOf(o.address);
  if (o.sends || g == null || dpt?.main != 1 || dpt?.sub == 7 || dpt?.sub == 8) return false;
  return lockSense(g, dpt) == null && !isStatusGroup(g);
}

/// Status addresses that report something other than the relay state.
final _notSwitchStatus = RegExp(
  r'überlast|ueberlast|overload|invert|alarm|störung|stoerung|fault|fehler|error|strom|current|sperr|lock',
  caseSensitive: false,
);

/// Words of the actual switching feedback.
final _switchStatus = RegExp(r'schalt|switch|ein/aus|on/off', caseSensitive: false);

/// The one status address that reports the relay state: several reports of a
/// channel (switching, overload, inverted) do not share one state.
int? _switchStatusOf(List<DeviceObject> candidates, CatalogStore c) {
  int score(DeviceObject o) {
    final text = '${o.text ?? ''} ${c.info(o.address)?.name ?? ''}';
    if (_notSwitchStatus.hasMatch(text)) return 0;
    return _switchStatus.hasMatch(text) ? 2 : 1;
  }

  DeviceObject? best;
  for (final o in candidates) {
    if (score(o) > (best == null ? 0 : score(best))) best = o;
  }
  return best?.address;
}

/// Channels of [device] whose switching operations can be counted: channels of
/// a DIN rail actuator with a receiving switching object (DPT 1) that is not a
/// lock, decided by the data point types, not by names ("Bad Heizung schalten"
/// on a relay counts). Blind channels (1.007/1.008), dimming channels (DPT 3,
/// or a brightness value on an electronic device) do not count. The status
/// feedback is preferred, because it reports what the relay really did,
/// central and scene commands included. An address on several objects of the
/// device (a central address) is no channel of its own, but an extra command
/// of the channels it reaches.
List<CycleSource> cycleSourcesOf(int device, List<DeviceChannel> channels, {CatalogStore? store}) {
  final c = store ?? CatalogStore.instance;
  final info = c.catalog.devices[device];
  if (_deviceMatches(_notActuator, info)) return const [];
  final contact = _deviceMatches(_electronic, info) ? ContactKind.electronic : ContactKind.relay;
  int linksOnDevice(int a) => c.catalog[a]?.links.where((l) => l.device == device).length ?? 0;
  // Every receiving switching object of the device: object number → addresses.
  final byObject = <int, Set<int>>{};
  for (final channel in channels) {
    for (final o in channel.objects) {
      if (o.number != null && _isCommand(o, c)) (byObject[o.number!] ??= {}).add(o.address);
    }
  }
  final out = <CycleSource>[];
  for (final channel in channels) {
    if (channel.label.isEmpty && channel.title == null) continue;
    final dpts = [for (final o in channel.objects) c.dptOf(o.address)];
    if (dpts.any((d) => d?.main == 3 || (d?.main == 1 && (d?.sub == 7 || d?.sub == 8)))) continue;
    if (contact == ContactKind.electronic && dpts.any((d) => d?.main == 5 && d?.sub == 1)) continue;
    final status = <DeviceObject>[];
    final commands = <int>[];
    final extra = <int>[];
    for (final o in channel.objects) {
      final g = c.info(o.address);
      final dpt = c.dptOf(o.address);
      if (g == null || dpt?.main != 1) continue;
      if (lockSense(g, dpt) != null) continue;
      if (isStatusGroup(g)) {
        if (o.sends && status.every((s) => s.address != o.address)) status.add(o);
      } else if (_isCommand(o, c) && !commands.contains(o.address)) {
        commands.add(o.address);
        // Other addresses on the same object (a central address in a project
        // whose channels come from the address names).
        extra.addAll(byObject[o.number] ?? const <int>{});
      }
    }
    // Without a command it is not an output (a push button sends, it is not
    // switched); with shared addresses only it is a central address.
    if (commands.isEmpty || commands.every((a) => linksOnDevice(a) > 1)) continue;
    for (final a in extra) {
      if (!commands.contains(a)) commands.add(a);
    }
    final feedback = _switchStatusOf(status, c);
    out.add(
      CycleSource(
        device: device,
        label: channel.label,
        title: channel.title ?? _titleOf(device, commands, c),
        addresses: feedback != null ? [feedback] : commands,
        fromStatus: feedback != null,
        contact: contact,
      ),
    );
  }
  return out;
}

/// Name of the switched object ("Küche Decke") from the group address names;
/// addresses of this channel alone first, so a central address ("Licht
/// Zentral Aus") does not name it.
String? _titleOf(int device, List<int> commands, CatalogStore store) {
  final index = ObjectIndex.forCatalog(store.catalog);
  int shared(int a) => store.catalog[a]?.links.where((l) => l.device == device).length ?? 0;
  for (final a in [...commands]..sort((x, y) => shared(x).compareTo(shared(y)))) {
    final group = index.objectOf(a);
    final title = group?.title;
    if (title == null || title.isEmpty) continue;
    final room = group?.room;
    return room == null || title.startsWith(room) ? title : '$room $title';
  }
  return null;
}

/// Countable channels of all DIN rail devices of the loaded project, by
/// device address; only [device] if given.
List<CycleSource> cycleSourcesOfProject({int? device, CatalogStore? store}) {
  final c = store ?? CatalogStore.instance;
  final catalog = c.catalog;
  final devices = device != null ? [device] : (catalog.devices.keys.toList()..sort());
  return [
    for (final d in devices)
      if (catalog.devices[d] case final info? when !info.isTunnel && shapeOf(d, catalog) == DeviceShape.din)
        ...cycleSourcesOf(d, deviceChannels(d), store: c),
  ];
}

/// Why a channel stands out.
enum CycleHintKind {
  /// Many switching operations in a few minutes: a flapping detector or a
  /// logic loop.
  flapping,

  /// The relay switches so often that the assumed life lasts only a few years.
  heavy,
}

/// Most switching operations within [CycleRules.burstWindow] and when.
typedef CycleBurst = ({DateTime at, int count});

/// Switching operations of one channel.
class ChannelCycles {
  const ChannelCycles({required this.source, required this.transitions, required this.observed, this.burst, this.last});

  final CycleSource source;

  /// Changes 0 → 1 and 1 → 0. Repeated equal values and the first value after
  /// a gap do not count.
  final int transitions;

  /// Observed time of the bus (the same for all channels).
  final Duration observed;

  /// Densest stretch, if there was a switching operation at all.
  final CycleBurst? burst;

  /// Time of the last switching operation.
  final DateTime? last;

  /// Whether the observed time carries an average per day.
  bool get projectable => observed >= CycleRules.minObserved;

  /// Switching operations per day; `null` below [CycleRules.minObserved].
  double? get perDay => projectable ? transitions * Duration.secondsPerDay / observed.inSeconds : null;

  /// Projected switching operations per year.
  double? get perYear => perDay == null ? null : perDay! * 365;

  /// Years the assumed relay life lasts at this rate, counted from new;
  /// `null` for electronic outputs, without a projection or without switching.
  double? get lifeYears {
    final year = perYear;
    if (source.contact != ContactKind.relay || year == null || year <= 0) return null;
    return CycleRules.relayLife / year;
  }

  /// Hint for the channel, flapping first.
  CycleHintKind? get hint {
    if ((burst?.count ?? 0) >= CycleRules.burstCount) return CycleHintKind.flapping;
    if (lifeYears case final years? when years < CycleRules.lifeWarnYears) return CycleHintKind.heavy;
    return null;
  }
}

/// Mutable state of one channel while counting.
class _Track {
  _Track(this.source);

  final CycleSource source;
  bool? value;
  int transitions = 0;
  DateTime? last;
  final window = <DateTime>[];
  CycleBurst? burst;

  void observe(bool v, DateTime time) {
    final before = value;
    value = v;
    if (before == null || before == v) return;
    transitions++;
    last = time;
    window.add(time);
    final from = time.subtract(CycleRules.burstWindow);
    while (window.isNotEmpty && window.first.isBefore(from)) {
      window.removeAt(0);
    }
    if (burst == null || window.length > burst!.count) burst = (at: window.first, count: window.length);
  }

  void forget() {
    value = null;
    window.clear();
  }
}

/// Counts switching operations from telegrams fed in time order, chunk by
/// chunk (a day of history at a time), so a month never has to be in memory.
/// Reads telegrams only; it never queries the bus.
class CycleCounter {
  /// [coverage] says when the bus was really recorded; where it knows nothing (older history, a
  /// recording) a silence counts as not observed by [CycleRules.gapFor].
  CycleCounter(Iterable<CycleSource> sources, {this._coverage = Coverage.unknown}) {
    for (final s in sources) {
      final track = _Track(s);
      _tracks.add(track);
      for (final a in s.addresses) {
        (_byAddress[a] ??= []).add(track);
      }
    }
  }

  final _tracks = <_Track>[];
  final _byAddress = <int, List<_Track>>{};
  DateTime? _previous;
  Duration _observed = Duration.zero;
  DateTime? _first;
  Coverage _coverage;

  /// First gap of [_coverage] that may still overlap a step: steps come in time order.
  int _gapIndex = 0;

  /// Adds a stretch without recording found while reading (a day that could not be read).
  void addGap(CoverageGap gap) {
    _coverage = _coverage.withGaps([gap]);
    _gapIndex = 0;
  }

  /// Part of [from]–[to] without recording, moving [_gapIndex] along.
  Duration _missing(DateTime from, DateTime to) {
    final gaps = _coverage.gaps;
    while (_gapIndex < gaps.length && !gaps[_gapIndex].to.isAfter(from)) {
      _gapIndex++;
    }
    var sum = Duration.zero;
    for (var i = _gapIndex; i < gaps.length && gaps[i].from.isBefore(to); i++) {
      final a = gaps[i].from.isAfter(from) ? gaps[i].from : from;
      final b = gaps[i].to.isBefore(to) ? gaps[i].to : to;
      if (b.isAfter(a)) sum += b.difference(a);
    }
    return sum;
  }

  /// First telegram seen.
  DateTime? get first => _first;

  /// Last telegram seen.
  DateTime? get last => _previous;

  /// Observed time so far: time without recording left out ([Coverage], otherwise
  /// [CycleRules.gapFor]).
  Duration get observed => _observed;

  /// Feeds [telegrams], sorted by time. Every telegram counts for the observed
  /// time; only those of counted addresses change a channel.
  void add(Iterable<Telegram> telegrams) {
    final list = telegrams is List<Telegram> ? telegrams : telegrams.toList();
    if (list.isEmpty) return;
    final gap = CycleRules.gapFor(list.length, list.last.time.difference(list.first.time));
    for (final t in list) {
      _first ??= t.time;
      final previous = _previous;
      if (previous != null) {
        final step = t.time.difference(previous);
        if (step <= Duration.zero) {
          // Same time: nothing to add.
        } else if (_coverage.knows(previous)) {
          // Recorded except for the gaps: a quiet bus counts in full, however long.
          final missing = _missing(previous, t.time);
          if (missing > Duration.zero) _forget();
          _observed += step - missing;
        } else if (step > gap) {
          // Not observed: what happened in between is unknown.
          _forget();
        } else {
          _observed += step;
        }
      }
      if (previous == null || t.time.isAfter(previous)) _previous = t.time;
      final tracks = _byAddress[t.destination];
      if (tracks == null) continue;
      final value = switchValue(t);
      if (value == null) continue;
      for (final track in tracks) {
        track.observe(value, t.time);
      }
    }
  }

  void _forget() {
    for (final track in _tracks) {
      track.forget();
    }
  }

  /// Counts the recorded time from [start] to the first telegram, where [Coverage.leadKnown] says
  /// the recording ran before it (a quiet morning on the first day).
  void lead(DateTime start) {
    final first = _first;
    if (first == null || !_coverage.leadKnown || !start.isBefore(first)) return;
    final from = _coverage.since!.isAfter(start) ? _coverage.since! : start;
    if (from.isBefore(first)) _observed += first.difference(from) - _coverage.missing(from, first);
  }

  /// Counts the recorded time from the last telegram to [end] (a quiet night up to now).
  void close(DateTime end) {
    final last = _previous;
    if (last == null || !end.isAfter(last) || !_coverage.knows(last)) return;
    _observed += end.difference(last) - _coverage.missing(last, end);
  }

  /// Result per channel, in the order of the sources.
  List<ChannelCycles> get result => [
    for (final t in _tracks)
      ChannelCycles(source: t.source, transitions: t.transitions, observed: _observed, burst: t.burst, last: t.last),
  ];
}

/// On/off value of a switching telegram; `null` for read requests and
/// telegrams that carry no single bit.
bool? switchValue(Telegram t) {
  if (t.type == TelegramType.read || t.data.isEmpty) return null;
  if (!t.isSmall && t.data.length != 1) return null;
  return t.data.last & 1 == 1;
}

/// What [countCycles] read.
class CycleCount {
  const CycleCount({
    required this.channels,
    required this.days,
    required this.observed,
    this.unreadable = 0,
    this.from,
    this.to,
  });

  final List<ChannelCycles> channels;

  /// Days of the long-term history that went in.
  final int days;

  /// Days of the long-term history that could not be read and were left out.
  final int unreadable;
  final Duration observed;
  final DateTime? from;
  final DateTime? to;
}

/// Counts the switching operations of [sources] over the last
/// [CycleRules.historyDays] days of [history] and the [capture] telegrams
/// newer than the history (not written yet). Where [HistoryReader.coverage]
/// knows when the bus was recorded, exactly that time counts as observed (a
/// quiet night too); days missing from the history or not readable count as
/// not observed. `null` when [cancelled] says so.
Future<CycleCount?> countCycles({
  required List<CycleSource> sources,
  required List<Telegram> capture,
  required HistoryReader history,
  int days = CycleRules.historyDays,
  void Function(int done, int total)? progress,
  bool Function()? cancelled,
  DateTime Function() clock = DateTime.now,
}) async {
  final now = clock();
  var picked = const <HistoryDay>[];
  try {
    final recent = [
      for (final d in await history.days())
        if (!d.withoutTime) d,
    ]..sort((a, b) => b.date.compareTo(a.date));
    picked = recent.take(days).toList().reversed.toList();
  } on Object {
    // No history (none kept, box unreachable): the capture alone.
  }
  DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
  DateTime nextDay(DateTime d) => DateTime(d.year, d.month, d.day + 1);
  final start = picked.isNotEmpty ? dayOf(picked.first.date) : (capture.isEmpty ? now : capture.first.time);
  var coverage = Coverage.unknown;
  try {
    coverage = await history.coverage(start, now);
  } on Object {
    // Server without outages (older version) or not reachable: guessed from silence.
  }
  if (cancelled?.call() ?? false) return null;
  // Days between the first one read and today without a file were not recorded (switched off,
  // deleted); today's file may simply not exist yet.
  final present = {for (final d in picked) dayOf(d.date)};
  final today = dayOf(now);
  coverage = coverage.withGaps([
    if (picked.isNotEmpty)
      for (var d = start; d.isBefore(today); d = nextDay(d))
        if (!present.contains(d)) (from: d, to: nextDay(d)),
  ]);
  final counter = CycleCounter(sources, coverage: coverage);
  var unreadable = 0;
  for (final (i, day) in picked.indexed) {
    progress?.call(i, picked.length);
    final List<Telegram> telegrams;
    try {
      telegrams = await history.telegrams(day);
    } on Object {
      // One day not readable (connection lost): left out, its time counts as
      // not observed.
      if (cancelled?.call() ?? false) return null;
      unreadable++;
      counter.addGap((from: dayOf(day.date), to: nextDay(dayOf(day.date))));
      continue;
    }
    if (cancelled?.call() ?? false) return null;
    counter.add(telegrams);
  }
  progress?.call(picked.length, picked.length);
  final latest = counter.last;
  counter
    ..add([
      for (final t in capture)
        if (latest == null || t.time.isAfter(latest)) t,
    ])
    ..lead(start)
    ..close(now);
  return CycleCount(
    channels: counter.result,
    days: picked.length - unreadable,
    unreadable: unreadable,
    observed: counter.observed,
    from: counter.first,
    to: counter.last,
  );
}
