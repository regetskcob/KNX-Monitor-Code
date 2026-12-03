import 'dart:convert';
import 'dart:io';

/// The project as the app shows it, built from the three files it stores in the installation's
/// data folder: the imported project (`catalog.json`), the names learned by teach-in without an
/// ETS project (`learned.json`, same format) and the names corrected in the app
/// (`name_overrides.json`). Everything on the server that resolves names (notifications,
/// watchers, export, MQTT, Home Assistant, MCP, reports) reads it through here, so the box and
/// the add-on show the same names as the app.
///
/// The rules mirror the app exactly (`mergeLearned` and `withNames` in lib/model/teach_in.dart):
/// the project takes precedence; a learned address fills in what the project lacks (the whole
/// address, a name the project left at the ETS default, a missing type); learned devices fill in
/// devices the project does not know; corrected names replace both for addresses the result
/// knows. `test/app_catalog_test.dart` holds the cases.
const appCatalogFile = 'catalog.json';

/// Names learned by teach-in, in the format of [appCatalogFile].
const appLearnedFile = 'learned.json';

/// Names corrected in the app: `{"<address>": "<name>"}`.
const appNameOverridesFile = 'name_overrides.json';

/// Merges the JSON of [project] (`catalog.json`), [learned] (`learned.json`) and corrected
/// [names] like the app does; `null` for a missing file. The result has the format of
/// `catalog.json`.
Map<String, Object?> mergeAppCatalog(
  Map<String, Object?>? project,
  Map<String, Object?>? learned,
  Map<int, String> names,
) {
  final merged = _mergeLearned(project ?? const {}, learned ?? const {});
  if (names.isEmpty) return merged;
  return {
    ...merged,
    'groups': [
      for (final g in _groups(merged))
        switch (names[g['a']]) {
          final name? => {...g, 'n': name},
          null => g,
        },
    ],
  };
}

Map<String, Object?> _mergeLearned(Map<String, Object?> project, Map<String, Object?> learned) {
  bool empty(Map<String, Object?> c) => _groups(c).isEmpty && _devices(c).isEmpty;
  if (empty(learned)) return project;
  if (empty(project)) return learned;
  // In the project's own style, as in the app.
  final style = project['style'] as String? ?? 'threeLevel';
  final learnedGroups = {for (final g in _groups(learned)) g['a']! as int: g};
  final groups = <int, Map<String, Object?>>{...learnedGroups};
  for (final g in _groups(project)) {
    final a = g['a']! as int;
    final l = learnedGroups[a];
    final unnamed = isDefaultGroupName(g['n'] as String? ?? '', a, style);
    groups[a] = l != null && ((g['d'] == null && l['d'] != null) || unnamed)
        ? {...g, 'n': unnamed ? l['n'] : g['n'], 'd': g['d'] ?? l['d']}
        : g;
  }
  return {
    ...project,
    'groups': groups.values.toList(),
    'devices': {
      for (final d in _devices(learned)) d['a']: d,
      for (final d in _devices(project)) d['a']: d,
    }.values.toList(),
  };
}

Iterable<Map<String, Object?>> _groups(Map<String, Object?> c) => [
  for (final g in (c['groups'] is List ? c['groups'] as List : const <Object?>[]).whereType<Map<String, Object?>>())
    if (g['a'] is int) g,
];

Iterable<Map<String, Object?>> _devices(Map<String, Object?> c) => [
  for (final d in (c['devices'] is List ? c['devices'] as List : const <Object?>[]).whereType<Map<String, Object?>>())
    if (d['a'] is int) d,
];

/// Name the ETS or the import assigns when none is maintained (the app's `isDefaultGroupName`):
/// empty, the address itself in the project's [style] (`threeLevel`, `twoLevel`, `free`) or
/// "Neue Gruppenadresse".
bool isDefaultGroupName(String name, int address, String style) {
  final n = name.trim().toLowerCase();
  return n.isEmpty ||
      n == formatGroupInStyle(address, style) ||
      const {'gruppenadresse', 'group address', 'neue gruppenadresse', 'new group address'}.contains(n);
}

/// Group address [a] as the project writes it ([style] as stored in `catalog.json`).
String formatGroupInStyle(int a, String style) => switch (style) {
  'twoLevel' => '${(a >> 11) & 0x1F}/${a & 0x7FF}',
  'free' => '$a',
  _ => '${(a >> 11) & 0x1F}/${(a >> 8) & 0x07}/${a & 0xFF}',
};

/// A catalog file ([appCatalogFile] or [appLearnedFile]); missing or unreadable gives `null`.
Future<Map<String, Object?>?> readCatalogFile(File file) async {
  try {
    if (!await file.exists()) return null;
    final json = jsonDecode(await file.readAsString());
    return json is Map<String, Object?> ? json : null;
  } on Object {
    return null;
  }
}

