import 'package:material_ui/material_ui.dart';
import 'package:horizont/horizont.dart';

import '../catalog_store.dart';
import '../knx/telegram.dart';
import '../l10n/locale_controller.dart';
import '../model/plan.dart';
import '../model/watch_rules.dart';
import '../platform/notify.dart';
import '../theme/app_icons.dart';
import '../theme/palette.dart';
import '../theme/tokens.dart';
import 'plan_screen.dart';

/// Watcher template "Neue Sender melden": one rule that alerts once per individual address that is
/// neither in the project nor known. Plus, like every watcher. [seenSenders]: senders heard since
/// connecting, offered as the known baseline (needed without a project).
Future<void> addSenderWatch(BuildContext context, {Set<int> Function()? seenSenders}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!await unlock(context, Feature.watcher) || !context.mounted) return;
  final rule = await showDialog<WatchRule>(
    context: context,
    builder: (_) => NewSenderWatchDialog(seen: seenSenders?.call() ?? const {}),
  );
  if (rule == null) return;
  await WatchRules.instance.add(rule);
  await requestNotificationPermission();
  messenger.showSnackBar(SnackBar(content: Text(s.watchAdded(rule.describe()))));
}

/// Marks [source] as a known sender (from an alert or the detail sheet) and says so.
Future<void> markSenderKnown(ScaffoldMessengerState messenger, HorizontColors colors, int source) async {
  await WatchRules.instance.markKnown([source]);
  messenger.showSnackBar(
    horizontMessageSnackBar(colors, s.usMarked(formatIndividual(source)), status: HorizontStatus.positive),
  );
}

/// Dialog of [addSenderWatch]: explanation, baseline, sound. Pops the new rule.
class NewSenderWatchDialog extends StatefulWidget {
  const NewSenderWatchDialog({super.key, required this.seen});

  /// Senders heard since connecting, own interfaces left out.
  final Set<int> seen;

  @override
  State<NewSenderWatchDialog> createState() => _NewSenderWatchDialogState();
}

class _NewSenderWatchDialogState extends State<NewSenderWatchDialog> {
  late final _devices = CatalogStore.instance.catalog.devices;
  late final bool _project = _devices.isNotEmpty;

  /// Senders not in the project: only these are worth taking over.
  late final Set<int> _learnable = {
    for (final a in widget.seen)
      if (!_devices.containsKey(a)) a,
  };

  /// Without a project the baseline is the only thing the watcher can know: on by default.
  late bool _learn = !_project;
  bool _sound = true;

  /// Without a project and without a baseline every device would alert once: nothing to create.
  bool get _complete => _project || (_learn && _learnable.isNotEmpty);

  void _save() {
    if (!_complete) return;
    Navigator.pop(
      context,
      WatchRule.newSenders(
        id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
        known: _learn ? _learnable : {},
        title: s.usTitle,
        sound: _sound,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: hz.textMuted);
    return AlertDialog(
      title: Text(s.usTemplate),
      content: SizedBox(
        width: Widths.form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.usExplain, style: muted),
              if (!_project) ...[
                const SizedBox(height: Gap.inner),
                HorizontNotice(HorizontStatus.info, icon: AppIcons.noProject, child: Text(s.usNoProject)),
              ],
              const SizedBox(height: Gap.inner),
              MergeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.usLearn),
                          Text(
                            s.usSeenCount(_learnable.length),
                            style: theme.textTheme.bodySmall?.copyWith(color: hz.textFaint),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(value: _learn, onChanged: (v) => setState(() => _learn = v)),
                  ],
                ),
              ),
              const SizedBox(height: Gap.item),
              MergeSemantics(
                child: Row(
                  children: [
                    Expanded(child: Text(s.watchSound)),
                    Switch.adaptive(value: _sound, onChanged: (v) => setState(() => _sound = v)),
                  ],
                ),
              ),
              if (!_complete) ...[
                const SizedBox(height: Gap.item),
                Text(s.usNeedsBaseline, style: theme.textTheme.bodySmall?.copyWith(color: hz.textMuted)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.commonCancel)),
        FilledButton(onPressed: _complete ? _save : null, child: Text(s.watchCreate)),
      ],
    );
  }
}

/// The senders marked as known for the new-sender watcher: remove single ones, take over the
/// senders heard since connecting. Project devices always count as known and are not listed.
class KnownSendersDialog extends StatelessWidget {
  const KnownSendersDialog({super.key, this.seenSenders});

  /// Senders heard since connecting; `null` outside the live monitor (no "take over").
  final Set<int> Function()? seenSenders;

  Future<void> _learn(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final colors = context.hz;
    final devices = CatalogStore.instance.catalog.devices;
    final added = await WatchRules.instance.markKnown([
      for (final a in seenSenders?.call() ?? const <int>{})
        if (!devices.containsKey(a)) a,
    ]);
    messenger.showSnackBar(
      horizontMessageSnackBar(
        colors,
        s.usLearned(added),
        status: added > 0 ? HorizontStatus.positive : HorizontStatus.info,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final data = context.hzTheme.data;
    return AlertDialog(
      title: Text(s.usKnown),
      content: SizedBox(
        width: Widths.form,
        child: ValueListenableBuilder(
          valueListenable: WatchRules.instance,
          builder: (context, _, _) {
            final known = (WatchRules.instance.senderRule?.known ?? const <int>{}).toList()..sort();
            if (known.isEmpty) {
              return Text(s.usKnownEmpty, style: theme.textTheme.bodyMedium?.copyWith(color: hz.textMuted));
            }
            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: Widths.form),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final a in known)
                    Row(
                      children: [
                        Expanded(child: Text(formatIndividual(a), style: data)),
                        IconButton(
                          tooltip: s.usKnownRemove(formatIndividual(a)),
                          onPressed: () => WatchRules.instance.forgetKnown(a),
                          icon: Icon(AppIcons.clear, color: hz.textMuted),
                        ),
                      ],
                    ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        if (seenSenders != null) TextButton(onPressed: () => _learn(context), child: Text(s.usLearnNow)),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).okButtonLabel),
        ),
      ],
    );
  }
}
