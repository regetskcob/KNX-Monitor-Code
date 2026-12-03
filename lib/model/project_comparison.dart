/// Project comparison: what changed between any two project states of an installation, as proof
/// of work for the customer ("what did the electrician change between the two ETS imports?").
///
/// Pure functions on top of [ProjectStates]: both states are rebuilt from the current project and
/// the stored reverse deltas, then group addresses and devices are compared field by field. Only
/// the content of the project counts; download state (never programmed, pending download) and the
/// tunnel addresses derived from the interface are not changes the customer paid for.
library;

import '../knx/group_catalog.dart';
import 'project_states.dart';

/// Whether an entry is new in the newer state, gone from it, or there in both with other content.
enum ProjectDiffKind { added, removed, changed }

/// A field of a group address or a device that is compared.
enum ProjectField {
  /// Name of the group address or device.
  name,

  /// Main and middle group of a group address.
  path,

  /// Datapoint type of a group address.
  dpt,

  /// Description of a group address or device.
  description,

  /// Associations of a group address with communication objects (compared as a set; the values
  /// are the counts).
  links,

  /// Product (with order number, as the project names it) of a device.
  product,

  /// Manufacturer of a device.
  manufacturer,

  /// Room or location of a device in the building structure.
  location,

  /// Serial number of a device.
  serial,

  /// Medium of a device: `TP` or `RF`.
  medium,
}

/// One field that differs: its value in the older and in the newer state (`null` = not set).
///
/// Values are neutral text: a datapoint type as `9.001`, the associations as their count, the
/// medium as `TP` or `RF`. The UI and the PDF label and format them.
class ProjectFieldChange {
  const ProjectFieldChange(this.field, this.before, this.after);

  final ProjectField field;
  final String? before;
  final String? after;

  @override
  bool operator ==(Object other) =>
      other is ProjectFieldChange && other.field == field && other.before == before && other.after == after;

  @override
  int get hashCode => Object.hash(field, before, after);

  @override
  String toString() => '$field: $before → $after';
}

/// One group address or device that differs between the two states.
class ProjectDiff<T> {
  const ProjectDiff({
    required this.kind,
    required this.address,
    required this.name,
    this.before,
    this.after,
    this.fields = const [],
  });

  final ProjectDiffKind kind;

  /// Group address or individual address (raw).
  final int address;

  /// Name in the newer state, or in the older one for a removed entry.
  final String name;

  /// The entry in the older state; `null` when [kind] is [ProjectDiffKind.added].
  final T? before;

  /// The entry in the newer state; `null` when [kind] is [ProjectDiffKind.removed].
  final T? after;

  /// The fields that differ, in the order of [ProjectField]; empty unless [kind] is
  /// [ProjectDiffKind.changed].
  final List<ProjectFieldChange> fields;

  /// The newer entry, or the older one for a removed entry.
  T get entry => (after ?? before)!;
}

typedef GroupDiff = ProjectDiff<GroupInfo>;
typedef DeviceDiff = ProjectDiff<DeviceInfo>;

/// The differences between an older and a newer project state, both lists sorted by address.
class ProjectComparison {
  const ProjectComparison({required this.older, required this.newer, this.groups = const [], this.devices = const []});

  /// Index of the older state (in [ProjectStates.states]); never greater than [newer].
  final int older;

  /// Index of the newer state.
  final int newer;

  final List<GroupDiff> groups;
  final List<DeviceDiff> devices;

  /// Whether both sides are the same state (nothing to compare).
  bool get sameState => older == newer;

  /// Whether nothing differs.
  bool get isEmpty => groups.isEmpty && devices.isEmpty;

  /// Number of group addresses and devices that differ.
  int get total => groups.length + devices.length;

  /// Number of group addresses of [kind].
  int groupCount(ProjectDiffKind kind) => groups.where((d) => d.kind == kind).length;

  /// Number of devices of [kind].
  int deviceCount(ProjectDiffKind kind) => devices.where((d) => d.kind == kind).length;
}

/// The two states compared when the screen opens: the one before the current, and the current one.
/// `null` with fewer than two states.
({int older, int newer})? defaultComparison(int stateCount) =>
    stateCount < 2 ? null : (older: stateCount - 2, newer: stateCount - 1);

String? _text(String? v) => v == null || v.trim().isEmpty ? null : v;

