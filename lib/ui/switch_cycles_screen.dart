import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:horizont/horizont.dart';

import '../catalog_store.dart';
import '../knx/telegram.dart' show formatIndividual;
import '../l10n/locale_controller.dart';
import '../model/availability.dart' show formatDuration;
import '../model/device_art.dart';
import '../model/history_window.dart';
import '../model/switch_cycles.dart';
import '../model/telegram_log.dart';
import '../theme/app_icons.dart';
import '../theme/palette.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'figure_box.dart';
import 'telegram_row.dart' show formatDate, formatTime;

/// Switching cycles per relay channel: how often each channel of a switch
/// actuator switched in the available history, the average per day, the
/// projection per year and how long an assumed relay life lasts at that rate.
/// Like the load values it gets no tunnel: the view only reads telegrams.
class SwitchCyclesScreen extends StatefulWidget {
  const SwitchCyclesScreen({super.key, required this.log, this.device, this.history = const StoreHistoryReader()});

  final TelegramLog log;

  /// Only the channels of this actuator (from its device sheet); `null` = all.
  final int? device;

  /// Long-term history; tests inject their own.
  final HistoryReader history;

  @override
  State<SwitchCyclesScreen> createState() => _SwitchCyclesScreenState();
}

class _SwitchCyclesScreenState extends State<SwitchCyclesScreen> {
  CycleCount? _count;
  List<CycleSource>? _sources;
  ({int done, int total})? _progress;
  bool _disposed = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _load() async {
    try {
      // The manufacturer artwork knows the object layout of some actuators.
      await DeviceArtCatalog.instance.load();
      if (!mounted) return;
      final sources = cycleSourcesOfProject(device: widget.device);
      setState(() => _sources = sources);
      if (sources.isEmpty) return;
      final count = await countCycles(
        sources: sources,
        capture: List.of(widget.log.log),
        // The demo house and a recording only count their own telegrams: the
        // history belongs to the live installation.
        history: historyBelongsTo(widget.log) ? widget.history : const NoHistoryReader(),
        progress: (done, total) {
          if (mounted) setState(() => _progress = (done: done, total: total));
        },
        cancelled: () => _disposed,
      );
      if (mounted && count != null) setState(() => _count = count);
    } on Object catch (e) {
      debugPrint('Switching cycles: not counted: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Counts again from the start after a failed read (e.g. the box was briefly unreachable).
  void _retry() {
    setState(() {
      _failed = false;
      _sources = null;
      _count = null;
      _progress = null;
    });
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.device == null ? null : CatalogStore.instance.device(widget.device!);
    return Scaffold(
      appBar: AppBar(
        title: Text(device == null ? s.scTitle : '${s.scTitle} · ${device.name}'),
        actions: [InfoAction(title: s.scTitle, text: cycleExplanation())],
      ),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    if (_failed) {
      return Center(
        child: HorizontEmptyHint(
          icon: AppIcons.cycle,
          text: s.causeHistoryError,
          status: HorizontStatus.critical,
          action: (label: s.causeRetry, onPressed: _retry),
        ),
      );
    }
    final sources = _sources;
    if (sources == null) return LoadingHint(text: s.commonLoading);
    if (sources.isEmpty) {
      return Center(
        child: HorizontEmptyHint(icon: AppIcons.cycle, text: s.scNone, detail: s.scNoneDetail),
      );
    }
    final count = _count;
    if (count == null) {
      final p = _progress;
      return LoadingHint(text: p == null || p.total == 0 ? s.commonLoading : s.scReading(p.done, p.total));
    }
    return _CycleList(count: count);
  }
}

/// Explanation for the info button: what is counted, the hint rules and the
/// assumed relay life.
String cycleExplanation() => [
  s.scExplain(CycleRules.historyDays, CycleRules.gap.inHours),
  s.scRulesExplain(
    CycleRules.burstCount,
    CycleRules.burstWindow.inMinutes,
    CycleRules.lifeWarnYears,
    CycleRules.minObserved.inHours,
  ),
  s.scAssumption(formatInt(CycleRules.relayLife)),
].join('\n\n');

/// "Küche Decke" or, without a title, the device and "Channel A".
String cycleChannelName(CycleSource source) {
  if (source.title case final title? when title.isNotEmpty) return title;
  final device = CatalogStore.instance.device(source.device)?.name ?? formatIndividual(source.device);
  return source.label.isEmpty ? device : '$device ${s.scChannel(source.label)}';
}

/// Number with one decimal below ten, whole above.
String formatRate(double v) => v < 10 ? localizeDecimal(v.toStringAsFixed(1)) : formatInt(v.round());

/// Text of a hint, always with the numbers behind it and phrased as "probably".
String cycleHintText(ChannelCycles c) => switch (c.hint) {
  CycleHintKind.flapping => s.scHintFlapping(
    c.burst!.count,
    CycleRules.burstWindow.inMinutes,
    '${formatDate(c.burst!.at)} ${formatTime(c.burst!.at, seconds: false)}',
  ),
  CycleHintKind.heavy => s.scHintHeavy(formatRate(c.perDay!), formatRate(c.lifeYears!)),
  null => '',
};

/// Observed time: hours and minutes below a day, otherwise days with one decimal.
String formatObserved(Duration d) => d < const Duration(days: 1)
    ? formatDuration(d)
    : s.scObservedDays(localizeDecimal((d.inMinutes / Duration.minutesPerDay).toStringAsFixed(1)));

class _CycleList extends StatelessWidget {
  const _CycleList({required this.count});

  final CycleCount count;

  /// At most this many card columns.
  static const _maxColumns = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final channels = [...count.channels]..sort((a, b) => b.transitions.compareTo(a.transitions));
    final flagged = [
      for (final c in channels)
        if (c.hint != null) c,
    ];
    final rest = [
      for (final c in channels)
        if (c.hint == null) c,
    ];
    final total = channels.fold(0, (sum, c) => sum + c.transitions);
    final short = count.observed < CycleRules.minObserved;
    return LayoutBuilder(
      builder: (context, box) {
        final columns = RowColumns.columnsFor(
          context,
          box.maxWidth.clamp(0, Widths.wide) - 2 * Gap.gutter,
          _CycleRow.minWidth,
          max: _maxColumns,
          gap: Gap.section,
        );
        Widget list(List<ChannelCycles> items) => columns == 1
            ? RowCard(flat: true, children: [for (final c in items) _CycleRow(cycles: c)])
            : CardGrid(
                columns: columns,
                children: [
                  for (final c in items)
                    SectionCard(
                      fill: true,
                      padding: EdgeInsets.zero,
                      child: _CycleRow(cycles: c, card: true),
                    ),
                ],
              );
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: columns > 1 ? Widths.wide : Widths.reading),
            child: ListView(
              padding: Gap.page,
              children: [
                FigureBox(
                  figures: [
                    (label: s.scTotal, value: formatInt(total), status: null),
                    (label: s.scChannels, value: formatInt(channels.length), status: null),
                    (
                      label: s.scConspicuous,
                      value: formatInt(flagged.length),
                      status: flagged.isEmpty ? HorizontStatus.positive : HorizontStatus.warning,
                    ),
                  ],
                ),
                if (count.from case final from?) ...[
                  const SizedBox(height: Gap.item),
                  Text(
                    s.scObserved(formatObserved(count.observed), formatDate(from), formatDate(count.to ?? from)),
                    style: theme.textTheme.bodySmall?.copyWith(color: hz.textMuted),
                  ),
                ],
                if (count.unreadable > 0) ...[
                  const SizedBox(height: Gap.section),
                  HorizontNotice(HorizontStatus.warning, child: Text(s.scUnreadableDays(count.unreadable))),
                ],
                if (short) ...[
                  const SizedBox(height: Gap.section),
                  HorizontNotice(
                    HorizontStatus.info,
                    child: Text(s.scShortNotice(formatObserved(count.observed), CycleRules.minObserved.inHours)),
                  ),
                ],
                const SizedBox(height: Gap.item),
                // The assumption stays in sight, not only behind the info button; a reading line long.
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: Widths.reading),
                    child: Text(
                      s.scAssumption(formatInt(CycleRules.relayLife)),
                      style: theme.textTheme.bodySmall?.copyWith(color: hz.textFaint),
                    ),
                  ),
                ),
                if (flagged.isNotEmpty) ...[SectionHead(s.scConspicuous, count: flagged.length), list(flagged)],
                if (rest.isNotEmpty) ...[
                  SectionHead(flagged.isEmpty ? s.scAllChannels : s.scOtherChannels, count: rest.length),
                  list(rest),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CycleRow extends StatelessWidget {
  const _CycleRow({required this.cycles, this.card = false});

  final ChannelCycles cycles;

  /// Inside a card of the grid: padded all round.
  final bool card;

  /// Narrowest card: name and count on one line.
  static const minWidth = 340.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final c = cycles;
    final source = c.source;
    final device = CatalogStore.instance.device(source.device);
    final meta = [
      formatIndividual(source.device),
      if (source.title != null && source.title!.isNotEmpty) ...[
        ?device?.name,
        if (source.label.isNotEmpty) s.scChannel(source.label),
      ],
      source.fromStatus ? s.scFromStatus : s.scFromCommand,
    ].join(metaSeparator);
    final String rate;
    if (c.transitions == 0) {
      rate = s.scNoSwitching;
    } else if (c.perDay case final perDay?) {
      rate = s.scRate(formatRate(perDay), formatInt(c.perYear!.round()));
    } else {
      rate = s.scNoProjection;
    }
    final String? life = source.contact == ContactKind.electronic
        ? s.scElectronic
        : switch (c.lifeYears) {
            null => null,
            final years when years >= 100 => s.scLifeAbove(100),
            final years => s.scLife(formatRate(years)),
          };
    final faint = theme.textTheme.bodySmall?.copyWith(color: hz.textFaint);
    return Padding(
      padding: card ? const EdgeInsets.all(Gap.card) : const EdgeInsets.symmetric(vertical: HzSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(cycleChannelName(source), style: theme.textTheme.bodyLarge),
                      Text(meta, style: faint),
                    ],
                  ),
                ),
                const SizedBox(width: HzSpace.s12),
                Semantics(
                  label: s.scTotal,
                  child: Text(
                    formatInt(c.transitions),
                    style: context.figures(theme.textTheme.bodyLarge).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: HzSpace.s4),
          Text(rate, style: theme.textTheme.bodySmall?.copyWith(color: hz.textMuted)),
          if (life != null) Text(life, style: faint),
          if (c.hint != null) ...[
            const SizedBox(height: HzSpace.s8),
            HorizontNotice(HorizontStatus.warning, child: Text(cycleHintText(c))),
          ],
        ],
      ),
    );
  }
}
