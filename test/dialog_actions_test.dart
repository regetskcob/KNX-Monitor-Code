import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One rule for every dialog built with `horizontDialogAction` in lib/ui: "cancel" stands first
/// and is never the primary action; the dialog's main action stands last (on the right) and is
/// `primary`, with `destructive` when it cannot be undone. A destructive action is only secondary
/// when the dialog has another main action (e.g. "delete" beside "save").
///
/// The areas betrieb/ and home_plan/ and the account and plan pages are checked by their owners.
const _skip = ['lib/ui/betrieb/', 'lib/ui/home_plan/', 'lib/ui/account_screen.dart', 'lib/ui/plan_screen.dart'];

/// Contents of every bracketed group opened by [opening] in [source] (`(` or `[`), with offset.
Iterable<(int, String)> _groups(String source, RegExp opening, String open, String close) sync* {
  for (final m in opening.allMatches(source)) {
    var i = m.end;
    var depth = 1;
    while (depth > 0) {
      final c = source[i++];
      if (c == open) depth++;
      if (c == close) depth--;
    }
    yield (m.start, source.substring(m.end, i - 1));
  }
}

void main() {
  test('dialog actions: cancel first and quiet, the main action last and primary', () {
    final problems = <String>[];
    final files = Directory('lib/ui')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart') && !_skip.any(f.path.startsWith));
    final cancel = RegExp(r'label:\s*(s\.commonCancel|MaterialLocalizations\.of\(\w+\)\.cancelButtonLabel)\b');
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final (offset, list) in _groups(source, RegExp(r'actions:\s*\['), '[', ']')) {
        final actions = [
          for (final (_, body) in _groups(list, RegExp(r'\bhorizontDialogAction\('), '(', ')'))
            (
              cancel: cancel.hasMatch(body),
              primary: body.contains('primary: true'),
              destructive: body.contains('destructive: true'),
            ),
        ];
        if (actions.isEmpty) continue;
        final where = '${file.path}:${'\n'.allMatches(source.substring(0, offset)).length + 1}';
        final primaries = [
          for (final (i, a) in actions.indexed)
            if (a.primary) i,
        ];
        for (final (i, a) in actions.indexed) {
          if (a.cancel && a.primary) problems.add('$where cancel is primary');
          if (a.cancel && primaries.any((p) => p < i)) problems.add('$where cancel stands after the main action');
          if (a.destructive && !a.primary && primaries.isEmpty) {
            problems.add('$where destructive action is not the main one');
          }
        }
      }
    }
    expect(problems, isEmpty);
  });
}
