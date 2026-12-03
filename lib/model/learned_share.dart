import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../knx/group_catalog.dart';
import '../platform/addon.dart';
import 'box_share.dart';
import 'installation.dart';

/// Group addresses and devices whose learned name changed on this device (learned, renamed or
/// forgotten) since they were last on the box.
@immutable
class LearnedChanges {
  const LearnedChanges({this.groups = const {}, this.devices = const {}});

  final Set<int> groups;
  final Set<int> devices;

  bool get isEmpty => groups.isEmpty && devices.isEmpty;
}

/// Addresses whose learned entry differs between [before] and [after] (added, replaced or
/// forgotten). Entries carried over unchanged are the same objects, so identity is enough.
LearnedChanges learnedChangesBetween(GroupCatalog before, GroupCatalog after) => LearnedChanges(
  groups: {
    for (final a in {...before.groups.keys, ...after.groups.keys})
      if (!identical(before.groups[a], after.groups[a])) a,
  },
  devices: {
    for (final a in {...before.devices.keys, ...after.devices.keys})
      if (!identical(before.devices[a], after.devices[a])) a,
  },
);

/// Merges the names learned on this device ([local]) with those on the box ([box]), learned there
/// by other devices: the box's state, except for the addresses and devices in [changed], where
/// this device's state counts – its name, or none if it was forgotten here. So two devices that
/// teach in different addresses both keep their names, and a rename or a forgotten name here
/// reaches the box without wiping what others learned. The same address changed on two devices:
/// the one that shares last wins, as with every other file shared with the box.
GroupCatalog mergeLearnedWithBox(GroupCatalog local, GroupCatalog box, LearnedChanges changed) {
  final groups = {...box.groups};
  for (final a in changed.groups) {
    if (local.groups[a] case final g?) {
      groups[a] = g;
    } else {
      groups.remove(a);
    }
  }
  final devices = {...box.devices};
  for (final a in changed.devices) {
    if (local.devices[a] case final d?) {
      devices[a] = d;
    } else {
      devices.remove(a);
    }
  }
  return GroupCatalog(groups, devices: devices);
}

/// Shares the names learned by teach-in (`learned.json`) with the box. Unlike the project, which
/// [BoxShare] keeps unchanged when the box holds another state, learned names come from several
/// devices: they are merged ([mergeLearnedWithBox]) and the result goes to both sides.
abstract final class LearnedShare {
  static const path = 'learned.json';

  static String _key(String installation) => InstallationStore.scopedKey(installation, 'learned_changed');

