import 'package:flutter/foundation.dart';

import '../l10n/locale_controller.dart';
import 'company.dart';
import 'recording.dart';

/// Kind of a hint the user can acknowledge as intended ("i.O."). The name is stored in
/// `annotations.json` and in diagnostic packages: never rename a value, only add new ones.
///
/// The same kind can come from several places: [unknownAddress] on a telegram in the analysis and
/// in the project check is one hint, so acknowledging it in one place quiets it in the other.
enum HintKind {
  // Telegram analysis ([TelegramIssue]); also counted in the project check.
  repeated,
  notConfirmed,
  unanswered,
  sizeMismatch,
  unknownAddress,
  unknownDevice,
  unusualHop,
  centralOffOn,
  plainOnSecured,

  // Project check: bus traffic against the project.
  neverSeen,

  // Project check: the project itself ([ProjectLint], filter check).
  statusWithoutTransmit,
  readWithoutReadFlag,
  objectWithoutCommunication,
  deviceWithoutLinks,
  deviceNeverProgrammed,
  devicePendingDownload,
  multipleSenders,
  multipleReadAnswers,
  withoutSender,
  withoutReceiver,
  filterNotForwarded,
  crowdedLine,
  mainGroup1415,
  incomplete,

  // Findings of a diagnostic package (`findingsOf`); acknowledged per package, without address.
  connectionError,
  connectionState,
  secureRejected,
  secureWithoutKey,
  repeatedShare,
  peakLoad,
  unansweredReads,
  confirmErrors,
  outages,
  restarts,
  logErrors,
  oldVersion,
  buildMode,
  noTelegrams;

  /// Whether the hint concerns a device (individual address) rather than a group address. For
  /// [crowdedLine] the "device" is the line's coupler address (`area.line.0`).
  bool get onDevice => switch (this) {
    unknownDevice ||
    unusualHop ||
    deviceWithoutLinks ||
    deviceNeverProgrammed ||
    devicePendingDownload ||
    crowdedLine => true,
    _ => false,
  };

  /// Whether the hint belongs to a diagnostic package and has no address.
  bool get inPackage => index >= connectionError.index;

  /// Short name of the hint, as the place that shows it names it.
  String get label => switch (this) {
    repeated => s.issueRepeatedLabel,
    notConfirmed => s.issueNotConfirmedLabel,
    unanswered => s.issueUnansweredLabel,
    sizeMismatch => s.checkSizeMismatch,
    unknownAddress => s.checkUnknownAddresses,
    unknownDevice => s.checkUnknownDevices,
    unusualHop => s.issueUnusualHopLabel,
    centralOffOn => s.checkCentralOffOn,
    plainOnSecured => s.issuePlainOnSecuredLabel,
    neverSeen => s.checkNeverSeen,
    statusWithoutTransmit => s.checkStatusNoTransmit,
    readWithoutReadFlag => s.checkReadNoReadFlag,
    objectWithoutCommunication => s.checkObjectsNoComm,
    deviceWithoutLinks => s.checkDevicesNoLinks,
    deviceNeverProgrammed => s.checkDevicesNeverProgrammed,
    devicePendingDownload => s.checkDevicesPendingDownload,
    multipleSenders => s.checkMultipleSenders,
    multipleReadAnswers => s.checkMultipleReadAnswers,
    withoutSender => s.checkWithoutSender,
    withoutReceiver => s.checkWithoutReceiver,
    filterNotForwarded => s.checkFilterTitle,
    crowdedLine => s.checkCrowdedLines,
    mainGroup1415 => s.checkMainGroup1415,
    incomplete => s.checkIncomplete,
    connectionError ||
    connectionState ||
    secureRejected ||
    secureWithoutKey ||
    repeatedShare ||
    peakLoad ||
    unansweredReads ||
    confirmErrors ||
    outages ||
    restarts ||
    logErrors ||
    oldVersion ||
    buildMode ||
    noTelegrams => s.findingsHints,
  };
}

/// Key of an acknowledgement: kind plus the address it applies to. Two acknowledgements with the
/// same key are the same; a newer one replaces the older.
String ackKey(String kind, {int? group, int? device}) =>
    '$kind|${group != null ? 'g$group' : (device != null ? 'd$device' : '-')}';

/// A hint marked as intended in this installation, with the user's own explanation. Applies to one
/// [HintKind] on one group address ([group]) or one device ([device]); findings of a diagnostic
/// package have neither and live in the package ([packageAcknowledgements]).
///
/// Stored in `annotations.json` next to the comments, as a comment entry with an extra `ack`
/// object (docs/diagnostics-package.md): older app versions read it as a plain comment with the
/// reason as its text, so the file stays readable for them. When such a version saves the file it
/// drops `ack`; the [id] repeats kind and address, so the entry is still recognised ([isEntry]).
@immutable
class Acknowledgement {
  const Acknowledgement({
    required this.id,
    required this.kindName,
    required this.reason,
    required this.time,
    this.group,
    this.device,
    this.by,
  }) : assert(group == null || device == null);

  /// Acknowledgement made now, with the technician from the company profile as author.
  factory Acknowledgement.now(HintKind kind, {int? group, int? device, required String reason, DateTime? now}) {
    final time = now ?? DateTime.now();
    final technician = CompanyStore.instance.company.technician.trim();
    final g = kind.onDevice ? null : group;
    final d = kind.onDevice ? device : null;
    return Acknowledgement(
      id: _idFor(time, kind.name, group: g, device: d),
      kindName: kind.name,
      group: kind.onDevice ? null : group,
      device: kind.onDevice ? device : null,
      reason: reason.trim(),
      time: time,
      by: technician.isEmpty ? null : technician,
    );
  }

