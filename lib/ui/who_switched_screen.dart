import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:horizont/horizont.dart';

import '../catalog_store.dart';
import '../knx/telegram.dart';
import '../l10n/locale_controller.dart';
import '../model/cause_chain.dart';
import '../model/commissioning.dart' show isStatusGroup;
import '../model/history_window.dart';
import '../model/plan.dart';
import '../model/telegram_log.dart';
import '../model/who_switched.dart';
import '../theme/app_icons.dart';
import '../theme/palette.dart';
import '../theme/tokens.dart';
import 'cause_chain_view.dart';
import 'cause_tools.dart';
import 'common.dart';
import 'figure_box.dart';
import 'group_address_picker.dart';

/// "Who switched?": every write to an address in a period, grouped by trigger
/// (device and the address it reacted to). Filters for the night and by value
/// answer "who switches the light on at night?".
class WhoSwitchedScreen extends StatefulWidget {
  const WhoSwitchedScreen({super.key, required this.log, this.address, this.history = const StoreHistoryReader()});

  /// The capture; with [CauseRange.capture] the page follows it live.
  final TelegramLog log;
  final int? address;
  final HistoryReader history;

  @override
  State<WhoSwitchedScreen> createState() => _WhoSwitchedScreenState();
}

class _WhoSwitchedScreenState extends State<WhoSwitchedScreen> with CauseRangeScan {
  late int? _address = widget.address;
  List<SwitchEvent>? _historyEvents;
  bool _night = false;

  /// Raw value to keep; `null` = all.
  String? _value;

  Future<void> _scan() async {
    final address = _address;
    if (address == null || !range.fromHistory) return;
    final catalog = CatalogStore.instance.catalog;
    final parts = await scanRange(
      history: widget.history,
      capture: widget.log.log,
      perChunk: (chunk) => WhoSwitched.events(address, chunk, catalog),
    );
    if (parts != null && mounted) setState(() => _historyEvents = [for (final p in parts) ...p]);
  }

  void _setRange(CauseRange r) {
    setState(() {
      range = r;
      _historyEvents = null;
      if (!r.fromHistory) stopScan();
    });
    unawaited(_scan());
  }

  void _setAddress(int a) {
    setState(() {
      _address = a;
      _historyEvents = null;
      _value = null;
    });
    unawaited(_scan());
  }

  Future<void> _pick() async {
    final picked = await pickGroupAddresses(
      context,
      title: s.whoSwTitle,
      initial: [?_address],
      suggested: _recent(),
      max: 1,
    );
    if (picked != null && picked.isNotEmpty && mounted) _setAddress(picked.first);
  }

