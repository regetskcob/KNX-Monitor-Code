import '../catalog_store.dart';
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

  /// Silence on the whole bus longer than this counts as "not observed" (app
  /// closed, box switched off): the time does not count and the state of
  /// every channel is unknown afterwards.
  static const gap = Duration(hours: 6);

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

/// Channels of [device] whose switching operations can be counted: switching
/// channels of a DIN rail actuator with a switching object (DPT 1) that is not
/// a lock. The status feedback is preferred, because it reports what the relay
/// really did, central and scene commands included.
List<CycleSource> cycleSourcesOf(int device, List<DeviceChannel> channels, {CatalogStore? store}) {
  final c = store ?? CatalogStore.instance;
  final info = c.catalog.devices[device];
  final product = '${info?.product ?? ''} ${info?.name ?? ''}';
  if (_notActuator.hasMatch(product)) return const [];
  final contact = _electronic.hasMatch(product) ? ContactKind.electronic : ContactKind.relay;
  final out = <CycleSource>[];
  for (final channel in channels) {
    if (channel.label.isEmpty && channel.title == null) continue;
    if (channel.kind != ChannelKind.switching) continue;
    final status = <int>[];
    final commands = <int>[];
    for (final o in channel.objects) {
      final g = c.info(o.address);
      final dpt = c.dptOf(o.address);
      if (g == null || dpt?.main != 1) continue;
      if (lockSense(g, dpt) != null) continue;
      if (isStatusGroup(g)) {
        if (o.sends && !status.contains(o.address)) status.add(o.address);
      } else if (!o.sends && !commands.contains(o.address)) {
        commands.add(o.address);
      }
    }
    // Without a command it is not an output (a push button sends, it is not switched).
    if (commands.isEmpty) continue;
    out.add(
      CycleSource(
        device: device,
        label: channel.label,
        title: channel.title ?? _titleOf(device, commands, c),
        addresses: status.isNotEmpty ? status : commands,
        fromStatus: status.isNotEmpty,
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
  CycleCounter(Iterable<CycleSource> sources) {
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

  /// First telegram seen.
  DateTime? get first => _first;

  /// Last telegram seen.
  DateTime? get last => _previous;

  /// Observed time so far: gaps over [CycleRules.gap] left out.
  Duration get observed => _observed;

  /// Feeds [telegrams], sorted by time. Every telegram counts for the observed
  /// time; only those of counted addresses change a channel.
  void add(Iterable<Telegram> telegrams) {
    for (final t in telegrams) {
      _first ??= t.time;
      final previous = _previous;
      if (previous != null) {
        final step = t.time.difference(previous);
        if (step > CycleRules.gap) {
          // Not observed: what happened in between is unknown.
          for (final track in _tracks) {
            track.forget();
          }
        } else if (step > Duration.zero) {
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
  const CycleCount({required this.channels, required this.days, required this.observed, this.from, this.to});

  final List<ChannelCycles> channels;

  /// Days of the long-term history that went in.
  final int days;
  final Duration observed;
  final DateTime? from;
  final DateTime? to;
}

/// Counts the switching operations of [sources] over the last
/// [CycleRules.historyDays] days of [history] and the [capture] telegrams
/// newer than the history (not written yet). `null` when [cancelled] says so.
Future<CycleCount?> countCycles({
  required List<CycleSource> sources,
  required List<Telegram> capture,
  required HistoryReader history,
  int days = CycleRules.historyDays,
  void Function(int done, int total)? progress,
  bool Function()? cancelled,
}) async {
  final counter = CycleCounter(sources);
  final List<HistoryDay> all;
  try {
    all = await history.days();
  } on Object {
    // No history (none kept, box unreachable): the capture alone.
    counter.add(capture);
    return CycleCount(
      channels: counter.result,
      days: 0,
      observed: counter.observed,
      from: counter.first,
      to: counter.last,
    );
  }
  final recent = [
    for (final d in all)
      if (!d.withoutTime) d,
  ]..sort((a, b) => b.date.compareTo(a.date));
  final picked = recent.take(days).toList().reversed.toList();
  for (final (i, day) in picked.indexed) {
    progress?.call(i, picked.length);
    final telegrams = await history.telegrams(day);
    if (cancelled?.call() ?? false) return null;
    counter.add(telegrams);
  }
  progress?.call(picked.length, picked.length);
  final latest = counter.last;
  counter.add([
    for (final t in capture)
      if (latest == null || t.time.isAfter(latest)) t,
  ]);
  return CycleCount(
    channels: counter.result,
    days: picked.length,
    observed: counter.observed,
    from: counter.first,
    to: counter.last,
  );
}
