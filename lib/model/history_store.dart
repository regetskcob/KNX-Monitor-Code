import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../knx/knx_tunnel.dart';
import '../knx/telegram.dart';
import '../platform/addon.dart';
import '../platform/storage.dart';
import 'recording.dart';
import 'installation.dart';
import 'plan.dart';

/// A stretch of time in which nothing was recorded.
typedef CoverageGap = ({DateTime from, DateTime to});

/// When the bus was really being recorded: it tells a quiet bus (recorded, no telegrams) from time
/// in which nobody recorded (app closed, no bus connection, add-on or Box off). Without it a long
/// silence can only be guessed at.
@immutable
class Coverage {
  const Coverage({this.since, this.gaps = const [], this.leadKnown = false});

  /// Nothing known (history of an older version, an older server).
  static const unknown = Coverage();

  /// From when on [gaps] is complete; `null`: never. Earlier time can only be guessed at.
  final DateTime? since;

  /// Stretches without recording, sorted by start.
  final List<CoverageGap> gaps;

  /// Whether the time between [since] and the first telegram was recorded unless it lies in [gaps]
  /// (signs of life of this device). A server reports nothing before its first sign of life, so
  /// there the recording counts from the first telegram on.
  final bool leadKnown;

  /// Whether [gaps] is complete at [t].
  bool knows(DateTime t) => since != null && !t.isBefore(since!);

  /// Part of [from]–[to] that lies in [gaps].
  Duration missing(DateTime from, DateTime to) {
    var sum = Duration.zero;
    for (final g in gaps) {
      if (!g.from.isBefore(to)) break;
      final a = g.from.isAfter(from) ? g.from : from;
      final b = g.to.isBefore(to) ? g.to : to;
      if (b.isAfter(a)) sum += b.difference(a);
    }
    return sum;
  }

  /// With [more] gaps (days missing from the history or not readable).
  Coverage withGaps(Iterable<CoverageGap> more) =>
      Coverage(since: since, leadKnown: leadKnown, gaps: [...gaps, ...more]..sort((a, b) => a.from.compareTo(b.from)));
}

/// A day in the long-term history.
class HistoryDay {
  const HistoryDay(this.date, this.path, this.bytes, {this.installation, this.withoutTime = false});

  /// Meaningless for [withoutTime]; never display.
  final DateTime date;

  /// Path in the [AppStorage], e.g. "history/2026-10-14.ndjson".
  final String path;
  final int bytes;

  /// Installation the day belongs to (`null` = the active one).
  final String? installation;

  /// Box recording from a start without a synchronized clock: intervals are
  /// correct, date and time are not. Therefore only appears in [HistoryStore.withoutTime].
  final bool withoutTime;
}

/// Long-term history: writes every telegram to one file per day (one JSON line
/// per telegram) and deletes days outside the retention period.
///
/// In the Home Assistant add-on the server writes and maintains the history
/// itself (even without an open browser); here only reading remains, plus the
/// settings that go to the server.
class HistoryStore extends ChangeNotifier {
  HistoryStore._();

  static final instance = HistoryStore._();

  static const _daysKey = 'history_days';
  static List<int> get choices => serverManaged ? const [0, 1, 7, 30, 90, 365] : const [0, 1, 3, 7, 14];
  static const _flushInterval = Duration(seconds: 5);

  /// The add-on server manages the history.
  static bool get serverManaged => Addon.available;

  /// Retention in days; 0 = off.
  int retentionDays = 0;
  bool get enabled => retentionDays > 0;

  /// Tier without long-term history (e.g. subscription expired): nothing new is
  /// added, existing data remains. Otherwise it would record invisibly what the user cannot see.
  bool get paused => enabled && !serverManaged && !recordingAllowed();

  @visibleForTesting
  static bool Function() recordingAllowed = () => Plan.instance.allows(Feature.longHistory);

  /// Add-on only: limit in MB and write interval in seconds (0 = immediately).
  int maxMegabytes = 1000;
  int flushSeconds = 5;
  static const sizeChoices = [250, 1000, 4000, 16000];
  static const flushChoices = [0, 5, 60, 600];

  final _buffer = <Telegram>[];
  Timer? _timer;

  static const _dir = 'history';

  /// History of the active installation.
  AppStorage get _storage => InstallationStore.instance.storage;

