import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/export/pdf_export.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/model/project_comparison.dart';
import 'package:knx_monitor/model/project_states.dart';

GroupInfo _ga(
  int a,
  String name, {
  String? path = 'Licht',
  Dpt? dpt,
  String? description,
  List<GroupLink> links = const [],
}) => GroupInfo(address: a, name: name, path: path, dpt: dpt, description: description, links: links);

final _old = GroupCatalog(
  {
    0x0801: _ga(0x0801, 'Licht Küche', dpt: const Dpt(1, 1)),
    0x0802: _ga(0x0802, 'Licht Flur', dpt: const Dpt(1, 1), links: const [GroupLink(device: 0x1101, object: 0)]),
    0x0803: _ga(0x0803, 'Alt', path: null),
    0x0805: _ga(0x0805, 'Gleich', dpt: const Dpt(5, 1)),
  },
  devices: const {
    0x1101: DeviceInfo(address: 0x1101, name: 'Aktor', product: 'AKS-0816', location: 'Keller'),
    0x1102: DeviceInfo(address: 0x1102, name: 'Taster alt'),
    0x1103: DeviceInfo(address: 0x1103, name: 'Gleich', serial: '0083ABCDEF01'),
  },
  projectName: 'Haus 2024',
);

final _new = GroupCatalog(
  {
    // Renamed and retyped.
    0x0801: _ga(0x0801, 'Temperatur Küche', dpt: const Dpt(9, 1)),
    // Same count of associations, other object.
    0x0802: _ga(0x0802, 'Licht Flur', dpt: const Dpt(1, 1), links: const [GroupLink(device: 0x1101, object: 1)]),
    0x0804: _ga(0x0804, 'Neu', dpt: const Dpt(1, 1)),
    0x0805: _ga(0x0805, 'Gleich', dpt: const Dpt(5, 1)),
  },
  devices: const {
    0x1101: DeviceInfo(address: 0x1101, name: 'Aktor', product: 'AKS-1616', location: 'HWR', rf: true),
    0x1103: DeviceInfo(address: 0x1103, name: 'Gleich', serial: '0083ABCDEF01'),
    0x1104: DeviceInfo(address: 0x1104, name: 'Präsenzmelder'),
    // Tunnel address of an interface: not a device of its own.
    0x11F1: DeviceInfo(address: 0x11F1, name: 'Tunnel', tunnelOf: 0x1103),
  },
  projectName: 'Haus 2026',
);

