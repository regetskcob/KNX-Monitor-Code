import 'package:material_ui/material_ui.dart';
import 'package:horizont/horizont.dart';

import '../l10n/locale_controller.dart';
import '../model/acknowledgement.dart';
import '../model/annotation.dart';
import '../theme/app_icons.dart';
import '../theme/palette.dart';
import '../theme/tokens.dart';
import 'telegram_row.dart' show formatDate;

/// Asks why a hint is fine here. [hint] names the hint, [subject] what it is about (address and
/// name); both stand above the field so the user sees what they acknowledge. Returns the trimmed
/// reason, `null` when cancelled.
Future<String?> askAckReason(BuildContext context, {required String hint, String subject = '', String initial = ''}) =>
    showAdaptiveDialog<String>(
      context: context,
      builder: (context) => _AckDialog(hint: hint, subject: subject, initial: initial),
    );

/// Acknowledges [kind] on [group] or [device] in the installation's [AnnotationStore] after asking
/// for the reason. Returns whether it was stored.
Future<bool> acknowledgeHint(
  BuildContext context, {
  required HintKind kind,
  int? group,
  int? device,
  String? hint,
  String subject = '',
}) async {
  final reason = await askAckReason(context, hint: hint ?? kind.label, subject: subject);
  if (reason == null) return false;
  await AnnotationStore.instance.acknowledge(Acknowledgement.now(kind, group: group, device: device, reason: reason));
  return true;
}

/// Takes [ack] back and offers to undo it. [restore] puts it back (by default into the
/// installation's [AnnotationStore]).
Future<void> withdrawAck(
  BuildContext context,
  Acknowledgement ack, {
  Future<void> Function(Acknowledgement)? withdraw,
  Future<void> Function(Acknowledgement)? restore,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  await (withdraw ?? AnnotationStore.instance.withdraw)(ack);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(s.ackWithdrawn),
        action: SnackBarAction(
          label: s.commonUndo,
          onPressed: () => (restore ?? AnnotationStore.instance.acknowledge)(ack),
        ),
      ),
    );
}

class _AckDialog extends StatefulWidget {
  const _AckDialog({required this.hint, required this.subject, required this.initial});

  final String hint;
  final String subject;
  final String initial;

  @override
  State<_AckDialog> createState() => _AckDialogState();
}

class _AckDialogState extends State<_AckDialog> {
  late final _reason = TextEditingController(text: widget.initial);
  bool _tried = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _done() {
    final text = _reason.text.trim();
    if (text.isEmpty) {
      setState(() => _tried = true);
      return;
    }
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    return AlertDialog.adaptive(
      title: Text(s.ackDialogTitle),
      content: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: Gap.item),
              Text(widget.hint, style: theme.textTheme.bodyLarge),
              if (widget.subject.isNotEmpty)
                Text(widget.subject, style: context.mono(theme.textTheme.bodySmall).copyWith(color: hz.textMuted)),
              const SizedBox(height: Gap.inner),
              Text(s.ackDialogIntro, style: theme.textTheme.bodySmall?.copyWith(color: hz.textMuted)),
              const SizedBox(height: Gap.inner),
              TextField(
                controller: _reason,
                autofocus: true,
                style: context.hzTheme.field,
                maxLength: Acknowledgement.maxReason,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: s.ackReasonLabel,
                  hintText: s.ackReasonHint,
                  errorText: _tried && _reason.text.trim().isEmpty ? s.ackReasonRequired : null,
                ),
                onChanged: (_) {
                  if (_tried) setState(() {});
                },
                onSubmitted: (_) => _done(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        horizontDialogAction(context, label: s.commonCancel, onPressed: () => Navigator.pop(context)),
        horizontDialogAction(context, label: s.ackConfirm, primary: true, onPressed: _done),
      ],
    );
  }
}

/// Button that acknowledges a hint as intended; 48 points to tap, with tooltip and label for
/// screen readers.
class HintAckButton extends StatelessWidget {
  const HintAckButton({super.key, required this.onPressed, this.subject = ''});

  final VoidCallback onPressed;

