import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:horizont/horizont.dart';

import '../catalog_store.dart';
import '../knx/demo_tunnel.dart';
import '../knx/telegram.dart';
import '../l10n/locale_controller.dart';
import '../model/cause_chain.dart';
import '../model/history_window.dart';
import '../model/plan.dart';
import '../model/scene_inspector.dart';
import '../model/telegram_log.dart';
import '../theme/app_icons.dart';
import '../theme/palette.dart';
import '../theme/tokens.dart';
import 'cause_chain_view.dart';
import 'cause_tools.dart';
import 'common.dart';
import 'figure_box.dart';
import 'group_address_picker.dart';

/// Scene inspector: per scene number of an address, which addresses reacted
/// with which value, how fast and how regularly, plus the teach-ins (DPT 18.001).
/// Without an [address] it lists the scene addresses of the project.
class SceneInspectorScreen extends StatefulWidget {
  const SceneInspectorScreen({super.key, required this.log, this.address, this.history = const StoreHistoryReader()});

  /// The capture; with [CauseRange.capture] the page follows it live.
  final TelegramLog log;
  final int? address;
  final HistoryReader history;

  @override
  State<SceneInspectorScreen> createState() => _SceneInspectorScreenState();
}

class _SceneInspectorScreenState extends State<SceneInspectorScreen> with CauseRangeScan {
  late int? _address = widget.address;

  /// Calls from the history period; `null` while none was read.
  List<SceneCall>? _historyCalls;

  /// Rebuilds the page once the latest call of the capture is complete.
  Timer? _settle;

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  /// Now, in the time of the telegrams (the demo house runs on its own clock).
  DateTime get _now => DemoTunnel.active ? DemoTunnel.clock() : widget.log.clock;

  /// The recalls of the capture whose answers are all in: a call younger than
  /// [CauseChain.window] is left out until its window has passed, otherwise
  /// every new call would look incomplete for up to two seconds.
  List<SceneCall> _completed(List<SceneCall> calls) {
    final now = _now;
    Duration? wait;
    final done = <SceneCall>[];
    for (final c in calls) {
      final left = c.telegram.time.add(CauseChain.window).difference(now);
      if (c.learn || left <= Duration.zero) {
        done.add(c);
      } else if (wait == null || left > wait) {
        wait = left;
      }
    }
    if (wait != null && _settle == null) {
      _settle = Timer(wait + const Duration(milliseconds: 50), () {
        _settle = null;
        if (mounted) setState(() {});
      });
    }
    return done;
  }

  Future<void> _scan() async {
    final address = _address;
    if (address == null || !range.fromHistory) return;
    final catalog = CatalogStore.instance.catalog;
    final parts = await scanRange(
      history: widget.history,
      capture: widget.log.log,
      perChunk: (chunk) => SceneInspector.calls(address, chunk, catalog),
    );
    if (parts != null && mounted) setState(() => _historyCalls = [for (final p in parts) ...p]);
  }

  void _setRange(CauseRange r) {
    setState(() {
      range = r;
      _historyCalls = null;
      if (!r.fromHistory) stopScan();
    });
    unawaited(_scan());
  }

  void _setAddress(int? a) {
    setState(() {
      _address = a;
      _historyCalls = null;
    });
    unawaited(_scan());
  }

  Future<void> _pick() async {
    final picked = await pickGroupAddresses(
      context,
      title: s.sceneInspTitle,
      initial: [?_address],
      suggested: _sceneAddresses(),
      max: 1,
    );
    if (picked != null && picked.isNotEmpty && mounted) _setAddress(picked.first);
  }