/// Three states: [_old] from the beginning, [_new] from March, a third with one more address from
/// June.
(ProjectStates, GroupCatalog) _three() {
  final third = GroupCatalog(
    {..._new.groups, 0x0806: _ga(0x0806, 'Garten', dpt: const Dpt(1, 1))},
    devices: _new.devices,
    projectName: 'Haus 2026',
  );
  final states = ProjectStates()
    ..push(GroupCatalog.empty, _old, at: DateTime(2026), name: 'Haus.knxproj')
    ..push(_old, _new, at: DateTime(2026, 3), name: 'Haus neu.knxproj')
    ..push(_new, third, at: DateTime(2026, 6), name: 'Haus Juni.knxproj');
  return (states, third);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('compareCatalogs', () {
    final c = compareCatalogs(_old, _new, olderIndex: 0, newerIndex: 1);

    test('Gruppenadressen neu, entfernt und geändert, nach Adresse sortiert', () {
      expect(
        [for (final d in c.groups) (d.address, d.kind)],
        [
          (0x0801, ProjectDiffKind.changed),
          (0x0802, ProjectDiffKind.changed),
          (0x0803, ProjectDiffKind.removed),
          (0x0804, ProjectDiffKind.added),
        ],
      );
      expect(c.groupCount(ProjectDiffKind.added), 1);
      expect(c.groupCount(ProjectDiffKind.removed), 1);
      expect(c.groupCount(ProjectDiffKind.changed), 2);
    });

    test('geänderte Felder mit altem und neuem Wert', () {
      final kitchen = c.groups.first;
      expect(kitchen.name, 'Temperatur Küche');
      expect(kitchen.before!.name, 'Licht Küche');
      expect(kitchen.fields, const [
        ProjectFieldChange(ProjectField.name, 'Licht Küche', 'Temperatur Küche'),
        ProjectFieldChange(ProjectField.dpt, '1.001', '9.001'),
      ]);
      // Associations are compared as a set: same count, other object.
      expect(c.groups[1].fields, const [ProjectFieldChange(ProjectField.links, '1', '1')]);
      final removed = c.groups[2];
      expect(removed.after, isNull);
      expect(removed.name, 'Alt');
      expect(removed.entry.address, 0x0803);
    });

    test('Geräte: Produkt, Ort und Medium, Tunneladressen zählen nicht', () {
      expect(
        [for (final d in c.devices) (d.address, d.kind)],
        [(0x1101, ProjectDiffKind.changed), (0x1102, ProjectDiffKind.removed), (0x1104, ProjectDiffKind.added)],
      );
      expect(c.devices.first.fields, const [
        ProjectFieldChange(ProjectField.product, 'AKS-0816', 'AKS-1616'),
        ProjectFieldChange(ProjectField.location, 'Keller', 'HWR'),
        ProjectFieldChange(ProjectField.medium, 'TP', 'RF'),
      ]);
      expect(c.total, 7);
      expect(c.isEmpty, isFalse);
    });

    test('leere und fehlende Texte gelten als gleich', () {
      final a = GroupCatalog({1: _ga(1, 'A', path: '', description: null)});
      final b = GroupCatalog({1: _ga(1, 'A', path: null, description: '  ')});
      expect(compareCatalogs(a, b).isEmpty, isTrue);
    });

    test('gleicher Stand: keine Unterschiede', () {
      final same = compareCatalogs(_new, _new);
      expect(same.isEmpty, isTrue);
      expect(same.total, 0);
    });

    test('unabhängig von der Reihenfolge der Einträge', () {
      final shuffled = GroupCatalog(
        Map.fromEntries(_new.groups.entries.toList().reversed),
        devices: Map.fromEntries(_new.devices.entries.toList().reversed),
      );
      final again = compareCatalogs(_old, shuffled);
      expect([for (final d in again.groups) d.address], [for (final d in c.groups) d.address]);
      expect([for (final d in again.devices) d.address], [for (final d in c.devices) d.address]);
    });
  });

  group('compareProjectStates', () {
    test('Standardpaar: der Stand davor gegen den aktuellen', () {
      expect(defaultComparison(0), isNull);
      expect(defaultComparison(1), isNull);
      expect(defaultComparison(3), (older: 1, newer: 2));
    });

    test('beliebige zwei Stände, auch über einen dazwischen hinweg', () {
      final (states, current) = _three();
      expect(states.states, hasLength(3));
      final latest = compareProjectStates(states, current, 1, 2);
      expect([for (final d in latest.groups) (d.address, d.kind)], [(0x0806, ProjectDiffKind.added)]);
      expect(latest.devices, isEmpty);

      final all = compareProjectStates(states, current, 0, 2);
      expect((all.older, all.newer), (0, 2));
      expect([for (final d in all.groups) d.address], [0x0801, 0x0802, 0x0803, 0x0804, 0x0806]);
      expect(all.deviceCount(ProjectDiffKind.added), 1);
    });

    test('umgekehrte Reihenfolge ergibt denselben Vergleich', () {
      final (states, current) = _three();
      final forward = compareProjectStates(states, current, 0, 2);
      final backward = compareProjectStates(states, current, 2, 0);
      expect((backward.older, backward.newer), (0, 2));
      expect(
        [for (final d in backward.groups) (d.address, d.kind, "${d.fields}")],
        [for (final d in forward.groups) (d.address, d.kind, "${d.fields}")],
      );
    });

    test('derselbe Stand zweimal und nur ein Stand: leer', () {
      final (states, current) = _three();
      final same = compareProjectStates(states, current, 1, 1);
      expect(same.sameState, isTrue);
      expect(same.isEmpty, isTrue);

      final one = ProjectStates()..push(GroupCatalog.empty, _old, at: DateTime(2026));
      final single = compareProjectStates(one, _old, 0, 1);
      expect(single.sameState, isTrue);
      expect(single.isEmpty, isTrue);
      // Without any stored state (an installation that never replaced its project).
      expect(compareProjectStates(ProjectStates(), _old, 0, 1).isEmpty, isTrue);
    });

    test('Indizes außerhalb werden begrenzt', () {
      final (states, current) = _three();
      final c = compareProjectStates(states, current, -4, 99);
      expect((c.older, c.newer), (0, 2));
    });
  });

  group('Texte und PDF', () {
    test('Feldänderung in Worten', () {
      expect(
        projectFieldChangeText(const ProjectFieldChange(ProjectField.dpt, '1.001', '9.001')),
        'Datentyp: DPT 1.001 → DPT 9.001',
      );
      expect(
        projectFieldChangeText(const ProjectFieldChange(ProjectField.path, null, 'Licht')),
        'Gruppe: leer → Licht',
      );
      expect(
        projectFieldChangeText(const ProjectFieldChange(ProjectField.links, '2', '2')),
        'Verknüpfungen geändert (2)',
      );
      for (final f in ProjectField.values) {
        expect(projectFieldLabel(f), isNotEmpty);
      }
    });

    test('PDF mit Änderungen, ohne Änderungen und ohne Kundendaten', () async {
      final c = compareCatalogs(_old, _new, olderIndex: 0, newerIndex: 1);
      final pdf = await buildPdf(
        ProjectComparisonPdf(
          c,
          before: 'Von Anfang an · Haus 2024',
          after: 'Seit 01.03.2026 · Haus 2026',
          customer: 'Familie Muster',
          site: 'Hauptstr. 1\nKalkar',
          project: 'Haus',
        ),
      );
      expect(utf8.decode(pdf.sublist(0, 5)), '%PDF-');
      final empty = await buildPdf(ProjectComparisonPdf(compareCatalogs(_new, _new), before: 'a', after: 'b'));
      expect(utf8.decode(empty.sublist(0, 5)), '%PDF-');
    });
  });
}
