import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:pointycastle/digests/sha256.dart';

import 'app_catalog.dart';

/// What the telegram stream (issue #11) needs from the ETS project of an
/// installation (`catalog.json` in its data folder): device names by
/// individual address and the project state ([project]). Devices named by
/// teach-in (`learned.json`) fill in those the project does not know, as in
/// the app ([mergeAppCatalog]).
///
/// The catalog carries no project id or date of its own, so [project] is a
/// short hash of the file plus its modification time: a new upload gives a
/// new id. Callers on the telegram path read the cached values only; [poll]
/// checks the file's modification time at most every [every] in the
/// background and rereads it only when it changed.
class CatalogInfo {
  CatalogInfo({this.every = const Duration(seconds: 10), DateTime Function() clock = DateTime.now}) : _clock = clock;

  final Duration every;
  final DateTime Function() _clock;

  String? _path;
  DateTime? _modified;
  DateTime? _learnedModified;
  DateTime? _checked;
  Future<void>? _loading;
  Map<int, String> _devices = const {};
  Map<String, Object?>? _project;

  /// `{id, date}` of the loaded catalog; `null` without one (or before the
  /// first [poll] finished). `id`: first 8 hex characters of the SHA-256 of
  /// `catalog.json`; `date`: its modification time, ISO 8601 UTC.
  Map<String, Object?>? get project => _project;

  /// Device name from the ETS project or learned by teach-in; `null` if unknown or empty.
  String? deviceName(int individual) => _devices[individual];

  /// Checks [folder] (the active installation's data folder) for a changed
  /// catalog, at most every [every] unless the folder changed. Never throws;
  /// the result applies to later telegrams.
  void poll(Directory folder) {
    final path = '${folder.path}/$appCatalogFile';
    final now = _clock();
    if (path == _path && _checked != null && now.difference(_checked!) < every) return;
    if (_loading != null) return;
    if (path != _path) {
      // Other installation: its project, not the old one, even while loading.
      _path = path;
      _modified = null;
      _learnedModified = null;
      _devices = const {};
      _project = null;
    }
    _checked = now;
    _loading = _load(File(path), File('${folder.path}/$appLearnedFile')).whenComplete(() => _loading = null);
  }

  /// Waits for a [poll] in progress (tests, start).
  Future<void> get ready => _loading ?? Future.value();

  Future<void> _load(File file, File learnedFile) async {
    try {
      final learnedModified = await learnedFile.exists() ? await learnedFile.lastModified() : null;
      final exists = await file.exists();
      if (!exists && _modified == null && _project == null && learnedModified == _learnedModified) return;
      final learned = learnedModified == null ? null : await readCatalogFile(learnedFile);
      if (!exists) {
        if (file.path != _path) return; // switched meanwhile
        _modified = null;
        // Unreadable (perhaps being written): read again on the next poll.
        _learnedModified = learned == null ? null : learnedModified;
        _devices = _namesOf(mergeAppCatalog(null, learned, const {}));
        _project = null;
        return;
      }
      final modified = await file.lastModified();
      if (modified == _modified && learnedModified == _learnedModified) return;
      final bytes = await file.readAsBytes();
      final json = jsonDecode(utf8.decode(bytes));
      final hash = SHA256Digest().process(bytes);
      if (file.path != _path) return; // switched meanwhile
      _modified = modified;
      _learnedModified = learned == null ? null : learnedModified;
      _devices = _namesOf(mergeAppCatalog(json is Map<String, Object?> ? json : null, learned, const {}));
      _project = {
        'id': [for (final b in hash.take(4)) b.toRadixString(16).padLeft(2, '0')].join(),
        'date': '${modified.toUtc().toIso8601String().split('.').first}Z',
      };
    } on Object {
      // Unreadable (perhaps being written): try again on the next poll.
      _modified = null;
      _learnedModified = null;
    }
  }

  static Map<int, String> _namesOf(Map<String, Object?> catalog) => {
    for (final d in (catalog['devices'] as List? ?? const []).whereType<Map<String, Object?>>())
      if ((d['a'], d['n']) case (final int a, final String n) when n.trim().isNotEmpty) a: n,
  };
}