  /// Addresses written to last in the capture, newest first: the likely question.
  List<int> _recent({int count = 6}) {
    final found = <int>[];
    final log = widget.log.log;
    for (var i = log.length - 1; i >= 0 && found.length < count; i--) {
      final t = log[i];
      if (t.type != TelegramType.write || t.outgoing || found.contains(t.destination)) continue;
      // Status feedback follows a switch; the question is about the command.
      // Measured values (temperature, wind, power) are sent, not switched.
      final store = CatalogStore.instance;
      final info = store.catalog[t.destination];
      if (info != null && isStatusGroup(info)) {
        continue;
      }
      if (CauseChain.isMeasurement(store.dptFor(t))) {
        continue;
      }
      found.add(t.destination);
    }
    return found;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(s.whoSwTitle),
      actions: [InfoAction(title: s.whoSwTitle, text: s.whoSwExplain)],
    ),
    body: ListenableBuilder(
      listenable: Listenable.merge([Plan.instance, widget.log]),
      builder: (context, _) {
        if (!Plan.instance.allows(Feature.causeChain)) return const CauseLockedView();
        final address = _address;
        if (address == null) return _start(context);
        final all = range.fromHistory
            ? _historyEvents ?? const <SwitchEvent>[]
            : WhoSwitched.events(address, widget.log.log, CatalogStore.instance.catalog);
        return CauseColumn(
          children: [
            CauseAddressHeader(address: address, onChange: _pick),
            const SizedBox(height: Gap.inner),
            CauseRangeChips(value: range, onChanged: _setRange, available: historyBelongsTo(widget.log)),
            CauseScanStatus(
              scanning: scanning,
              done: scanDone,
              total: scanTotal,
              failed: scanFailed,
              noHistory: noHistory,
              onRetry: () => unawaited(_scan()),
            ),
            if (!scanning && !scanFailed) ..._results(context, all),
          ],
        );
      },
    ),
  );

  List<Widget> _results(BuildContext context, List<SwitchEvent> all) {
    if (all.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: Gap.bottom),
          child: HorizontEmptyHint(
            icon: AppIcons.whoSwitched,
            text: s.whoSwEmpty,
            // There is no longer period than the week to recommend.
            detail: range == CauseRange.week ? s.whoSwEmptyDetailWeek : s.whoSwEmptyDetail,
          ),
        ),
      ];
    }
    // Values as they occur; a filter per value only while it stays a short row.
    final values = <String, Telegram>{};
    for (final e in all) {
      values.putIfAbsent(e.valueKey, () => e.telegram);
    }
    final value = values.containsKey(_value) ? _value : null;
    final events = [
      for (final e in all)
        if ((!_night || WhoSwitched.atNight(e.telegram.time)) && (value == null || e.valueKey == value)) e,
    ];
    final triggers = WhoSwitched.group(events);
    final store = CatalogStore.instance;
    return [
      const SizedBox(height: Gap.inner),
      Wrap(
        spacing: HzSpace.s8,
        runSpacing: HzSpace.s8,
        children: [
          FilterChip(
            avatar: const Icon(AppIcons.night, size: HzIconSize.inline),
            label: Text('${s.whoSwNight}, ${s.whoSwNightHint}'),
            selected: _night,
            showCheckmark: false,
            onSelected: (on) => setState(() => _night = on),
          ),
          // One chip per value while it stays a short row; tapping the chosen one again shows all.
          if (values.length > 1 && values.length <= 6)
            for (final MapEntry(:key, value: t) in values.entries)
              FilterChip(
                label: Text(store.value(t)),
                showCheckmark: false,
                selected: value == key,
                onSelected: (on) => setState(() => _value = on ? key : null),
              ),
        ],
      ),
      if (events.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: Gap.bottom),
          child: HorizontEmptyHint(
            icon: AppIcons.whoSwitched,
            text: s.whoSwEmptyFiltered,
            action: (
              label: s.whoSwResetFilter,
              onPressed: () => setState(() {
                _night = false;
                _value = null;
              }),
            ),
          ),
        )
      else ...[
        const SizedBox(height: Gap.section),
        FigureBox(
          figures: [
            (label: s.whoSwEvents, value: '${events.length}', status: null),
            (
              label: s.whoSwAtNight,
              value: '${events.where((e) => WhoSwitched.atNight(e.telegram.time)).length}',
              status: null,
            ),
          ],
        ),
        SectionHead(s.whoSwTriggers, count: triggers.length),
        for (final (i, trigger) in triggers.indexed)
          // Keyed by trigger (the outermost widget of the row, so the list matches
          // it): filtering reorders the cards, and "show all" must stay with its
          // trigger instead of moving to whichever lands in its place.
          Padding(
            key: ValueKey((trigger.device, trigger.causeAddress)),
            padding: EdgeInsets.only(top: i == 0 ? 0 : Gap.item),
            child: _TriggerCard(trigger: trigger),
          ),
      ],
    ];
  }

  /// Without an address: what the page answers, the way to choose one and the
  /// addresses written to last.
  Widget _start(BuildContext context) {
    final recent = _recent();
    final theme = Theme.of(context);
    final hz = context.hz;
    final hint = HorizontEmptyHint(
      icon: AppIcons.whoSwitched,
      text: s.whoSwIntro,
      detail: s.whoSwIntroDetail,
      action: (label: s.causePickAddress, onPressed: _pick),
    );
    if (recent.isEmpty) return hint;
    return CauseColumn(
      children: [
        hint,
        SectionHead(s.whoSwRecent, count: recent.length),
        RowCard(
          children: [
            for (final a in recent)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(CatalogStore.instance.catalog[a]?.name ?? formatGroup(a)),
                subtitle: Text(
                  formatGroup(a),
                  style: context.mono(theme.textTheme.bodySmall?.copyWith(color: hz.textMuted)),
                ),
                trailing: const Icon(AppIcons.next),
                onTap: () => _setAddress(a),
              ),
          ],
        ),
      ],
    );
  }
}

/// One trigger: device, the address it reacted to, how often and when; below
/// the latest events, the rest behind "Show all".
class _TriggerCard extends StatefulWidget {
  const _TriggerCard({required this.trigger});

  final SwitchTrigger trigger;

  @override
  State<_TriggerCard> createState() => _TriggerCardState();
}

class _TriggerCardState extends State<_TriggerCard> {
  static const _shown = 5;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final t = widget.trigger;
    final store = CatalogStore.instance;
    final cause = t.causeAddress;
    final rows = _all ? t.events : t.events.take(_shown).toList();
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HzSpace.s12,
            children: [
              // The question is "who": the trigger goes on top, the device that sent afterwards below.
              Expanded(
                child: Text(
                  cause == null ? CauseChainView.deviceName(t.device) : causeAddressName(cause),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Text(s.whoSwCount(t.events.length), style: context.figures(theme.textTheme.bodyMedium)),
            ],
          ),
          const SizedBox(height: HzSpace.s2),
          Text(
            cause == null ? s.whoSwOwn : s.whoSwVia(CauseChainView.deviceName(t.device)),
            style: theme.textTheme.bodyMedium?.copyWith(color: cause == null ? hz.textMuted : null),
          ),
          const SizedBox(height: HzSpace.s8),
          for (final e in rows) ...[
            const Divider(height: Lines.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: HzSpace.s8),
              child: Row(
                spacing: HzSpace.s12,
                children: [
                  Expanded(child: Text(causeWhen(e.telegram.time), style: context.figures(theme.textTheme.bodyMedium))),
                  Text(
                    store.value(e.telegram),
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
          if (!_all && t.events.length > _shown)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() => _all = true),
                child: Text(s.whoSwShowAll(t.events.length)),
              ),
            ),
        ],
      ),
    );
  }
}
