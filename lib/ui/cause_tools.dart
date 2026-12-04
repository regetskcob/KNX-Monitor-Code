import 'package:material_ui/material_ui.dart';
import 'package:horizont/horizont.dart';

import '../catalog_store.dart';
import '../knx/telegram.dart';
import '../l10n/locale_controller.dart';
import '../model/history_window.dart';
import '../model/plan.dart';
import '../theme/app_icons.dart';
import '../theme/palette.dart';
import '../theme/tokens.dart';
import 'plan_screen.dart';
import 'telegram_row.dart' show formatDate, formatTime;

/// Shared parts of the cause chain tools (scene inspector, "Who switched?",
/// response times): period choice, history scan, locked state, address header.

/// Time of an event: only the time today, "yesterday 23:40", otherwise with the
/// date. [exact] adds seconds and milliseconds (one telegram in the cause chain).
String causeWhen(DateTime t, {DateTime? now, bool exact = false}) {
  final today = now ?? DateTime.now();
  final time = formatTime(t, seconds: exact);
  if (DateUtils.isSameDay(t, today)) return time;
  if (DateUtils.isSameDay(t, DateUtils.addDaysToDate(today, -1))) return s.causeYesterday(time);
  return '${formatDate(t)} $time';
}

/// Group address with its name: "Szene Abend · 0/0/1".
String causeAddressName(int address) {
  final name = CatalogStore.instance.catalog[address]?.name;
  return name == null ? formatGroup(address) : '$name · ${formatGroup(address)}';
}

/// Period choice: capture, 24 hours, 7 days. The history periods carry a lock
/// without the long-term history (Plus) and open the paywall instead. Without
/// [available] (demo house, recording: [historyBelongsTo]) there is only the
/// capture and no choice.
class CauseRangeChips extends StatelessWidget {
  const CauseRangeChips({super.key, required this.value, required this.onChanged, required this.available});

  final CauseRange value;
  final ValueChanged<CauseRange> onChanged;

  /// Whether the long-term history belongs to the log the tool looks at.
  final bool available;

  static String label(CauseRange r) => switch (r) {
    CauseRange.capture => s.causeRangeCapture,
    CauseRange.day => s.causeRangeDay,
    CauseRange.week => s.causeRangeWeek,
  };

  @override
  Widget build(BuildContext context) => !available
      ? const SizedBox.shrink()
      : ListenableBuilder(
          listenable: Plan.instance,
          builder: (context, _) {
            final history = Plan.instance.allows(Feature.longHistory);
            return Semantics(
              label: s.causeRangeLabel,
              container: true,
              // Chips instead of a segmented bar: they wrap on the phone instead of being cut off.
              child: Wrap(
                spacing: HzSpace.s8,
                runSpacing: HzSpace.s8,
                children: [
                  for (final r in CauseRange.values)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(r.fromHistory ? lockedLabel(label(r), Feature.longHistory) : label(r)),
                      avatar: r.fromHistory && !history ? const Icon(AppIcons.locked, size: HzIconSize.inline) : null,
                      selected: value == r,
                      onSelected: (_) async {
                        if (r.fromHistory && !await unlock(context, Feature.longHistory)) return;
                        if (r != value) onChanged(r);
                      },
                    ),
                ],
              ),
            );
          },
        );
}