  static String _name(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.ndjson';

  Future<void> load() async {
    if (serverManaged) return _loadServer();
    final prefs = await SharedPreferences.getInstance();
    retentionDays = prefs.getInt(_daysKey) ?? 0;
    // Never clear on load: a missing setting (preferences lost or set aside as
    // unreadable) reads as "off" and would wipe the whole history.
    await _prune();
    notifyListeners();
  }

  Future<void> _loadServer() async {
    try {
      final config = ((await Addon.status())['config'] as Map?)?.cast<String, Object?>() ?? const {};
      retentionDays = config['retentionDays'] as int? ?? 7;
      maxMegabytes = config['maxMegabytes'] as int? ?? 1000;
      flushSeconds = config['flushSeconds'] as int? ?? 5;
    } on Object {
      // Older add-on without continuous recording.
    }
    notifyListeners();
  }

  /// Add-on only: settings to the server.
  Future<void> configureServer({int? retention, int? maxMegabytes, int? flushSeconds}) async {
    final status = await Addon.configure({
      'retentionDays': ?retention,
      'maxMegabytes': ?maxMegabytes,
      'flushSeconds': ?flushSeconds,
    });
    final config = (status['config'] as Map?)?.cast<String, Object?>() ?? const {};
    retentionDays = config['retentionDays'] as int? ?? retentionDays;
    this.maxMegabytes = config['maxMegabytes'] as int? ?? this.maxMegabytes;
    this.flushSeconds = config['flushSeconds'] as int? ?? this.flushSeconds;
    notifyListeners();
  }

  Future<void> setRetention(int days) async {
    if (serverManaged) return configureServer(retention: days);
    retentionDays = days;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_daysKey, days);
    if (!enabled) _buffer.clear();
    await _prune(clearWhenOff: true);
    notifyListeners();
  }

  /// At most this many wait in memory when nothing can be written.
  static const _maxPending = 50000;

  /// Queues a telegram; writing happens in batches every few seconds.
  void add(Telegram t) {
    if (!enabled || serverManaged || paused) return;
    _buffer.add(t);
    _timer ??= Timer(_flushInterval, flush);
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    if (_buffer.isEmpty) return;
    final pending = List.of(_buffer);
    _buffer.clear();
    // Group by day (midnight can fall within a batch).
    final byDay = <String, StringBuffer>{};
    for (final t in pending) {
      (byDay[_name(t.time)] ??= StringBuffer()).writeln(jsonEncode(t.toJson()));
    }
    try {
      for (final MapEntry(key: name, value: lines) in byDay.entries) {
        await _storage.append('$_dir/$name', lines.toString());
      }
    } on Object catch (e) {
      // Disk full, keychain disrupted: do not discard, try again later. Whole
      // batches, so no duplicates except for the day already written.
      debugPrint('Verlauf: nicht geschrieben: $e');
      _buffer.insertAll(0, pending);
      if (_buffer.length > _maxPending) _buffer.removeRange(0, _buffer.length - _maxPending);
      _timer ??= Timer(_flushInterval * 6, flush);
    }
    // An app that runs for days never restarts: tidy up once per day here.
    if (_prunedOn != _name(DateTime.now())) await _prune();
    notifyListeners();
  }

  // ------------------------------------------------------------ signs of life

  /// While the monitor is connected to the bus, a sign of life once a minute: in memory for the
  /// capture, and in `history/<day>.alive` (one time in milliseconds per line) while this device
  /// keeps the history. [coverage] reads them.
  static const beatInterval = Duration(minutes: 1);

  /// Signs of life further apart than this leave a gap (app in the background, connection lost,
  /// device asleep).
  static const beatGap = Duration(minutes: 3);

  ValueListenable<TunnelState>? _state;
  bool _persistBeats = false;
  Timer? _beatTimer;

  /// Signs of life since the monitor opened, for its capture (also without a history).
  final _sessionBeats = <DateTime>[];

  /// The longest a capture reaches back (Plus keeps 24 hours in memory; with room to spare).
  static const _sessionKeep = Duration(days: 3);

  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// Follows the connection of the monitor's tunnel. [persist]: this device writes the history
  /// (not the demo house, not via the add-on or a Box, whose server keeps its own signs of life).
  void attach(ValueListenable<TunnelState> state, {required bool persist}) {
    detach();
    _sessionBeats.clear();
    _state = state;
    _persistBeats = persist;
    state.addListener(_onState);
    _onState();
  }

