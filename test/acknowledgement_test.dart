import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/demo_tunnel.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/knx/telegram.dart';
import 'package:knx_monitor/model/acknowledgement.dart';
import 'package:knx_monitor/model/analysis.dart';
import 'package:knx_monitor/model/annotation.dart';
import 'package:knx_monitor/model/company.dart';
import 'package:knx_monitor/model/ets_tasks.dart';
import 'package:knx_monitor/model/findings.dart';
import 'package:knx_monitor/model/recording.dart';
import 'package:knx_monitor/model/service_report.dart';
import 'package:knx_monitor/model/telegram_log.dart';
import 'package:knx_monitor/platform/storage.dart';

import 'memory_storage.dart';

void main() {
  final when = DateTime(2026, 11, 30, 9, 15);
  final status = parseGroup('1/4/2')!;
  final light = parseGroup('1/1/1')!;
  final knxd = parseIndividual('1.1.250')!;
  final aktor = parseIndividual('1.1.5')!;

  late MemoryStorage storage;
  setUp(() {
    storage = MemoryStorage();
    AppStorage.instance = storage;
    AnnotationStore.instance
      ..debugReset()
      ..storage = () => storage;
  });
  tearDown(CompanyStore.instance.debugReset);

  Acknowledgement ack(HintKind kind, {int? group, int? device, String reason = 'gewollt'}) =>
      Acknowledgement.now(kind, group: group, device: device, reason: reason, now: when);

  group('Acknowledgement', () {
    test('JSON is a comment entry with an ack object', () {
      CompanyStore.instance.company = const Company(name: 'Elektro Muster', technician: 'Daniel');
      final a = ack(HintKind.unusualHop, device: knxd, reason: '  Uhrzeit von knxd über Tunnel  ');
      final j = a.toJson();
      expect(j['note'], 'Uhrzeit von knxd über Tunnel');
      expect(j['t'], when.microsecondsSinceEpoch);
      expect(j['ack'], {'kind': 'unusualHop', 'd': knxd, 'by': 'Daniel'});
      // An older app reads it as a comment.
      final old = Annotation.fromJson(jsonDecode(jsonEncode(j)) as Map<String, Object?>);
      expect(old.note, 'Uhrzeit von knxd über Tunnel');
      final back = Acknowledgement.fromJson(jsonDecode(jsonEncode(j)) as Map<String, Object?>);
      expect(back, a);
      expect(back.kind, HintKind.unusualHop);
      expect(back.by, 'Daniel');
    });

    test('without a technician no author', () {
      expect(ack(HintKind.withoutSender, group: status).by, isNull);
      expect(ack(HintKind.withoutSender, group: status).toJson()['ack'], {'kind': 'withoutSender', 'g': status});
    });

    test('scope follows the kind: device kinds drop the group and vice versa', () {
      final onDevice = ack(HintKind.unknownDevice, group: light, device: knxd);
      expect(onDevice.group, isNull);
      expect(onDevice.device, knxd);
      final onGroup = ack(HintKind.sizeMismatch, group: light, device: knxd);
      expect(onGroup.group, light);
      expect(onGroup.device, isNull);
    });
  });

  group('Acknowledgements', () {
    test('matches kind and address only', () {
      final acks = Acknowledgements([
        ack(HintKind.withoutSender, group: status),
        ack(HintKind.unusualHop, device: knxd),
      ]);
      expect(acks.covers(HintKind.withoutSender, group: status), isTrue);
      expect(acks.covers(HintKind.withoutSender, group: light), isFalse);
      expect(acks.covers(HintKind.withoutReceiver, group: status), isFalse);
      // A device kind is looked up by the device, whatever group is passed.
      expect(acks.covers(HintKind.unusualHop, group: light, device: knxd), isTrue);
      expect(acks.covers(HintKind.unusualHop, group: light, device: aktor), isFalse);
      // A group kind ignores the device.
      expect(acks.covers(HintKind.withoutSender, group: status, device: aktor), isTrue);
    });

    test('package findings have no address', () {
      final acks = Acknowledgements([ack(HintKind.peakLoad)]);
      expect(acks.covers(HintKind.peakLoad), isTrue);
      expect(acks.covers(HintKind.logErrors), isFalse);
      expect(HintKind.peakLoad.inPackage, isTrue);
      expect(HintKind.incomplete.inPackage, isFalse);
    });
  });

  group('AnnotationStore', () {
    test('round trip next to comments', () async {
      final store = AnnotationStore.instance;
      await store.add(Annotation(id: 'c1', time: when, note: 'Licht flackert'));
      await store.acknowledge(ack(HintKind.withoutSender, group: status, reason: 'Visu schreibt'));
      final text = storage.files['annotations.json']!;
      expect((jsonDecode(text) as List).length, 2);

      store.debugReset();
      await store.load();
      expect(store.all.map((a) => a.note), ['Licht flackert']);
      expect(store.acknowledgementList.single.reason, 'Visu schreibt');
      expect(store.acknowledgements.covers(HintKind.withoutSender, group: status), isTrue);
    });

    test('older file without acknowledgements loads as before', () async {
      storage.files['annotations.json'] = jsonEncode([
        {'id': 'a', 't': when.microsecondsSinceEpoch, 'note': 'alt'},
      ]);
      await AnnotationStore.instance.load();
      expect(AnnotationStore.instance.all.single.note, 'alt');
      expect(AnnotationStore.instance.acknowledgementList, isEmpty);
      expect(AnnotationStore.instance.acknowledgements.isEmpty, isTrue);
    });

    test('acknowledging again replaces, withdraw removes', () async {
      final store = AnnotationStore.instance;
      await store.acknowledge(ack(HintKind.withoutSender, group: status, reason: 'erst'));
      await store.acknowledge(ack(HintKind.withoutSender, group: status, reason: 'dann'));
      await store.acknowledge(ack(HintKind.withoutReceiver, group: status));
      expect(store.acknowledgementList, hasLength(2));
      expect(store.acknowledgements.of(HintKind.withoutSender, group: status)!.reason, 'dann');

      await store.withdraw(store.acknowledgements.of(HintKind.withoutSender, group: status)!);
      expect(store.acknowledgements.covers(HintKind.withoutSender, group: status), isFalse);
      expect(store.acknowledgements.covers(HintKind.withoutReceiver, group: status), isTrue);
      store.debugReset();
      await store.load();
      expect(store.acknowledgementList.single.kind, HintKind.withoutReceiver);
    });

    test('a kind from a newer app survives a save', () async {
      storage.files['annotations.json'] = jsonEncode([
        {
          'id': 'n',
          't': when.microsecondsSinceEpoch,
          'note': 'neu',
          'ack': {'kind': 'somethingNew', 'g': status},
        },
      ]);
      final store = AnnotationStore.instance;
      await store.load();
      expect(store.acknowledgementList.single.kind, isNull);
      await store.add(Annotation(id: 'c', time: when, note: 'x'));
      final saved = jsonDecode(storage.files['annotations.json']!) as List;
      expect(saved.whereType<Map<String, Object?>>().where((e) => e['ack'] != null).single['ack'], {
        'kind': 'somethingNew',
        'g': status,
      });
    });

    test('an older app that saved the file without `ack` keeps the acknowledgement', () async {
      final store = AnnotationStore.instance;
      await store.acknowledge(ack(HintKind.neverSeen, group: light, reason: 'Reserve'));
      await store.acknowledge(ack(HintKind.unknownDevice, device: aktor, reason: 'Testgerät'));
      await store.acknowledge(ack(HintKind.connectionError));
      // What an older app writes back: only the comment fields.
      final saved = jsonDecode(storage.files['annotations.json']!) as List;
      storage.files['annotations.json'] = jsonEncode([
        for (final e in saved.cast<Map<String, Object?>>()) Annotation.fromJson(e).toJson(),
        {'id': 'c1', 't': when.microsecondsSinceEpoch, 'note': 'Kommentar vom alten Gerät'},
      ]);
      store.debugReset();
      await store.load();
      expect(store.all.map((a) => a.note), ['Kommentar vom alten Gerät']);
      expect(store.acknowledgements.of(HintKind.neverSeen, group: light)!.reason, 'Reserve');
      expect(store.acknowledgements.of(HintKind.unknownDevice, device: aktor)!.reason, 'Testgerät');
      expect(store.acknowledgementList, hasLength(3));
    });

    test('an acknowledgement with an id of the first version gets a stable id on load', () async {
      final store = AnnotationStore.instance;
      // As written by the first version: the bare time as id.
      storage.files['annotations.json'] = jsonEncode([
        {
          'id': when.microsecondsSinceEpoch.toRadixString(36),
          't': when.microsecondsSinceEpoch,
          'note': 'Reserve',
          'ack': {'kind': 'neverSeen', 'g': light},
        },
      ]);
      store.debugReset();
      await store.load();
      expect(store.acknowledgementList.single.hasStableId, isTrue);
      // Written back at once: an older app that drops `ack` now leaves it recognisable.
      final saved = (jsonDecode(storage.files['annotations.json']!) as List).cast<Map<String, Object?>>();
      storage.files['annotations.json'] = jsonEncode([for (final e in saved) Annotation.fromJson(e).toJson()]);
      store.debugReset();
      await store.load();
      expect(store.all, isEmpty);
      expect(store.acknowledgements.of(HintKind.neverSeen, group: light)!.reason, 'Reserve');
    });

    test('in the sample house acknowledgements stay in memory', () async {
      final store = AnnotationStore.instance;
      await store.acknowledge(ack(HintKind.withoutSender, group: status, reason: 'echt'));
      final before = storage.files['annotations.json'];
      DemoTunnel.active = true;
      addTearDown(() => DemoTunnel.active = false);
      expect(store.acknowledgementList, isEmpty, reason: 'die Anlage gilt nicht für das Demo-Haus');
      await store.acknowledge(ack(HintKind.neverSeen, group: light, reason: 'Demo'));
      expect(store.acknowledgements.covers(HintKind.neverSeen, group: light), isTrue);
      expect(storage.files['annotations.json'], before);
      DemoTunnel.active = false;
      expect(store.acknowledgements.covers(HintKind.neverSeen, group: light), isFalse);
      expect(store.acknowledgementList.single.reason, 'echt');
    });

    test('notifies listeners', () async {
      var calls = 0;
      void listener() => calls++;
      AnnotationStore.instance.addListener(listener);
      addTearDown(() => AnnotationStore.instance.removeListener(listener));
      final a = ack(HintKind.neverSeen, group: light);
      await AnnotationStore.instance.acknowledge(a);
      await AnnotationStore.instance.withdraw(a);
      expect(calls, 2);
    });
  });

  group('telegram analysis', () {
    setUp(() {
      CatalogStore.instance.catalog = GroupCatalog({
        light: GroupInfo(address: light, name: 'Licht', dpt: const Dpt(1, 1)),
      });
    });
    tearDown(() => CatalogStore.instance.catalog = GroupCatalog.empty);

    Telegram hop(int source, int ga) => Telegram(
      time: when,
      source: source,
      destination: ga,
      type: TelegramType.write,
      data: Uint8List.fromList([1]),
      isSmall: true,
      hopCount: 5,
    );

    test('acknowledged issues drop out unless asked for', () async {
      final log = TelegramLog();
      final t = hop(knxd, light);
      expect(issuesOf(t, log), contains(TelegramIssue.unusualHop));
      await AnnotationStore.instance.acknowledge(ack(HintKind.unusualHop, device: knxd));
      expect(issuesOf(t, log), isNot(contains(TelegramIssue.unusualHop)));
      expect(issuesOf(t, log, includeAcknowledged: true), contains(TelegramIssue.unusualHop));
      // Another sender with the same address still gets the hint: scope is the device.
      expect(issuesOf(hop(aktor, light), log), contains(TelegramIssue.unusualHop));

      // A foreign diagnostics package: this installation's acknowledgements say nothing there.
      AnnotationStore.instance.foreignOpen = true;
      addTearDown(() => AnnotationStore.instance.foreignOpen = false);
      expect(issuesOf(t, log), contains(TelegramIssue.unusualHop));
      AnnotationStore.instance.foreignOpen = false;
      expect(issuesOf(t, log), isNot(contains(TelegramIssue.unusualHop)));
    });

    test('unknown address acknowledged in the analysis is the same hint as in the project check', () async {
      final unknown = parseGroup('7/7/7')!;
      final t = hop(aktor, unknown);
      expect(issuesOf(t, TelegramLog()), contains(TelegramIssue.unknownAddress));
      await AnnotationStore.instance.acknowledge(ack(TelegramIssue.unknownAddress.kind, group: unknown));
      expect(issuesOf(t, TelegramLog()), isNot(contains(TelegramIssue.unknownAddress)));
      expect(TelegramIssue.unknownAddress.kind, HintKind.unknownAddress);
    });

    test('every issue has a kind that is not a package finding', () {
      for (final i in TelegramIssue.values) {
        expect(i.kind.inPackage, isFalse, reason: i.name);
      }
      expect(TelegramIssue.unknownDevice.kind.onDevice, isTrue);
      expect(TelegramIssue.unusualHop.kind.onDevice, isTrue);
      expect(TelegramIssue.sizeMismatch.kind.onDevice, isFalse);
    });
  });

  group('diagnostic package findings', () {
    Recording package() => Recording(
      id: 'p',
      name: 'Paket',
      started: when,
      ended: when.add(const Duration(minutes: 5)),
      telegrams: const [],
      diagnostics: {
        'technical': {
          'connection': {'state': 'disconnected'},
          'app': {'mode': 'debug'},
        },
      },
    );

    test('split by acknowledgements stored in the package', () {
      final r = package();
      final findings = findingsOf(r);
      expect(findings.map((f) => f.kind), containsAll([HintKind.connectionState, HintKind.buildMode]));

      setPackageAcknowledgement(r, ack(HintKind.connectionState, reason: 'Gateway war aus'));
      final split = splitFindings(r, findingsOf(r));
      expect(split.open.map((f) => f.kind), isNot(contains(HintKind.connectionState)));
      expect(split.acknowledged.single.$2.reason, 'Gateway war aus');

      // Survives the recording's JSON.
      final back = Recording.fromJson(jsonDecode(jsonEncode(r.toJson())) as Map<String, Object?>);
      expect(packageAcknowledgements(back).covers(HintKind.connectionState), isTrue);

      setPackageAcknowledgement(back, ack(HintKind.connectionState), withdraw: true);
      expect(packageAcknowledgements(back).isEmpty, isTrue);
    });

    test('service report lists acknowledged findings as information with the reason', () {
      final r = package();
      final before = buildServiceEvidence(r, null).findings.where((l) => l.title.isNotEmpty).toList();
      expect(before.any((l) => l.level == ServiceLevel.watch), isTrue);
      setPackageAcknowledgement(r, ack(HintKind.connectionState, reason: 'Gateway war aus'));
      final after = buildServiceEvidence(r, null).findings;
      final line = after.singleWhere((l) => l.detail.contains('Gateway war aus'));
      expect(line.level, ServiceLevel.info);
      expect(line.detail, contains('i.O.'));
    });
  });

  group('ETS tasks', () {
    GroupCatalog project() {
      final sender = GroupInfo(
        address: status,
        name: 'Licht Status',
        links: [GroupLink(device: aktor, text: 'Kanal A', flags: const ComFlags(write: true))],
      );
      return GroupCatalog(
        {status: sender},
        devices: {
          aktor: DeviceInfo(address: aktor, name: 'Aktor'),
          knxd: DeviceInfo(address: knxd, name: 'Binäreingang'),
        },
      );
    }

    test('acknowledged hints are no tasks but listed with their acknowledgement', () {
      final plain = EtsTasks.of(project(), const {});
      expect(plain.devices.keys, containsAll([aktor, knxd]));
      expect(plain.acknowledged, isEmpty);

      final acks = Acknowledgements([
        ack(HintKind.deviceWithoutLinks, device: knxd, reason: 'Reserve'),
        ack(HintKind.statusWithoutTransmit, group: status, reason: 'Rückmeldung per Visu'),
      ]);
      final tasks = EtsTasks.of(project(), const {}, acknowledgements: acks);
      expect(tasks.devices.containsKey(knxd), isFalse);
      expect([
        for (final t in tasks.devices[aktor] ?? const <EtsTask>[]) t.kind,
      ], isNot(contains(EtsTaskKind.statusWithoutTransmit)));
      expect(
        {for (final (t, a) in tasks.acknowledged) (t.kind, a.reason)},
        containsAll({
          (EtsTaskKind.deviceWithoutLinks, 'Reserve'),
          (EtsTaskKind.statusWithoutTransmit, 'Rückmeldung per Visu'),
        }),
      );
    });

    test('kinds map to project check hints', () {
      expect(EtsTaskKind.noName.hintKind, HintKind.incomplete);
      expect(EtsTaskKind.noDpt.hintKind, HintKind.incomplete);
      expect(EtsTaskKind.dpt.hintKind, isNull);
      expect(EtsTaskKind.crowdedLine.hintKind!.onDevice, isTrue);
      expect(
        const EtsTask(
          EtsTaskKind.crowdedLine,
          line: 0x11,
        ).acknowledgementIn(Acknowledgements([ack(HintKind.crowdedLine, device: 0x1100)])),
        isNotNull,
      );
    });
  });
}