  /// What changed here since the last share with a box.
  static Future<LearnedChanges> changes(String installation) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key(installation));
    if (raw == null) return const LearnedChanges();
    try {
      final j = (jsonDecode(raw) as Map).cast<String, Object?>();
      return LearnedChanges(
        groups: {...(j['g'] as List? ?? const <Object?>[]).whereType<int>()},
        devices: {...(j['d'] as List? ?? const <Object?>[]).whereType<int>()},
      );
    } on Object {
      return const LearnedChanges();
    }
  }

  static Future<void> _store(String installation, Set<int> groups, Set<int> devices) async {
    final prefs = await SharedPreferences.getInstance();
    if (groups.isEmpty && devices.isEmpty) {
      await prefs.remove(_key(installation));
    } else {
      await prefs.setString(
        _key(installation),
        jsonEncode({'g': (groups.toList()..sort()), 'd': (devices.toList()..sort())}),
      );
    }
  }

  /// Notes that the learned names of [groups] and [devices] changed here.
  static Future<void> markChanged(
    String installation, {
    Iterable<int> groups = const [],
    Iterable<int> devices = const [],
  }) async {
    final before = await changes(installation);
    await _store(installation, {...before.groups, ...groups}, {...before.devices, ...devices});
  }

  /// Clears [done] from the noted changes; changes noted meanwhile stay for the next share.
  static Future<void> _clear(String installation, LearnedChanges done) async {
    final now = await changes(installation);
    await _store(installation, now.groups.difference(done.groups), now.devices.difference(done.devices));
  }

  /// Shares [local] with the box and returns what this device should hold afterwards (with the
  /// names other devices put on the box). Throws if the box does not respond.
  ///
  /// [writeBox] gets the hash of the file it read ([BoxShare.hashOf], or `none` if there was
  /// none): the box refuses the write with 409 if another device wrote meanwhile, and the share
  /// reads and merges again. [replace] (the user chose to replace the box's state) skips the rule
  /// that keeps a box over plain HTTP whose shared file disappeared.
  static Future<({GroupCatalog learned, BoxShareOutcome outcome})> sync(
    String installation, {
    required GroupCatalog local,
    required Future<List<int>?> Function() readBox,
    required Future<void> Function(List<int> bytes, String basedOn) writeBox,
    bool replace = false,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await _syncOnce(installation, local: local, readBox: readBox, writeBox: writeBox, replace: replace);
      } on AddonException catch (e) {
        if (e.status != _conflict || attempt >= 3) rethrow;
      }
    }
  }

  /// HTTP 409: the box's file changed since it was read.
  static const _conflict = 409;

  static Future<({GroupCatalog learned, BoxShareOutcome outcome})> _syncOnce(
    String installation, {
    required GroupCatalog local,
    required Future<List<int>?> Function() readBox,
    required Future<void> Function(List<int> bytes, String basedOn) writeBox,
    required bool replace,
  }) async {
    final changed = await changes(installation);
    final shared = await BoxShare.sharedHash(installation, path);
    final localText = jsonEncode(local.toJson());
    final box = await readBox();
    final boxHash = box == null ? null : BoxShare.hashOf(box);

    Future<({GroupCatalog learned, BoxShareOutcome outcome})> put(GroupCatalog learned, String text) async {
      if (boxHash != BoxShare.hashOf(utf8.encode(text))) await writeBox(utf8.encode(text), boxHash ?? 'none');
      await BoxShare.remember(installation, path, text);
      await _clear(installation, changed);
      return (
        learned: learned,
        outcome: boxHash == BoxShare.hashOf(utf8.encode(text)) ? BoxShareOutcome.same : BoxShareOutcome.pushed,
      );
    }

    if (box == null) {
      // Nothing learned anywhere: no empty file on the box.
      if (local.groups.isEmpty && local.devices.isEmpty && changed.isEmpty) {
        return (learned: local, outcome: BoxShareOutcome.same);
      }
      // The same rule as [BoxShare.sync]: over plain HTTP a box that had the file and now has none
      // may be another device under the same address.
      if (!replace && shared != null && (Addon.box?.plainOverNetwork ?? false)) {
        return (learned: local, outcome: BoxShareOutcome.boxDiffers);
      }
      return put(local, localText);
    }
    // Unchanged on the box since the last share: everything here is newer.
    if (boxHash == shared || boxHash == BoxShare.hashOf(utf8.encode(localText))) return put(local, localText);
    final GroupCatalog onBox;
    try {
      onBox = GroupCatalog.fromJson((jsonDecode(utf8.decode(box)) as Map).cast<String, Object?>());
    } on Object catch (e) {
      // Unreadable on the box (an old version without the check): this device's names replace it.
      debugPrint('Box: $path nicht lesbar, wird ersetzt: $e');
      return put(local, localText);
    }
    // Never shared from here (or the box is reached under another address, so the remembered
    // state is missing): what is here may be old. It only adds addresses the box lacks; for those
    // the box has, its names stay unless they were changed here.
    final effective = shared == null
        ? LearnedChanges(
            groups: {...changed.groups, ...local.groups.keys.where((a) => !onBox.groups.containsKey(a))},
            devices: {...changed.devices, ...local.devices.keys.where((a) => !onBox.devices.containsKey(a))},
          )
        : changed;
    final merged = mergeLearnedWithBox(local, onBox, effective);
    return put(merged, jsonEncode(merged.toJson()));
  }
}