  /// The monitor closed: its capture and with it the signs of life in memory are gone.
  void detach() {
    _sessionBeats.clear();
    _state?.removeListener(_onState);
    _state = null;
    _beatTimer?.cancel();
    _beatTimer = null;
  }

  void _onState() {
    final connected = _state?.value == TunnelState.connected;
    if (connected && _beatTimer == null) {
      unawaited(_beat());
      _beatTimer = Timer.periodic(beatInterval, (_) => unawaited(_beat()));
    } else if (!connected) {
      _beatTimer?.cancel();
      _beatTimer = null;
    }
  }

  /// A sign of life now, as the timer gives it.
  @visibleForTesting
  Future<void> debugBeat() => _beat();

  Future<void> _beat() async {
    if (_state?.value != TunnelState.connected) return;
    final now = clock();
    _sessionBeats.add(now);
    final keepFrom = now.subtract(_sessionKeep);
    while (_sessionBeats.first.isBefore(keepFrom)) {
      _sessionBeats.removeAt(0);
    }
    if (!_persistBeats || !enabled || serverManaged || paused) return;
    try {
      await _storage.append('$_dir/${_aliveName(now)}', '${now.millisecondsSinceEpoch}\n');
    } on Object catch (e) {
      // Disk full: the minute counts as not recorded, which is honest.
      debugPrint('Verlauf: Lebenszeichen nicht geschrieben: $e');
    }
  }

  static String _aliveOf(HistoryDay day) => '$_dir/${_aliveName(day.date)}';

  static String _aliveName(DateTime d) => _name(d).replaceFirst('.ndjson', '.alive');

  static final _aliveFile = RegExp(r'^(\d{4}-\d{2}-\d{2})\.alive$');

  /// When the monitor's capture was received, from the signs of life in memory: for analyses of
  /// the capture alone (project check). [Coverage.unknown] before the first one.
  Coverage get sessionCoverage {
    if (_sessionBeats.isEmpty) return Coverage.unknown;
    final gaps = <CoverageGap>[];
    var previous = _sessionBeats.first;
    for (final t in _sessionBeats.skip(1)) {
      if (t.difference(previous) > beatGap) gaps.add((from: previous, to: t));
      previous = t;
    }
    final now = clock();
    if (now.difference(previous) > beatGap) gaps.add((from: previous, to: now));
    return Coverage(since: _sessionBeats.first, gaps: gaps, leadKnown: true);
  }

  /// Coverage from the [outages] a server reports (`/api/bus/availability`) and the start of its
  /// current bus connection ([connectedSince], `since` of `/api/bus`). The server counts time
  /// before its first heartbeat in the period as unknown and reports no outage there, so an empty
  /// list proves nothing by itself: gaps are complete only from the first outage on (it starts at
  /// a heartbeat) or from the first heartbeat of the current connection (one a minute, so at most
  /// a minute after [connectedSince]), whichever is earlier. [Coverage.unknown] without either.
  @visibleForTesting
  static Coverage serverCoverage(List<Object?> outages, {DateTime? connectedSince}) {
    final gaps = <CoverageGap>[
      for (final o in outages)
        // A further tap point that was gone is no gap of the bus itself.
        if (o case {'from': final int from, 'to': final int to, 'kind': final Object? kind} when kind != 'tap')
          (from: DateTime.fromMillisecondsSinceEpoch(from), to: DateTime.fromMillisecondsSinceEpoch(to)),
    ]..sort((a, b) => a.from.compareTo(b.from));
    DateTime? since = connectedSince?.add(const Duration(minutes: 1));
    if (gaps.isNotEmpty && (since == null || gaps.first.from.isBefore(since))) since = gaps.first.from;
    // Time with telegrams was recorded; outages say where it was not.
    return since == null ? Coverage.unknown : Coverage(since: since, gaps: gaps);
  }