  static List<int> _sceneAddresses() => [
    for (final g in CatalogStore.instance.catalog.groups.values)
      if (CauseChain.isScene(g)) g.address,
  ]..sort();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(s.sceneInspTitle),
      actions: [InfoAction(title: s.sceneInspTitle, text: s.sceneInspExplain)],
    ),
    body: ListenableBuilder(
      listenable: Listenable.merge([Plan.instance, widget.log]),
      builder: (context, _) {
        if (!Plan.instance.allows(Feature.causeChain)) return const CauseLockedView();
        final address = _address;
        if (address == null) return _addressList(context);
        final calls = range.fromHistory
            ? _historyCalls ?? const <SceneCall>[]
            : _completed(SceneInspector.calls(address, widget.log.log, CatalogStore.instance.catalog));
        final profiles = SceneInspector.profiles(calls);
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
            if (!scanning && !scanFailed) ...[
              if (profiles.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Gap.bottom),
                  child: HorizontEmptyHint(
                    icon: AppIcons.scene,
                    text: s.sceneInspEmpty,
                    detail: range == CauseRange.week ? s.sceneInspEmptyDetailWeek : s.sceneInspEmptyDetail,
                  ),
                )
              else ...[
                if (profiles.any((p) => p.byTime))
                  Padding(
                    padding: const EdgeInsets.only(top: Gap.inner),
                    child: HorizontNotice(HorizontStatus.info, child: Text(s.sceneInspByTime)),
                  ),
                for (final p in profiles)
                  Padding(
                    padding: const EdgeInsets.only(top: Gap.section),
                    child: _SceneCard(profile: p),
                  ),
              ],
            ],
          ],
        );
      },
    ),
  );

  /// Start without an address: the scene addresses of the project with their
  /// calls in the capture, or the way to choose one.
  Widget _addressList(BuildContext context) {
    final addresses = _sceneAddresses();
    if (addresses.isEmpty) {
      return HorizontEmptyHint(
        icon: AppIcons.scene,
        text: s.sceneInspNoScenes,
        detail: s.sceneInspNoScenesDetail,
        action: (label: s.causePickAddress, onPressed: _pick),
      );
    }
    // Recalls only: a teach-in (18.001, bit 7) stores the state and is no call,
    // as in the scene card.
    final catalog = CatalogStore.instance.catalog;
    final candidates = addresses.toSet();
    final calls = <int, int>{};
    for (final t in widget.log.log) {
      if (t.type != TelegramType.write || !candidates.contains(t.destination)) continue;
      if (SceneInspector.decode(t, catalog[t.destination]?.dpt).learn) continue;
      calls[t.destination] = (calls[t.destination] ?? 0) + 1;
    }
    // The scenes that were used come first: they are what there is to inspect.
    addresses.sort((a, b) => (calls[b] ?? 0).compareTo(calls[a] ?? 0));
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: context.hz.textMuted);
    return CauseColumn(
      children: [
        SectionHead(
          s.sceneInspAddresses,
          count: addresses.length,
          trailing: TextButton(onPressed: _pick, child: Text(s.causePickAddress)),
        ),
        RowCard(
          children: [
            for (final a in addresses)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(catalog[a]?.name ?? formatGroup(a)),
                subtitle: Text.rich(
                  TextSpan(
                    children: [
                      // The address in mono like in the other lists, the count in the text font.
                      TextSpan(text: formatGroup(a), style: context.mono(muted)),
                      TextSpan(text: ' · ${s.sceneInspCaptureCalls(calls[a] ?? 0)}'),
                    ],
                  ),
                  style: muted,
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

/// One scene: number, calls and callers, the verdict, then the reactions.
class _SceneCard extends StatelessWidget {
  const _SceneCard({required this.profile});

  final SceneProfile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final p = profile;
    final store = CatalogStore.instance;
    final title = p.scene == null ? store.value(p.sample.telegram) : s.sceneInspScene(p.scene!);
    final meta = theme.textTheme.bodySmall?.copyWith(color: hz.textMuted);
    final callers = p.callers.take(2).map(CauseChainView.deviceName).join(', ');
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HzSpace.s12,
            children: [
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
              if (p.calls.isNotEmpty)
                Text(s.sceneInspCalls(p.calls.length), style: context.figures(theme.textTheme.bodyMedium)),
            ],
          ),
          const SizedBox(height: HzSpace.s2),
          Text('${s.sceneInspFrom(callers)} · ${s.causeLast(causeWhen(p.last))}', style: meta),
          if (p.learns.isNotEmpty) ...[
            const SizedBox(height: HzSpace.s8),
            Row(
              spacing: HzSpace.s8,
              children: [
                Icon(AppIcons.save, size: HzIconSize.inline, color: hz.textMuted),
                Expanded(
                  child: Text(
                    [
                      s.sceneInspLearned(p.learns.length, causeWhen(p.learns.last.telegram.time)),
                      if (p.learnedAt != null) s.sceneInspSinceLearn,
                    ].join(' · '),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ],
          if (p.calls.isNotEmpty) ...[
            const SizedBox(height: HzSpace.s12),
            _Verdict(profile: p),
            if (p.reactions.isNotEmpty) ...[
              const SizedBox(height: HzSpace.s8),
              const Divider(height: Lines.hairline),
              for (final (i, r) in p.reactions.indexed) ...[
                if (i > 0) const Divider(height: Lines.hairline),
                _ReactionRow(reaction: r, profile: p),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

/// One line on how the scene behaves: steady, unsteady or without any reaction.
class _Verdict extends StatelessWidget {
  const _Verdict({required this.profile});

  final SceneProfile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final p = profile;
    final (status, text) = p.reactions.isEmpty
        ? (HorizontStatus.warning, s.sceneInspNoReaction(formatMs(CauseChain.window)))
        : p.steady
        ? (HorizontStatus.positive, s.sceneInspSteady(formatMs(p.settled!)))
        : (HorizontStatus.warning, s.sceneInspUnsteady);
    final color = status == HorizontStatus.positive ? hz.positive : hz.warning;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HzSpace.s8,
      children: [
        // The state with its glyph, not only in colour.
        Icon(status.icon, size: HzIconSize.row, color: color),
        Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
      ],
    );
  }
}

/// An address that reacted: name, value(s) and device; on the right the
/// median offset and on how many calls.
class _ReactionRow extends StatelessWidget {
  const _ReactionRow({required this.reaction, required this.profile});

  final SceneReaction reaction;
  final SceneProfile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final r = reaction;
    final store = CatalogStore.instance;
    // Since the latest teach-in when recalls followed it: what the scene does now.
    final since = profile.learnedAt;
    final values = r.valuesSince(since);
    final calls = profile.comparedCalls;
    final count = r.countSince(since);
    final always = count == calls;
    final before = profile.changedByLearn(r);
    final meta = theme.textTheme.bodySmall?.copyWith(color: hz.textMuted);
    final warn = theme.textTheme.bodySmall?.copyWith(color: hz.warning);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: HzSpace.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HzSpace.s12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HzSpace.s2,
              children: [
                Text(store.catalog[r.address]?.name ?? formatGroup(r.address), style: theme.textTheme.bodyLarge),
                Text(
                  [
                    values.map(store.value).join(' / '),
                    formatGroup(r.address),
                    CauseChainView.deviceName(r.device),
                  ].join(' · '),
                  style: meta,
                ),
                if (before.isNotEmpty)
                  Row(
                    spacing: HzSpace.s4,
                    children: [
                      Icon(AppIcons.save, size: HzIconSize.inline, color: hz.textMuted),
                      Flexible(child: Text(s.sceneInspBeforeLearn(before.map(store.value).join(' / ')), style: meta)),
                    ],
                  ),
                if (!always || values.length > 1)
                  Row(
                    spacing: HzSpace.s4,
                    children: [
                      Icon(HorizontStatus.warning.icon, size: HzIconSize.inline, color: hz.warning),
                      Flexible(
                        child: Text(
                          [
                            if (!always) s.sceneInspSeenLabel(count, calls),
                            if (values.length > 1) s.sceneInspVaries,
                          ].join(' · '),
                          style: warn,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          // Median offset; how often it came is only said when it was not every time.
          Text(
            '+${formatMs(r.median)}',
            style: context.figures(theme.textTheme.bodyLarge).copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