/// Reads a history period chunk by chunk and keeps the state of the reading
/// (progress, no history, failure) for [CauseScanStatus]. A newer scan or
/// leaving the page cancels the running one.
mixin CauseRangeScan<W extends StatefulWidget> on State<W> {
  CauseRange range = CauseRange.capture;

  /// Reading the history right now.
  bool scanning = false;
  int scanDone = 0;
  int scanTotal = 0;

  /// The history could not be read.
  bool scanFailed = false;

  /// The period has no history days: only the capture was looked at.
  bool noHistory = false;

  int _generation = 0;

  /// Runs [perChunk] over every chunk of [range] and returns the results in
  /// order, or `null` when cancelled or failed. Must not be called from initState.
  Future<List<R>?> scanRange<R>({
    required HistoryReader history,
    required List<Telegram> capture,
    required R Function(List<Telegram> chunk) perChunk,
  }) async {
    final generation = ++_generation;
    bool stale() => !mounted || generation != _generation;
    setState(() {
      scanning = true;
      scanFailed = false;
      noHistory = false;
      scanDone = 0;
      scanTotal = 0;
    });
    final parts = <R>[];
    try {
      final result = await walkRange(
        range: range,
        capture: capture,
        history: history,
        visit: (chunk) => parts.add(perChunk(chunk)),
        progress: (done, total) {
          if (!stale()) {
            setState(() {
              scanDone = done;
              scanTotal = total;
            });
          }
        },
        cancelled: stale,
      );
      if (result.cancelled || stale()) return null;
      setState(() {
        scanning = false;
        noHistory = result.days == 0;
      });
      return parts;
    } on Object catch (e) {
      debugPrint('Cause chain: history not readable: $e');
      if (!stale()) {
        setState(() {
          scanning = false;
          scanFailed = true;
        });
      }
      return null;
    }
  }

  /// Back to the capture: a running scan no longer counts.
  void stopScan() {
    _generation++;
    scanning = false;
    scanFailed = false;
    noHistory = false;
  }
}

/// Progress, "no history" and failure of a [CauseRangeScan], below the period choice.
class CauseScanStatus extends StatelessWidget {
  const CauseScanStatus({
    super.key,
    required this.scanning,
    required this.done,
    required this.total,
    required this.failed,
    required this.noHistory,
    required this.onRetry,
  });

  final bool scanning;
  final int done;
  final int total;
  final bool failed;
  final bool noHistory;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    if (scanning) {
      return Padding(
        padding: const EdgeInsets.only(top: Gap.inner),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HzSpace.s8,
          children: [
            LinearProgressIndicator(
              value: total == 0 ? null : done / total,
              minHeight: HzSpace.s4,
              borderRadius: Radii.row,
              color: hz.accent,
              backgroundColor: hz.line,
            ),
            Text(
              s.causeReading((done + 1).clamp(1, total < 1 ? 1 : total), total < 1 ? 1 : total),
              style: theme.textTheme.bodySmall?.copyWith(color: hz.textMuted),
            ),
          ],
        ),
      );
    }
    if (failed) {
      return Padding(
        padding: const EdgeInsets.only(top: Gap.inner),
        child: HorizontNotice(
          HorizontStatus.critical,
          action: TextButton(onPressed: onRetry, child: Text(s.causeRetry)),
          child: Text(s.causeHistoryError),
        ),
      );
    }
    if (noHistory) {
      return Padding(
        padding: const EdgeInsets.only(top: Gap.inner),
        child: HorizontNotice(HorizontStatus.info, child: Text('${s.causeNoHistory} ${s.causeNoHistoryDetail}')),
      );
    }
    return const SizedBox.shrink();
  }
}

/// A cause chain tool without Plus: what it does and the way to unlock it.
class CauseLockedView extends StatelessWidget {
  const CauseLockedView({super.key});

  @override
  Widget build(BuildContext context) => HorizontEmptyHint(
    icon: AppIcons.locked,
    text: s.causeLockedText,
    detail: s.causeLockedDetail,
    action: (label: s.causeUnlock, onPressed: () => unlock(context, Feature.causeChain)),
  );
}

/// The address a tool looks at: name large, address and data type below, a
/// quiet button to choose another one.
class CauseAddressHeader extends StatelessWidget {
  const CauseAddressHeader({super.key, required this.address, required this.onChange});

  final int address;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final store = CatalogStore.instance;
    final info = store.catalog[address];
    final dpt = store.dptOf(address);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HzSpace.s12,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HzSpace.s2,
            children: [
              Text(info?.name ?? formatGroup(address), style: theme.textTheme.titleMedium),
              Text(
                [
                  formatGroup(address),
                  if (dpt != null) 'DPT ${dpt.main}.${dpt.sub.toString().padLeft(3, '0')}',
                ].join(' · '),
                style: context.mono(theme.textTheme.bodySmall?.copyWith(color: hz.textMuted)),
              ),
            ],
          ),
        ),
        TextButton(onPressed: onChange, child: Text(s.causeOtherAddress)),
      ],
    );
  }
}

/// Page frame of the tools: a reading column, centred on wide windows.
class CauseColumn extends StatelessWidget {
  const CauseColumn({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Widths.reading),
      child: ListView(padding: Gap.page, children: children),
    ),
  );
}