  /// When the bus was recorded between [from] and [to]: on the add-on or a Box from the outages
  /// its server reports, on this device from its signs of life. [Coverage.unknown] for history
  /// written before signs of life existed; throws if the server does not answer.
  Future<Coverage> coverage(DateTime from, DateTime to) async {
    if (serverManaged) {
      final outages = await Addon.outages(from, to);
      DateTime? connected;
      try {
        if ((await Addon.status())['since'] case final int ms) connected = DateTime.fromMillisecondsSinceEpoch(ms);
      } on Object {
        // Without the bus status only the outages tell from when on the server kept watch.
      }
      return serverCoverage(outages, connectedSince: connected);
    }
    final beats = <DateTime>[];
    DateTime? since;
    final files = [
      for (final f in await _storage.list(_dir))
        if (_aliveFile.firstMatch(f.name) case final m?) (name: f.name, date: DateTime.parse(m[1]!)),
    ]..sort((a, b) => a.date.compareTo(b.date));
    final firstDay = DateTime(from.year, from.month, from.day - 1);
    for (final (i, f) in files.indexed) {
      // The oldest file only for [since]; otherwise the days around the period.
      if (i > 0 && (f.date.isBefore(firstDay) || f.date.isAfter(to))) continue;
      for (final line in const LineSplitter().convert(await _storage.read('$_dir/${f.name}') ?? '')) {
        final ms = int.tryParse(line.trim());
        if (ms == null) continue; // a line cut off when the app was ended
        final t = DateTime.fromMillisecondsSinceEpoch(ms);
        if (since == null || t.isBefore(since)) since = t;
        if (!t.isBefore(from.subtract(beatGap)) && !t.isAfter(to)) beats.add(t);
      }
    }
    for (final t in _sessionBeats) {
      if (since == null || t.isBefore(since)) since = t;
      if (!t.isBefore(from.subtract(beatGap)) && !t.isAfter(to)) beats.add(t);
    }
    if (since == null) return Coverage.unknown;
    beats.sort();
    final gaps = <CoverageGap>[];
    var previous = since.isAfter(from) ? since : from;
    for (final t in beats) {
      if (t.difference(previous) > beatGap) gaps.add((from: previous, to: t));
      if (t.isAfter(previous)) previous = t;
    }
    if (to.difference(previous) > beatGap) gaps.add((from: previous, to: to));
    return Coverage(since: since, gaps: gaps, leadKnown: true);
  }