  /// Longest reason; it is a short explanation, not a report.
  static const maxReason = 200;

  final String id;

  /// [HintKind.name]; kept as text so a kind from a newer app survives a save.
  final String kindName;

  /// The kind, `null` if this app does not know it (written by a newer version).
  HintKind? get kind => HintKind.values.asNameMap()[kindName];

  final int? group;
  final int? device;

  /// Why the hint is fine here, in the user's words.
  final String reason;

  /// When it was acknowledged.
  final DateTime time;

  /// Who acknowledged it, if the app knew a name (technician in the company profile).
  final String? by;

  String get key => ackKey(kindName, group: group, device: device);

  /// Entry for `annotations.json`: a comment (`id`, `t`, `note`) plus `ack`.
  Map<String, Object?> toJson() => {
    'id': id,
    't': time.microsecondsSinceEpoch,
    'note': reason,
    'ack': {'kind': kindName, 'g': ?group, 'd': ?device, 'by': ?by},
  };

  static String _idFor(DateTime time, String kind, {int? group, int? device}) =>
      '${time.microsecondsSinceEpoch.toRadixString(36)}.ack.$kind.${group != null ? 'g$group' : (device != null ? 'd$device' : '-')}';

  /// Whether [id] names kind and address, so an older app that drops `ack` cannot turn the entry
  /// into a comment. The first version of acknowledgements used the bare time as id.
  bool get hasStableId => _idForm.hasMatch(id);

  /// The same acknowledgement with an id of the current form (see [hasStableId]).
  Acknowledgement withStableId() => Acknowledgement(
    id: _idFor(time, kindName, group: group, device: device),
    kindName: kindName,
    group: group,
    device: device,
    reason: reason,
    time: time,
    by: by,
  );

  /// Whether a stored entry is an acknowledgement rather than a comment.
  /// Id of an entry made by [Acknowledgement.now]: time, kind and address (`g`/`d` or `-`).
  static final _idForm = RegExp(r'^[0-9a-z]+\.ack\.([A-Za-z0-9]+)\.(?:g(\d{1,5})|d(\d{1,5})|-)$');

  /// Whether [j] is an acknowledgement: with its `ack` object, or without it (an older app saved the
  /// file) but with an id that names kind and address.
  static bool isEntry(Map<String, Object?> j) =>
      j['ack'] is Map || (j['id'] is String && _idForm.hasMatch(j['id']! as String));

  factory Acknowledgement.fromJson(Map<String, Object?> j) {
    final ack = (j['ack'] as Map? ?? _ackOfId(j['id'])).cast<String, Object?>();
    return Acknowledgement(
      id: j['id'] as String? ?? '',
      kindName: ack['kind'] as String? ?? '',
      group: (ack['g'] as num?)?.toInt(),
      device: ack['g'] == null ? (ack['d'] as num?)?.toInt() : null,
      by: ack['by'] as String?,
      reason: j['note'] as String? ?? '',
      time: DateTime.fromMicrosecondsSinceEpoch((j['t'] as num?)?.toInt() ?? 0),
    );
  }

  /// The `ack` object read back from an id of the [_idForm] (without author); empty otherwise.
  static Map<String, Object?> _ackOfId(Object? id) {
    final m = id is String ? _idForm.firstMatch(id) : null;
    if (m == null) return const {};
    return {'kind': m[1], 'g': ?int.tryParse(m[2] ?? ''), 'd': ?int.tryParse(m[3] ?? '')};
  }

  @override
  bool operator ==(Object other) =>
      other is Acknowledgement &&
      other.id == id &&
      other.key == key &&
      other.reason == reason &&
      other.time == time &&
      other.by == by;

  @override
  int get hashCode => Object.hash(id, key, reason, time, by);
}

/// Lookup of acknowledgements by kind and address.
@immutable
class Acknowledgements {
  Acknowledgements(Iterable<Acknowledgement> list) : _byKey = {for (final a in list) a.key: a};

  static final none = Acknowledgements(const []);

  final Map<String, Acknowledgement> _byKey;

  /// The acknowledgement of [kind] on [group] or [device], if any. For a kind on devices only
  /// [device] counts, otherwise only [group].
  Acknowledgement? of(HintKind kind, {int? group, int? device}) =>
      _byKey[ackKey(kind.name, group: kind.onDevice ? null : group, device: kind.onDevice ? device : null)];

  bool covers(HintKind kind, {int? group, int? device}) => of(kind, group: group, device: device) != null;

  bool get isEmpty => _byKey.isEmpty;

  Iterable<Acknowledgement> get all => _byKey.values;
}

/// Field in a diagnostic package's `diagnostics` that holds its acknowledged findings.
const packageAckField = 'acknowledged';

/// Acknowledged findings of a diagnostic package ([Recording.diagnostics]).
Acknowledgements packageAcknowledgements(Recording r) => Acknowledgements([
  for (final a in (r.diagnostics?[packageAckField] as List?) ?? const [])
    if (a is Map) Acknowledgement.fromJson(a.cast()),
]);

/// [r] with [ack] added (replacing one of the same kind) or, with [withdraw], removed. Changes the
/// recording's `diagnostics` in place; the caller saves it.
void setPackageAcknowledgement(Recording r, Acknowledgement ack, {bool withdraw = false}) {
  final d = r.diagnostics;
  if (d == null) return;
  final list = [
    for (final a in packageAcknowledgements(r).all)
      if (a.key != ack.key) a,
    if (!withdraw) ack,
  ];
  d[packageAckField] = [for (final a in list) a.toJson()];
}