  /// What the hint is about, for the screen reader ("Mark as OK: 1/2/3").
  final String subject;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: subject.isEmpty ? s.ackAction : '${s.ackAction}: $subject',
    excludeSemantics: true,
    child: IconButton(
      icon: const Icon(AppIcons.acknowledge),
      tooltip: s.ackAction,
      color: context.hz.textMuted,
      onPressed: onPressed,
    ),
  );
}

/// "Marked as OK on 30.11.2026 by Daniel" for [a].
String ackMeta(Acknowledgement a) =>
    a.by == null ? s.ackMeta(formatDate(a.time)) : s.ackMetaBy(a.by!, formatDate(a.time));

/// An acknowledged hint: what it was ([title], [subject]), the user's reason, who and when, and a
/// button to withdraw it.
class HintAckTile extends StatelessWidget {
  const HintAckTile({super.key, required this.ack, required this.title, this.subject = '', required this.onWithdraw});

  final Acknowledgement ack;
  final String title;
  final String subject;
  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final split = subject.indexOf('  ');
    final address = split < 0 ? subject : subject.substring(0, split);
    final name = split < 0 ? '' : subject.substring(split + 2).trim();
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: HzSpace.s48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: HzSpace.s8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HzSpace.s8,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: HzSpace.s4),
              child: Icon(AppIcons.acknowledge, size: HzIconSize.row, color: hz.positive),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: HzSpace.s4,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        // "1/4/2  Name": the address in mono, the name as text, as in the check rows.
                        if (address.isNotEmpty)
                          TextSpan(
                            text: '$address  ',
                            style: context.mono(theme.textTheme.bodyMedium).copyWith(color: hz.textMuted),
                          ),
                        if (name.isNotEmpty) TextSpan(text: '$name\n', style: theme.textTheme.bodyMedium),
                        TextSpan(
                          text: title,
                          style: name.isEmpty
                              ? theme.textTheme.bodyMedium
                              : theme.textTheme.bodySmall?.copyWith(color: hz.textMuted),
                        ),
                      ],
                    ),
                  ),
                  // The group already says "marked as OK": only the user's words here.
                  SelectableText(ack.reason, style: theme.textTheme.bodyMedium),
                  Text(ackMeta(ack), style: theme.textTheme.bodySmall?.copyWith(color: hz.textFaint)),
                ],
              ),
            ),
            Semantics(
              button: true,
              label: '${s.ackWithdraw}: $title',
              excludeSemantics: true,
              child: TextButton(onPressed: onWithdraw, child: Text(s.ackWithdraw)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Collapsible group of acknowledged hints, closed at first: they no longer nag but stay
/// traceable. Shows nothing when [children] is empty.
class HintAckGroup extends StatefulWidget {
  const HintAckGroup({super.key, required this.children, this.initiallyOpen = false});

  final List<Widget> children;
  final bool initiallyOpen;

  @override
  State<HintAckGroup> createState() => _HintAckGroupState();
}

class _HintAckGroupState extends State<HintAckGroup> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    if (widget.children.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final hz = context.hz;
    final count = widget.children.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          label: '${s.ackGroupTitle}, $count',
          excludeSemantics: true,
          child: InkWell(
            borderRadius: Radii.tile,
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: HzSpace.s48),
              child: Row(
                spacing: HzSpace.s8,
                children: [
                  Icon(AppIcons.acknowledge, size: HzIconSize.row, color: hz.positive),
                  Expanded(child: Text(s.ackGroupTitle, style: theme.textTheme.titleSmall)),
                  Text(
                    formatInt(count),
                    style: context.figures(theme.textTheme.bodyMedium).copyWith(color: hz.textFaint),
                  ),
                  Icon(_open ? AppIcons.collapse : AppIcons.expand, size: HzIconSize.row, color: hz.textFaint),
                ],
              ),
            ),
          ),
        ),
        if (_open) ...[
          Text(s.ackGroupHint, style: theme.textTheme.bodySmall?.copyWith(color: hz.textMuted)),
          for (final (i, c) in widget.children.indexed) ...[if (i > 0) const Divider(height: Lines.hairline), c],
        ],
      ],
    );
  }
}