/// Corrected names by address; a missing or unreadable file corrects nothing.
Future<Map<int, String>> readNameOverrides(File file) async {
  try {
    if (!await file.exists()) return const {};
    final json = jsonDecode(await file.readAsString());
    if (json is! Map<String, Object?>) return const {};
    return {
      for (final MapEntry(:key, :value) in json.entries)
        if (int.tryParse(key) case final a? when value is String) a: value,
    };
  } on Object {
    return const {};
  }
}

/// [mergeAppCatalog] of the files in [data]; `null` when there is neither a project nor anything
/// learned. With [learned] `false` only the project with its corrected names (what the app hands
/// to the ETS or the XKNX Editor).
Future<Map<String, Object?>?> loadAppCatalog(Directory data, {bool learned = true}) async {
  final project = await readCatalogFile(File('${data.path}/$appCatalogFile'));
  final taught = learned ? await readCatalogFile(File('${data.path}/$appLearnedFile')) : null;
  if (project == null && taught == null) return null;
  return mergeAppCatalog(project, taught, await readNameOverrides(File('${data.path}/$appNameOverridesFile')));
}

/// Largest group or device name accepted in [appLearnedFile] or [appNameOverridesFile]; the ETS
/// allows 255 characters, the rest is room for paths and descriptions.
const maxLearnedName = 1024;

/// Why [bytes] are not a valid [relative] file of the app, or `null` if they are (or the file is
/// not one this checks). Checks the files with names the server uses everywhere: what the app
/// writes through `GroupCatalog.toJson()` for [appLearnedFile] and the map of corrected names for
/// [appNameOverridesFile]. A broken one would leave the server without names, so it is refused
/// instead of stored.
String? invalidAppFile(String relative, List<int> bytes) {
  if (relative != appLearnedFile && relative != appNameOverridesFile) return null;
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return 'kein JSON';
  }
  if (json is! Map<String, Object?>) return 'kein JSON-Objekt';
  bool address(Object? a) => a is int && a >= 0 && a <= 0xFFFF;
  bool name(Object? n) => n is String && n.length <= maxLearnedName;
  if (relative == appNameOverridesFile) {
    for (final MapEntry(:key, :value) in json.entries) {
      if (!address(int.tryParse(key)) || !name(value)) return 'ungültige Namenskorrektur "$key"';
    }
    return null;
  }
  // Every field the readers convert (the app's `GroupCatalog.fromJson`, `LintCatalog`,
  // `AlarmWatch`) has the type they expect, so none of them fails on the file.
  bool text(Object? t) => t == null || t is String;
  bool number(Object? n) => n == null || n is int;
  final groups = json['groups'];
  if (groups is! List) return '"groups" fehlt';
  for (final g in groups) {
    if (g is! Map || !address(g['a']) || !name(g['n'])) return 'ungültige Gruppenadresse';
    if (!text(g['p'])) return 'ungültiger Raum';
    if (!text(g['ds'])) return 'ungültige Beschreibung';
    final d = g['d'];
    // Always main and sub type, as the app writes it (sub may be null).
    if (d != null && (d is! List || d.length != 2 || d[0] is! int || !number(d[1]))) return 'ungültiger Datenpunkttyp';
    final links = g['l'];
    if (links != null && links is! List) return 'ungültige Verknüpfungen';
    for (final l in links as List? ?? const []) {
      if (l is! Map || l['d'] is! int || !number(l['o']) || !text(l['t']) || !text(l['f']) || !text(l['r'])) {
        return 'ungültige Verknüpfung';
      }
    }
  }
  final devices = json['devices'];
  if (devices != null && devices is! List) return '"devices" ist keine Liste';
  for (final d in devices as List? ?? const []) {
    if (d is! Map || !address(d['a']) || !name(d['n'])) return 'ungültiges Gerät';
    if (!['p', 'm', 'mi', 'on', 'l', 'ds', 'sn'].every((k) => text(d[k])) || !number(d['tu']) || d['pd'] is! List?) {
      return 'ungültiges Gerät';
    }
  }
  if (!text(json['project'])) return 'ungültiger Projektname';
  final manufacturers = json['manufacturers'];
  if (manufacturers != null &&
      (manufacturers is! Map ||
          manufacturers.entries.any((e) => int.tryParse(e.key as String) == null || e.value is! String))) {
    return 'ungültige Hersteller';
  }
  if (json['xs'] is! List?) return 'ungültige Absender';
  if (json['style'] case final s? when !const {'threeLevel', 'twoLevel', 'free'}.contains(s)) return 'ungültiger Stil';
  return null;
}