/// Fields of two versions of a group address that differ.
List<ProjectFieldChange> _groupFields(GroupInfo a, GroupInfo b) {
  Set<(int, int?)> links(GroupInfo g) => {for (final l in g.links) (l.device, l.object)};
  final la = links(a);
  final lb = links(b);
  return [
    if (a.name != b.name) ProjectFieldChange(ProjectField.name, _text(a.name), _text(b.name)),
    if (_text(a.path) != _text(b.path)) ProjectFieldChange(ProjectField.path, _text(a.path), _text(b.path)),
    if (a.dpt != b.dpt) ProjectFieldChange(ProjectField.dpt, a.dpt?.toString(), b.dpt?.toString()),
    if (_text(a.description) != _text(b.description))
      ProjectFieldChange(ProjectField.description, _text(a.description), _text(b.description)),
    if (la.length != lb.length || !la.containsAll(lb))
      ProjectFieldChange(ProjectField.links, '${la.length}', '${lb.length}'),
  ];
}

/// Fields of two versions of a device that differ.
List<ProjectFieldChange> _deviceFields(DeviceInfo a, DeviceInfo b) {
  String medium(DeviceInfo d) => d.rf ? 'RF' : 'TP';
  return [
    if (a.name != b.name) ProjectFieldChange(ProjectField.name, _text(a.name), _text(b.name)),
    if (_text(a.description) != _text(b.description))
      ProjectFieldChange(ProjectField.description, _text(a.description), _text(b.description)),
    if (_text(a.product) != _text(b.product))
      ProjectFieldChange(ProjectField.product, _text(a.product), _text(b.product)),
    if (_text(a.manufacturer) != _text(b.manufacturer))
      ProjectFieldChange(ProjectField.manufacturer, _text(a.manufacturer), _text(b.manufacturer)),
    if (_text(a.location) != _text(b.location))
      ProjectFieldChange(ProjectField.location, _text(a.location), _text(b.location)),
    if (_text(a.serial) != _text(b.serial)) ProjectFieldChange(ProjectField.serial, _text(a.serial), _text(b.serial)),
    if (a.rf != b.rf) ProjectFieldChange(ProjectField.medium, medium(a), medium(b)),
  ];
}

List<ProjectDiff<T>> _diff<T>(
  Map<int, T> older,
  Map<int, T> newer,
  String Function(T) name,
  List<ProjectFieldChange> Function(T, T) fields,
) {
  final out = <ProjectDiff<T>>[];
  for (final MapEntry(key: address, value: after) in newer.entries) {
    final before = older[address];
    if (before == null) {
      out.add(ProjectDiff(kind: ProjectDiffKind.added, address: address, name: name(after), after: after));
      continue;
    }
    final changed = fields(before, after);
    if (changed.isNotEmpty) {
      out.add(
        ProjectDiff(
          kind: ProjectDiffKind.changed,
          address: address,
          name: name(after),
          before: before,
          after: after,
          fields: changed,
        ),
      );
    }
  }
  for (final MapEntry(key: address, value: before) in older.entries) {
    if (!newer.containsKey(address)) {
      out.add(ProjectDiff(kind: ProjectDiffKind.removed, address: address, name: name(before), before: before));
    }
  }
  // Addresses are unique per list, so this order is total and independent of map order.
  return out..sort((a, b) => a.address.compareTo(b.address));
}

/// Group addresses and devices added, removed and changed from [older] to [newer].
ProjectComparison compareCatalogs(GroupCatalog older, GroupCatalog newer, {int olderIndex = 0, int newerIndex = 0}) =>
    ProjectComparison(
      older: olderIndex,
      newer: newerIndex,
      groups: _diff(older.groups, newer.groups, (g) => g.name, _groupFields),
      devices: _diff(
        // Tunnel addresses of an IP interface are not devices of their own.
        {
          for (final e in older.devices.entries)
            if (!e.value.isTunnel) e.key: e.value,
        },
        {
          for (final e in newer.devices.entries)
            if (!e.value.isTunnel) e.key: e.value,
        },
        (d) => d.name,
        _deviceFields,
      ),
    );

/// Compares states [a] and [b] of [states] (in either order: the earlier one always counts as the
/// older side). [current] is the project of the last state. Indexes outside the list are clamped;
/// the same index twice gives an empty comparison.
ProjectComparison compareProjectStates(ProjectStates states, GroupCatalog current, int a, int b) {
  final last = states.states.isEmpty ? 0 : states.states.length - 1;
  final x = a.clamp(0, last);
  final y = b.clamp(0, last);
  final older = x < y ? x : y;
  final newer = x < y ? y : x;
  if (older == newer) return ProjectComparison(older: older, newer: newer);
  return compareCatalogs(
    states.catalogOf(older, current),
    states.catalogOf(newer, current),
    olderIndex: older,
    newerIndex: newer,
  );
}
