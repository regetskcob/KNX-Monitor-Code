import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Policy: nobody learns of a purchase gate only by tapping. Every `unlock(context, feature)` in
/// lib/ui needs a mark for the same feature in its file (`lockBadge`, `lockedLabel`, `TierBadge`
/// or a menu entry's `feature:`), or an entry below that says why not and, where the entry point
/// lives elsewhere, which file carries the mark.
///
/// Keys are `path#feature` as written in the call.
const _exceptions = <String, ({String why, List<String> markedIn})>{
  // Entry points in other files.
  'lib/ui/channel_test_screen.dart#Feature.commissioning': (
    why: 'opened from the operate-mode chip',
    markedIn: ['lib/ui/operate_mode.dart'],
  ),
  'lib/ui/dali_watch.dart#Feature.watcher': (
    why: 'opened from the DALI page, the DALI detail and the watcher templates',
    markedIn: ['lib/ui/dali_screen.dart', 'lib/ui/dali_widgets.dart', 'lib/ui/watch_screen.dart'],
  ),
  'lib/ui/sender_watch.dart#Feature.watcher': (
    why: 'opened from the watcher template button',
    markedIn: ['lib/ui/watch_screen.dart'],
  ),
  'lib/ui/health_screen.dart#Feature.communicationMap': (
    why: 'opened from the detail sheet; a finding without any telegram falls back to the map',
    markedIn: ['lib/ui/details_sheet.dart'],
  ),
  'lib/ui/object_detail_screen.dart#Feature.communicationMap': (
    why: 'a member opens its detail sheet; only a member without any telegram falls back to the map',
    markedIn: ['lib/ui/details_sheet.dart'],
  ),
  // No control to mark.
  'lib/ui/handover_screen.dart#Feature.handoverReceive': (
    why: 'runs when a handover package is opened from outside (share, open with); the paywall names the reason',
    markedIn: [],
  ),
  'lib/ui/handover_screen.dart#Feature.customerRecords': (
    why: 'runs when a fault report or customer file is opened from outside; the paywall names the reason',
    markedIn: [],
  ),
  'lib/ui/cause_tools.dart#Feature.causeChain': (
    why: 'the locked view itself: its text names the tier (causeLockedText) and its button says "Plus ansehen"',
    markedIn: [],
  ),
  // Other areas, marked there.
  'lib/ui/betrieb/team_screen.dart#Feature.team': (why: 'company edition, owned by the betrieb area', markedIn: []),
};

final _call = RegExp(r'\bunlock\(\s*\w+\s*,\s*([\w.]+)\s*\)');

bool _marks(String source, String feature) {
  final f = RegExp.escape(feature);
  return RegExp('lockBadge\\(\\s*$f\\s*\\)').hasMatch(source) ||
      RegExp('lockedLabel\\([^;]*?,\\s*$f\\s*\\)', dotAll: true).hasMatch(source) ||
      RegExp('TierBadge\\(\\s*$f\\.tier').hasMatch(source) ||
      RegExp('feature:\\s*$f\\b').hasMatch(source);
}

void main() {
  final files = Directory('lib/ui')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  test('every unlock in lib/ui is marked or explained', () {
    final missing = <String>[];
    final used = <String>{};
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final m in _call.allMatches(source)) {
        // The definition itself.
        if (source.substring(0, m.start).endsWith('Future<bool> ')) continue;
        final feature = m.group(1)!;
        if (_marks(source, feature)) continue;
        final key = '${file.path}#$feature';
        final line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
        if (_exceptions[key] case final e?) {
          used.add(key);
          for (final other in e.markedIn) {
            if (!_marks(File(other).readAsStringSync(), feature)) missing.add('$key (no mark in $other)');
          }
        } else {
          missing.add('${file.path}:$line $feature');
        }
      }
    }
    expect(missing, isEmpty, reason: 'unlock without a tier mark nearby; add lockBadge/lockedLabel or explain');
    // Files of private parts are missing in the public source; their entries are not stale.
    final present = _exceptions.keys.where((k) => File(k.split('#').first).existsSync()).toSet();
    expect(present.difference(used), isEmpty, reason: 'stale exceptions');
  });
}