  /// Saved days, newest first – of the active installation or of [installation]
  /// (e.g. the week at a previous customer's, without switching the box).
  Future<List<HistoryDay>> days({String? installation}) async {
    final result = <HistoryDay>[];
    for (final f in await _files(installation)) {
      if (!f.name.endsWith('.ndjson')) continue;
      final date = DateTime.tryParse(f.name.replaceAll('.ndjson', ''));
      if (date != null) result.add(HistoryDay(date, '$_dir/${f.name}', f.size, installation: installation));
    }
    return result..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Sections of the box without a synchronized clock (`unsynced-…`), newest file first.
  Future<List<HistoryDay>> withoutTime({String? installation}) async {
    final found = [
      for (final f in await _files(installation))
        if (RegExp(r'^unsynced-\d+(-\d+)?\.ndjson$').hasMatch(f.name))
          HistoryDay(DateTime(0), '$_dir/${f.name}', f.size, installation: installation, withoutTime: true),
    ];
    return found..sort((a, b) => b.path.compareTo(a.path));
  }

  Future<List<StoredFile>> _files(String? installation) async {
    final id = installation ?? InstallationStore.instance.active.id;
    // Via the Busclear Box: its history, not the (empty) one on this device.
    return Addon.box != null
        ? [
            for (final f in (await _boxFiles(id)).cast<Map<Object?, Object?>>())
              (name: f['name']! as String, size: (f['size'] as num?)?.toInt() ?? 0),
          ]
        : await _storageOf(installation).list(_dir);
  }

  /// Storage of an installation other than the active one.
  AppStorage _storageOf(String? installation) =>
      installation == null || kIsWeb ? _storage : ScopedStorage(AppStorage.instance, 'installations/$installation/');

  /// History on the box; older boxes do not know installations (404) and keep
  /// it in the root. Any other refusal (403: a paired device only sees the
  /// active installation) must not fall back, or the active installation's
  /// history would appear under another installation's name.
  Future<List<Object?>> _boxFiles(String installation) async {
    try {
      return await Addon.listInstallationFiles(InstallationStore.instance.boxIdOf(installation), _dir);
    } on AddonException catch (e) {
      if (e.status != 404) rethrow;
      return Addon.listFiles(_dir);
    }
  }

  Future<List<int>?> _boxFile(HistoryDay day) async {
    final id = day.installation ?? InstallationStore.instance.active.id;
    try {
      return await Addon.getInstallationFile(InstallationStore.instance.boxIdOf(id), day.path);
    } on AddonException catch (e) {
      if (e.status != 404) rethrow;
      return Addon.getFile(day.path);
    }
  }

  /// Opens a day as a recording (for all views, playback, export).
  Future<Recording> open(HistoryDay day, {required String name}) async {
    final telegrams = <Telegram>[];
    int? firstMono;
    int? firstTime;
    final text = Addon.box != null
        ? utf8.decode(await _boxFile(day) ?? const [], allowMalformed: true)
        : await _storageOf(day.installation).read(day.path) ?? '';
    final lines = const LineSplitter().convert(text);
    for (var i = 0; i < lines.length; i++) {
      // A busy day has 100,000 lines and more: in blocks, so the UI keeps
      // drawing (the web has no isolates; a whole day froze it for a second).
      if (i > 0 && i % 4000 == 0) await Future<void>.delayed(Duration.zero);
      final line = lines[i];
      if (line.trim().isEmpty) continue;
      try {
        final json = jsonDecode(line) as Map<String, Object?>;
        // Without a clock: the monotonic counter gives the intervals, the system time can jump.
        final mono = json['mono'];
        if (day.withoutTime && mono is int) {
          firstMono ??= mono;
          firstTime ??= json['t'] as int? ?? 0;
          json['t'] = firstTime + mono - firstMono;
        }
        telegrams.add(Telegram.fromJson(json));
      } on Object {
        // Skip a truncated or foreign line (app quit, older format) instead of making
        // the whole day unreadable.
      }
    }
    telegrams.sort((a, b) => a.time.compareTo(b.time));
    return Recording(
      id: day.withoutTime ? 'history-${day.path.split('/').last}' : 'history-${_name(day.date)}',
      name: name,
      started: telegrams.isEmpty ? day.date : telegrams.first.time,
      ended: telegrams.isEmpty ? day.date : telegrams.last.time,
      telegrams: telegrams,
    );
  }

  /// Delete only on this device: the box's server maintains its history
  /// (retention); otherwise the list would come from the box and deletion would happen here.
  bool get canDelete => Addon.box == null;

  Future<void> deleteAll({String? installation}) async {
    if (!canDelete) return;
    for (final d in await days(installation: installation)) {
      await _storageOf(installation).delete(d.path);
    }
    for (final f in await _storageOf(installation).list(_dir)) {
      if (_aliveFile.hasMatch(f.name)) await _storageOf(installation).delete('$_dir/${f.name}');
    }
    notifyListeners();
  }

  Future<void> delete(HistoryDay day) async {
    if (!canDelete) return;
    await _storageOf(day.installation).delete(day.path);
    // Its signs of life go too: a deleted day was not recorded, as far as the analyses know.
    if (!day.withoutTime) await _storageOf(day.installation).delete(_aliveOf(day));
    notifyListeners();
  }

  /// Day of the last [_prune], as a file name.
  String? _prunedOn;

  /// Removes days outside the retention period. Switched off, everything goes,
  /// but only with [clearWhenOff], i.e. when the user turned it off just now.
  Future<void> _prune({bool clearWhenOff = false}) async {
    // Paused: the days remain until the tier fits again.
    if (serverManaged || paused) return;
    final today = DateTime.now();
    _prunedOn = _name(today);
    if (!enabled && !clearWhenOff) return;
    final cutoff = DateTime(today.year, today.month, today.day).subtract(Duration(days: retentionDays - 1));
    for (final d in await days()) {
      if (!enabled || d.date.isBefore(cutoff)) await _storage.delete(d.path);
    }
    for (final f in await _storage.list(_dir)) {
      final m = _aliveFile.firstMatch(f.name);
      if (m != null && (!enabled || DateTime.parse(m[1]!).isBefore(cutoff))) await _storage.delete('$_dir/${f.name}');
    }
  }
}
