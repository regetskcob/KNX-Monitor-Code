import '../knx/demo_tunnel.dart';
import '../knx/telegram.dart';
import 'history_store.dart';
import 'telegram_log.dart';

/// How far back an analysis of the cause chain reaches.
enum CauseRange {
  /// The capture in memory (in Free the last hour).
  capture,

  /// The last 24 hours from the long-term history.
  day,

  /// The last seven days from the long-term history.
  week;

  /// Span counted back from now; `null` for the capture.
  Duration? get span => switch (this) {
    capture => null,
    day => const Duration(hours: 24),
    week => const Duration(days: 7),
  };

  bool get fromHistory => this != capture;
}

/// Reads the long-term history day by day (injectable for tests).
abstract interface class HistoryReader {
  Future<List<HistoryDay>> days();

  /// Telegrams of [day], sorted by time.
  Future<List<Telegram>> telegrams(HistoryDay day);

  /// When the bus was really recorded between [from] and [to] ([Coverage]).
  Future<Coverage> coverage(DateTime from, DateTime to);
}

/// The long-term history of the active installation (device, add-on or box).
class StoreHistoryReader implements HistoryReader {
  const StoreHistoryReader();

  @override
  Future<List<HistoryDay>> days() => HistoryStore.instance.days();

  @override
  Future<List<Telegram>> telegrams(HistoryDay day) async => (await HistoryStore.instance.open(day, name: '')).telegrams;

  @override
  Future<Coverage> coverage(DateTime from, DateTime to) => HistoryStore.instance.coverage(from, to);
}

/// No long-term history: for a log the history does not belong to.
class NoHistoryReader implements HistoryReader {
  const NoHistoryReader();

  @override
  Future<List<HistoryDay>> days() async => const [];

  @override
  Future<List<Telegram>> telegrams(HistoryDay day) async => const [];

  /// A recording or the demo house: when it was recorded is not known.
  @override
  Future<Coverage> coverage(DateTime from, DateTime to) async => Coverage.unknown;
}

/// Whether the long-term history of the active installation belongs to [log]:
/// only for the live capture, not for a recording (another time) or the demo
/// house (another catalog; the history is still the user's own installation).
bool historyBelongsTo(TelegramLog log) => log.live && !DemoTunnel.active;

/// What [walkRange] read.
typedef WalkResult = ({int days, bool cancelled});

/// Walks the telegrams of [range] in chunks of one day, so a week of history
/// never has to be in memory at once; each chunk is sorted by time. Capture
/// telegrams newer than the last one in the history (not yet written) follow as
/// a last chunk, so the analysis reaches up to now. For [CauseRange.capture]
/// there is a single chunk: [capture].
///
/// A chain that spans midnight loses its context at the day boundary; that is
/// a few seconds per day and accepted for the memory it saves.
Future<WalkResult> walkRange({
  required CauseRange range,
  required List<Telegram> capture,
  required HistoryReader history,
  required void Function(List<Telegram> chunk) visit,
  DateTime? now,
  void Function(int done, int total)? progress,
  bool Function()? cancelled,
}) async {
  final span = range.span;
  if (span == null) {
    visit(capture);
    return (days: 0, cancelled: false);
  }
  final from = (now ?? DateTime.now()).subtract(span);
  final firstDay = DateTime(from.year, from.month, from.day);
  final days = [
    for (final d in await history.days())
      if (!d.withoutTime && !d.date.isBefore(firstDay)) d,
  ]..sort((a, b) => a.date.compareTo(b.date));
  DateTime? latest;
  for (final (i, day) in days.indexed) {
    progress?.call(i, days.length);
    final telegrams = await history.telegrams(day);
    if (cancelled?.call() ?? false) return (days: i, cancelled: true);
    final chunk = [
      for (final t in telegrams)
        if (!t.time.isBefore(from)) t,
    ];
    if (chunk.isNotEmpty && (latest == null || chunk.last.time.isAfter(latest))) latest = chunk.last.time;
    visit(chunk);
  }
  progress?.call(days.length, days.length);
  final rest = [
    for (final t in capture)
      if (!t.time.isBefore(from) && (latest == null || t.time.isAfter(latest))) t,
  ];
  if (rest.isNotEmpty) visit(rest);
  return (days: days.length, cancelled: false);
}
