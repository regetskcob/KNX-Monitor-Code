import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/demo_tunnel.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/knx/telegram.dart';
import 'package:knx_monitor/model/device_art.dart';
import 'package:knx_monitor/model/device_channels.dart';
import 'package:knx_monitor/model/history_store.dart';
import 'package:knx_monitor/model/history_window.dart';
import 'package:knx_monitor/model/plan.dart';
import 'package:knx_monitor/model/project_check.dart';
import 'package:knx_monitor/model/switch_cycles.dart';
import 'package:knx_monitor/model/telegram_log.dart';
import 'package:knx_monitor/ui/switch_cycles_screen.dart';

import 'window.dart';

int ga(String s) => parseGroup(s)!;
final aktor = parseIndividual('1.1.10')!;
final dimmer = parseIndividual('1.1.11')!;
final taster = parseIndividual('1.1.20')!;
final logik = parseIndividual('1.1.30')!;
final _t0 = DateTime(2026, 11, 2, 6);

Telegram bit(
  String dest,
  int value, {
  Duration at = Duration.zero,
  TelegramType type = TelegramType.write,
  bool outgoing = false,
}) => Telegram(
  time: _t0.add(at),
  source: taster,
  destination: ga(dest),
  type: type,
  data: type == TelegramType.read ? Uint8List(0) : Uint8List.fromList([value]),
  isSmall: true,
  outgoing: outgoing,
);

/// Something else on the bus, so the observed time runs on.
Telegram noise(Duration at) => Telegram(
  time: _t0.add(at),
  source: taster,
  destination: ga('7/0/0'),
  type: TelegramType.write,
  data: Uint8List.fromList([0, 0]),
  isSmall: false,
);

GroupInfo g(String a, String name, Dpt dpt, List<(int, String, bool)> links) => GroupInfo(
  address: ga(a),
  name: name,
  dpt: dpt,
  links: [for (final (device, text, sends) in links) GroupLink(device: device, text: text, sends: sends)],
);

/// Switch actuator with A (command + status), B (command + central, no
/// status), C (lock only besides its command), a dimmer, a push button and a
/// logic module.
GroupCatalog catalog() => GroupCatalog(
  {
    for (final x in [
      g('1/0/1', 'Küche Decke Schalten', const Dpt(1, 1), [
        (aktor, 'Kanal A – Schalten', false),
        (taster, 'Taste 1 – Schalten', true),
      ]),
      g('1/4/1', 'Küche Decke Status', const Dpt(1, 1), [(aktor, 'Kanal A – Status', true)]),
      g('1/0/2', 'Flur Licht Schalten', const Dpt(1, 1), [(aktor, 'Kanal B – Schalten', false)]),
      g('1/0/9', 'Licht Zentral Aus', const Dpt(1, 1), [
        (aktor, 'Kanal B – Zentral', false),
        (aktor, 'Kanal C – Zentral', false),
      ]),
      g('1/0/3', 'Bad Lüfter Schalten', const Dpt(1, 1), [(aktor, 'Kanal C – Schalten', false)]),
      g('1/5/3', 'Bad Lüfter Sperre', const Dpt(1, 1), [(aktor, 'Kanal C – Sperre', false)]),
      g('2/0/1', 'Wohnen Dimmen Schalten', const Dpt(1, 1), [(dimmer, 'Kanal A – Schalten', false)]),
      g('2/1/1', 'Wohnen Dimmwert', const Dpt(5, 1), [(dimmer, 'Kanal A – Dimmwert', false)]),
      g('5/0/1', 'Logik Eingang', const Dpt(1, 1), [(logik, 'Kanal 1 – Eingang', false)]),
      g('7/0/0', 'Außen Temperatur', const Dpt(9, 1), const []),
    ])
      x.address: x,
  },
  devices: {
    aktor: DeviceInfo(address: aktor, name: 'Schaltaktor UV1', product: 'SA 8 Schaltaktor 8-fach'),
    dimmer: DeviceInfo(address: dimmer, name: 'Dimmaktor UV1', product: 'Universal-Dimmaktor 4-fach'),
    taster: DeviceInfo(address: taster, name: 'Taster Küche', product: 'Glastaster II 4-fach'),
    logik: DeviceInfo(address: logik, name: 'Logik', product: 'Logikmodul'),
  },
);

/// The live capture of the own installation: the long-term history belongs to it.
class LiveLog extends TelegramLog {
  @override
  bool get live => true;
}

/// History reader whose [broken] days fail like a lost connection.
class BrokenHistory extends FakeHistory {
  BrokenHistory(super.byDay, this.broken, {super.recorded});

  final Set<DateTime> broken;

  @override
  Future<List<Telegram>> telegrams(HistoryDay day) async =>
      broken.contains(day.date) ? throw const FileSystemException('connection lost') : super.telegrams(day);
}

/// Live log whose telegrams cannot be taken the first time (an unexpected failure while counting).
class FlakyLog extends LiveLog {
  var _failed = false;

  @override
  List<Telegram> get log {
    if (_failed) return super.log;
    _failed = true;
    throw StateError('not ready');
  }
}

/// History reader from memory.
class FakeHistory implements HistoryReader {
  FakeHistory(this.byDay, {this.recorded = Coverage.unknown});

  final Map<DateTime, List<Telegram>> byDay;

  /// What [coverage] answers.
  final Coverage recorded;

  @override
  Future<Coverage> coverage(DateTime from, DateTime to) async => recorded;

  @override
  Future<List<HistoryDay>> days() async => [for (final d in byDay.keys) HistoryDay(d, 'history/$d', 0)];

  @override
  Future<List<Telegram>> telegrams(HistoryDay day) async => byDay[day.date]!;
}

void main() {
  setUp(() => CatalogStore.instance.catalog = catalog());
  tearDown(() => CatalogStore.instance.catalog = GroupCatalog.empty);

  CycleSource source(String label) =>
      cycleSourcesOf(aktor, channelsOf(aktor, CatalogStore.instance.catalog)).firstWhere((s) => s.label == label);

  group('Welche Kanäle zählen', () {
    test('Status vor Befehl, mehrere Befehlsadressen ohne Status, keine Sperre', () {
      final sources = cycleSourcesOf(aktor, channelsOf(aktor, CatalogStore.instance.catalog));
      expect(sources.map((s) => s.label), ['A', 'B', 'C']);
      expect(sources[0].addresses, [ga('1/4/1')]);
      expect(sources[0].fromStatus, isTrue);
      expect(sources[1].addresses.toSet(), {ga('1/0/2'), ga('1/0/9')});
      expect(sources[1].fromStatus, isFalse);
      expect(sources[0].title, 'Küche Decke', reason: 'aus den Namen der Gruppenadressen');
      expect(sources[2].addresses, isNot(contains(ga('1/5/3'))), reason: 'die Sperre ist nicht die Last');
      expect(sources.every((s) => s.contact == ContactKind.relay), isTrue);
    });

    test('Taster, Dimmer und Logik zählen nicht', () {
      final c = CatalogStore.instance.catalog;
      expect(cycleSourcesOf(taster, channelsOf(taster, c)), isEmpty, reason: 'sendet nur');
      expect(cycleSourcesOf(dimmer, channelsOf(dimmer, c)), isEmpty, reason: 'Dimmkanal');
      expect(cycleSourcesOf(logik, channelsOf(logik, c)), isEmpty, reason: 'kein Aktor');
    });

    test('Elektronischer Schaltaktor: gezählt, aber ohne Relaisverschleiß', () {
      final c = catalog();
      CatalogStore.instance.catalog = GroupCatalog(
        c.groups,
        devices: {
          ...c.devices,
          aktor: DeviceInfo(address: aktor, name: 'Aktor', product: 'Elektronischer Schaltaktor 4-fach'),
        },
      );
      final sources = cycleSourcesOf(aktor, channelsOf(aktor, CatalogStore.instance.catalog));
      expect(sources, isNotEmpty);
      expect(sources.every((s) => s.contact == ContactKind.electronic), isTrue);
      final counter = CycleCounter(sources)
        ..add([for (var i = 0; i < 200; i++) bit('1/4/1', i.isEven ? 1 : 0, at: Duration(hours: i))]);
      final a = counter.result.first;
      expect(a.lifeYears, isNull);
      expect(a.hint, isNull, reason: 'stündlich ist kein Flattern, und ohne Relais kein Verschleiß');
    });
  });

  group('Zählen', () {
    test('Wechsel zählen, gleiche Werte nicht, der erste Wert nicht', () {
      final counter = CycleCounter([source('A')])
        ..add([
          bit('1/4/1', 1),
          bit('1/4/1', 1, at: const Duration(minutes: 1)),
          bit('1/4/1', 0, at: const Duration(minutes: 2)),
          bit('1/4/1', 0, at: const Duration(minutes: 3)),
          bit('1/4/1', 1, at: const Duration(minutes: 4)),
          // Leseanfrage ohne Wert und Antwort mit gleichem Wert ändern nichts.
          bit('1/4/1', 0, at: const Duration(minutes: 5), type: TelegramType.read),
          bit('1/4/1', 1, at: const Duration(minutes: 6), type: TelegramType.response),
        ]);
      final a = counter.result.single;
      expect(a.transitions, 2);
      expect(a.last, _t0.add(const Duration(minutes: 4)));
      expect(a.observed, const Duration(minutes: 6));
    });

    test('Mehrere Adressen je Kanal: ein gemeinsamer Zustand, Zentral-Aus trifft zwei Kanäle', () {
      final counter = CycleCounter([source('B'), source('C')])
        ..add([
          bit('1/0/2', 1),
          bit('1/0/3', 1, at: const Duration(minutes: 1)),
          // Zentral aus: beide schalten.
          bit('1/0/9', 0, at: const Duration(minutes: 2)),
          // Noch einmal aus über die Einzeladresse: schon aus, zählt nicht.
          bit('1/0/2', 0, at: const Duration(minutes: 3)),
          bit('1/0/2', 1, at: const Duration(minutes: 4)),
        ]);
      final [b, c] = counter.result;
      expect(b.transitions, 2);
      expect(c.transitions, 1);
    });

    test('Lücke: Zeit zählt nicht, der Zustand danach ist unbekannt', () {
      final counter = CycleCounter([source('A')])
        ..add([
          bit('1/4/1', 1),
          bit('1/4/1', 0, at: const Duration(hours: 1)),
          // Sieben Stunden nichts auf dem ganzen Bus: App aus.
          bit('1/4/1', 1, at: const Duration(hours: 8)),
          bit('1/4/1', 0, at: const Duration(hours: 9)),
        ]);
      final a = counter.result.single;
      expect(a.transitions, 2, reason: 'der Wechsel über die Lücke ist nicht gesehen');
      expect(a.observed, const Duration(hours: 2));
    });

    test('Kurzer Verlauf: kein Durchschnitt, keine Hochrechnung, kein Verschleißhinweis', () {
      final counter = CycleCounter([source('A')])
        ..add([for (var i = 0; i < 15; i++) bit('1/4/1', i.isEven ? 1 : 0, at: Duration(minutes: i * 30))]);
      final a = counter.result.single;
      expect(a.transitions, 14);
      expect((a.projectable, a.perDay, a.perYear, a.lifeYears, a.hint), (false, null, null, null, null));
    });

    test('Hochrechnung und Lebensdauer ab einem Tag', () {
      // 48 Wechsel am Tag über zwei Tage.
      final counter = CycleCounter([source('A')])
        ..add([for (var i = 0; i <= 96; i++) bit('1/4/1', i.isEven ? 1 : 0, at: Duration(minutes: i * 30))]);
      final a = counter.result.single;
      expect(a.transitions, 96);
      expect(a.perDay, closeTo(48, 0.001));
      expect(a.perYear, closeTo(48 * 365, 0.01));
      expect(a.lifeYears, closeTo(CycleRules.relayLife / (48 * 365), 0.001));
      expect(a.hint, isNull, reason: 'gut fünf Jahre: kein Hinweis');
    });

    test('Verschleiß: so oft, dass die Lebensdauer keine drei Jahre reicht', () {
      // 120 Wechsel am Tag, gleichmäßig: kein Flattern, aber Verschleiß.
      final counter = CycleCounter([source('A')])
        ..add([for (var i = 0; i <= 240; i++) bit('1/4/1', i.isEven ? 1 : 0, at: Duration(minutes: i * 12))]);
      final a = counter.result.single;
      expect(a.perDay, closeTo(120, 0.001));
      expect(a.lifeYears!, lessThan(CycleRules.lifeWarnYears));
      expect(a.hint, CycleHintKind.heavy);
    });

    test('Flattern: viele Wechsel in wenigen Minuten, auch in kurzem Verlauf', () {
      final counter = CycleCounter([source('A')])
        ..add([
          bit('1/4/1', 0),
          for (var i = 1; i <= 30; i++) bit('1/4/1', i.isOdd ? 1 : 0, at: Duration(hours: 1, seconds: i * 10)),
          noise(const Duration(hours: 2)),
        ]);
      final a = counter.result.single;
      expect(a.burst!.count, greaterThanOrEqualTo(CycleRules.burstCount));
      expect(a.burst!.at, _t0.add(const Duration(hours: 1, seconds: 10)));
      expect(a.hint, CycleHintKind.flapping);
    });
  });

  group('Befunde Dezember 2026', () {
    GroupInfo linked(String a, String name, Dpt dpt, List<(int device, int object, String text, bool sends)> links) =>
        GroupInfo(
          address: ga(a),
          name: name,
          dpt: dpt,
          links: [
            for (final (device, object, text, sends) in links)
              GroupLink(device: device, object: object, text: text, sends: sends),
          ],
        );

    test('Relaiskanäle mit Heiz oder Ventil im Namen zählen', () {
      CatalogStore.instance.catalog = GroupCatalog(
        {
          for (final x in [
            g('1/0/1', 'Bad Heizung schalten', const Dpt(1, 1), [(aktor, 'Kanal A – Schalten', false)]),
            g('1/0/2', 'Ventilator Bad', const Dpt(1, 1), [(aktor, 'Kanal B – Schalten', false)]),
            g('1/0/3', 'Jalousie Auf/Ab', const Dpt(1, 8), [(aktor, 'Kanal C – Auf/Ab', false)]),
          ])
            x.address: x,
        },
        devices: {aktor: DeviceInfo(address: aktor, name: 'Schaltaktor UV1', product: 'SA 8 Schaltaktor 8-fach')},
      );
      final sources = cycleSourcesOf(aktor, channelsOf(aktor, CatalogStore.instance.catalog));
      expect(sources.map((s) => s.label), ['A', 'B'], reason: 'C ist ein Jalousiekanal (1.008)');
      expect(sources.every((s) => s.contact == ContactKind.relay), isTrue);
    });

    test('Mehrere Statusadressen: nur die Schaltrückmeldung zählt', () {
      CatalogStore.instance.catalog = GroupCatalog(
        {
          for (final x in [
            g('1/0/1', 'Küche Decke Schalten', const Dpt(1, 1), [(aktor, 'Kanal A – Schalten', false)]),
            g('1/4/2', 'Küche Decke Status Überlast', const Dpt(1, 1), [(aktor, 'Kanal A – Status Überlast', true)]),
            g('1/4/1', 'Küche Decke Status Schalten', const Dpt(1, 1), [(aktor, 'Kanal A – Status Schalten', true)]),
          ])
            x.address: x,
        },
        devices: {aktor: DeviceInfo(address: aktor, name: 'Schaltaktor UV1', product: 'SA 8 Schaltaktor 8-fach')},
      );
      final a = cycleSourcesOf(aktor, channelsOf(aktor, CatalogStore.instance.catalog)).single;
      expect(a.addresses, [ga('1/4/1')]);
      final counter = CycleCounter([a])
        ..add([
          bit('1/4/1', 1),
          bit('1/4/2', 0, at: const Duration(minutes: 1)),
          bit('1/4/1', 1, at: const Duration(minutes: 2)),
          bit('1/4/2', 0, at: const Duration(minutes: 3)),
          bit('1/4/1', 1, at: const Duration(minutes: 4)),
        ]);
      expect(counter.result.single.transitions, 0, reason: 'das Relais hat nie geschaltet');
    });

    test('Zentraladresse ohne Kanalangabe: kein eigener Kanal, aber Befehl der Kanäle', () {
      CatalogStore.instance.catalog = GroupCatalog(
        {
          for (final x in [
            linked('1/0/1', 'Küche Decke Schalten', const Dpt(1, 1), [(aktor, 0, 'Schalten', false)]),
            linked('1/0/2', 'Flur Licht Schalten', const Dpt(1, 1), [(aktor, 5, 'Schalten', false)]),
            linked('1/0/9', 'Licht Zentral Ein/Aus', const Dpt(1, 1), [
              (aktor, 0, 'Schalten', false),
              (aktor, 5, 'Schalten', false),
            ]),
          ])
            x.address: x,
        },
        devices: {aktor: DeviceInfo(address: aktor, name: 'Schaltaktor UV1', product: 'SA 8 Schaltaktor 8-fach')},
      );
      final sources = cycleSourcesOf(aktor, channelsOf(aktor, CatalogStore.instance.catalog));
      expect(sources, hasLength(2));
      expect(sources.map((s) => s.title), isNot(contains(contains('Zentral'))));
      for (final s in sources) {
        expect(s.addresses, contains(ga('1/0/9')));
      }
      final kitchen = sources.firstWhere((s) => s.addresses.contains(ga('1/0/1')));
      final counter = CycleCounter([kitchen])
        ..add([
          bit('1/0/1', 1),
          bit('1/0/9', 0, at: const Duration(minutes: 1)),
          bit('1/0/1', 1, at: const Duration(minutes: 2)),
        ]);
      expect(counter.result.single.transitions, 2);
    });

    test('Gerätename mit Serverraum oder Dimmer schließt den Aktor nicht aus', () {
      final c = catalog();
      for (final info in [
        DeviceInfo(address: aktor, name: 'Schaltaktor Serverraum', product: 'SA 8 Schaltaktor 8-fach'),
        DeviceInfo(address: aktor, name: 'Schaltaktor neben Dimmer', product: 'SA 8 Schaltaktor 8-fach'),
        DeviceInfo(address: aktor, name: 'Aktor Serverraum'),
      ]) {
        CatalogStore.instance.catalog = GroupCatalog(c.groups, devices: {...c.devices, aktor: info});
        final sources = cycleSourcesOf(aktor, channelsOf(aktor, CatalogStore.instance.catalog));
        expect(sources, isNotEmpty, reason: info.name);
        expect(sources.every((s) => s.contact == ContactKind.relay), isTrue, reason: info.name);
      }
      // Ohne Produkt entscheidet der Name als ganzes Wort.
      CatalogStore.instance.catalog = GroupCatalog(
        c.groups,
        devices: {
          ...c.devices,
          aktor: DeviceInfo(address: aktor, name: 'Logik Server'),
        },
      );
      expect(cycleSourcesOf(aktor, channelsOf(aktor, CatalogStore.instance.catalog)), isEmpty);
    });

    test('Kurze Mithör-Pausen eines regen Busses zählen nicht als beobachtet', () {
      // Dreimal am Tag je 20 Minuten offen, dabei alle 10 s ein Telegramm.
      final counter = CycleCounter([source('A')])
        ..add([
          for (final start in const [Duration(hours: 2), Duration(hours: 6), Duration(hours: 11)])
            for (var i = 0; i < 120; i++) noise(start + Duration(seconds: i * 10)),
        ]);
      expect(counter.observed, lessThan(const Duration(hours: 1)));
    });

    test('Ein unlesbarer Verlaufstag: der Rest zählt, die Lücke wird genannt', () async {
      final day1 = DateTime(2026, 11, 2);
      final day2 = DateTime(2026, 11, 3);
      final day3 = DateTime(2026, 11, 4);
      final count = (await countCycles(
        sources: [source('A')],
        capture: const [],
        history: BrokenHistory(
          {
            day1: [bit('1/4/1', 0), bit('1/4/1', 1, at: const Duration(hours: 1))],
            day2: [bit('1/4/1', 0, at: const Duration(hours: 24))],
            day3: [bit('1/4/1', 0, at: const Duration(hours: 48)), bit('1/4/1', 1, at: const Duration(hours: 49))],
          },
          {day2},
        ),
      ))!;
      expect(count.days, 2);
      expect(count.unreadable, 1);
      expect(count.channels.single.transitions, 2);
    });
  });

  group('Belegte Aufzeichnung (Dezember 2026)', () {
    // Lebenszeichen sagen, wann aufgezeichnet wurde: Stille dazwischen ist ruhiger Bus.
    Coverage recorded({List<(Duration, Duration)> gaps = const [], bool lead = false}) => Coverage(
      since: _t0.subtract(const Duration(hours: 6)),
      leadKnown: lead,
      gaps: [for (final (a, b) in gaps) (from: _t0.add(a), to: _t0.add(b))],
    );

    test('Ruhige Nacht mit Lebenszeichen zählt voll, der Zustand bleibt', () {
      final counter = CycleCounter([source('A')], coverage: recorded())
        ..add([
          bit('1/4/1', 1),
          // Zwölf Stunden nichts auf dem Bus, die Aufzeichnung lief.
          bit('1/4/1', 0, at: const Duration(hours: 12)),
          bit('1/4/1', 1, at: const Duration(hours: 13)),
        ]);
      final a = counter.result.single;
      expect(a.transitions, 2, reason: 'der Wechsel über die ruhige Nacht ist gesehen');
      expect(a.observed, const Duration(hours: 13));
    });

    test('Lücke in den Lebenszeichen: ihre Zeit fehlt, der Zustand danach ist unbekannt', () {
      final counter =
          CycleCounter([
            source('A'),
          ], coverage: recorded(gaps: [(const Duration(hours: 2), const Duration(minutes: 150))]))..add([
            bit('1/4/1', 1),
            // Nur eine halbe Stunde nicht aufgezeichnet, mitten in vier Stunden Ruhe.
            bit('1/4/1', 0, at: const Duration(hours: 4)),
            bit('1/4/1', 1, at: const Duration(hours: 5)),
          ]);
      final a = counter.result.single;
      expect(a.transitions, 1, reason: 'über die Lücke kann ein Wechsel fehlen');
      expect(a.observed, const Duration(minutes: 270));
    });

    test('Ohne Belege bleibt die Schätzung aus der Stille', () {
      final counter = CycleCounter([source('A')])
        ..add([bit('1/4/1', 1), bit('1/4/1', 0, at: const Duration(hours: 12))]);
      expect(counter.result.single.transitions, 0);
      expect(counter.observed, Duration.zero);
    });

    test('Ruhige Zeit vor dem ersten und nach dem letzten Telegramm zählt mit', () async {
      final day = DateTime(2026, 11, 2);
      final count = (await countCycles(
        sources: [source('A')],
        capture: const [],
        history: FakeHistory({
          day: [bit('1/4/1', 1), bit('1/4/1', 0, at: const Duration(hours: 1))],
        }, recorded: recorded(lead: true)),
        clock: () => DateTime(2026, 11, 3),
      ))!;
      expect(count.observed, const Duration(hours: 24), reason: 'Mitternacht bis Mitternacht, aufgezeichnet');
    });

    test('Ein fehlender und ein unlesbarer Tag zählen nicht als beobachtet', () async {
      final day1 = DateTime(2026, 11, 2);
      final day3 = DateTime(2026, 11, 4);
      final day4 = DateTime(2026, 11, 5);
      final count = (await countCycles(
        sources: [source('A')],
        capture: const [],
        history: BrokenHistory(
          {
            day1: [bit('1/4/1', 1)],
            day3: [bit('1/4/1', 0, at: const Duration(hours: 48))],
            day4: [bit('1/4/1', 1, at: const Duration(hours: 72))],
          },
          {day3},
          recorded: recorded(lead: true),
        ),
        clock: () => DateTime(2026, 11, 6),
      ))!;
      expect(count.unreadable, 1);
      // Tag 1 und Tag 4 aufgezeichnet; Tag 2 fehlt, Tag 3 unlesbar.
      expect(count.observed, const Duration(hours: 48));
      expect(count.channels.single.transitions, 0, reason: 'über die Lücke ist der Zustand unbekannt');
    });
  });

  group('Verlauf', () {
    test('Tage aufsteigend, dann nur die neueren Telegramme der Aufzeichnung', () async {
      final day1 = DateTime(2026, 11, 2);
      final day2 = DateTime(2026, 11, 3);
      final history = FakeHistory({
        day2: [bit('1/4/1', 0, at: const Duration(hours: 20))],
        day1: [bit('1/4/1', 0), bit('1/4/1', 1, at: const Duration(hours: 1))],
      });
      final steps = <(int, int)>[];
      final count = (await countCycles(
        sources: [source('A')],
        capture: [
          // Schon im Verlauf: nicht doppelt.
          bit('1/4/1', 0, at: const Duration(hours: 20)),
          bit('1/4/1', 1, at: const Duration(hours: 21)),
        ],
        history: history,
        progress: (done, total) => steps.add((done, total)),
      ))!;
      expect(count.days, 2);
      expect(count.channels.single.transitions, 1 + 1, reason: '0→1 am ersten Tag, 0→1 aus der Aufzeichnung');
      expect(steps.last, (2, 2));
      expect(count.from, _t0);
      expect(count.to, _t0.add(const Duration(hours: 21)));
    });

    test('Abbrechen liefert nichts', () async {
      final history = FakeHistory({
        DateTime(2026, 11, 2): [bit('1/4/1', 0)],
      });
      final count = await countCycles(
        sources: [source('A')],
        capture: const [],
        history: history,
        cancelled: () => true,
      );
      expect(count, isNull);
    });
  });

  test('Projekt-Abgleich nennt flatternde Kanäle', () {
    final log = TelegramLog();
    addTearDown(log.dispose);
    log.add(bit('1/4/1', 0));
    for (var i = 1; i <= 30; i++) {
      log.add(bit('1/4/1', i.isOdd ? 1 : 0, at: Duration(seconds: i * 10)));
    }
    final check = ProjectCheck.of(log);
    expect(check.cycleHints.single.source.label, 'A');
    expect(check.cycleHints.single.hint, CycleHintKind.flapping);
  });

  test('Plus, wie Statistik und Strom und Last', () {
    expect(Feature.switchCycles.tier, Tier.plus);
    expect(Feature.switchCycles.tier, Feature.statistics.tier);
    expect(Feature.switchCycles.listed, isTrue);
  });

  test('Die Ansicht kann nichts anfragen: kein Tunnel, kein Senden', () {
    for (final file in ['lib/ui/switch_cycles_screen.dart', 'lib/model/switch_cycles.dart']) {
      final source = File(file).readAsStringSync();
      for (final banned in ['knx_tunnel', 'KnxTunnel', 'sendRead', 'groupRead', 'send_scheduler']) {
        expect(source.contains(banned), isFalse, reason: '$file: $banned');
      }
    }
  });

  group('Ansicht', () {
    late TelegramLog log;
    late FakeHistory history;

    setUp(() {
      log = LiveLog();
      // Zwei Tage Verlauf: A flattert einmal, B schaltet gleichmäßig, C selten.
      final day1 = DateTime(2026, 11, 2);
      final day2 = DateTime(2026, 11, 3);
      history = FakeHistory({
        day1: [
          bit('1/4/1', 0),
          for (var i = 1; i <= 30; i++) bit('1/4/1', i.isOdd ? 1 : 0, at: Duration(hours: 2, seconds: i * 10)),
          for (var i = 0; i < 24; i++) bit('1/0/2', i.isEven ? 1 : 0, at: Duration(hours: i, minutes: 5)),
          bit('1/0/3', 1, at: const Duration(hours: 3)),
          bit('1/0/3', 0, at: const Duration(hours: 4)),
        ],
        day2: [
          for (var i = 0; i < 24; i++) bit('1/0/2', i.isEven ? 1 : 0, at: Duration(hours: 24 + i, minutes: 5)),
          noise(const Duration(hours: 47, minutes: 50)),
        ],
      });
    });
    tearDown(() => log.dispose());

    /// Loads the artwork index for real first, as the other screen tests do: a load started
    /// under one test's fake clock would never finish in the next.
    Future<void> open(WidgetTester tester, Widget screen, Size size, {double textScale = 1}) async {
      await tester.runAsync(() => DeviceArtCatalog.instance.load());
      await pumpWindow(tester, screen, size, textScale: textScale);
    }

    Future<void> settle(WidgetTester tester) async {
      // The artwork catalog loads assets for real; the count runs on microtasks.
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }

    testWidgets('Kanäle mit Zahlen, Hinweis und sichtbarer Annahme', (tester) async {
      // Tall enough that the lazy list builds every channel.
      await open(tester, SwitchCyclesScreen(log: log, history: history), const Size(375, 2400));
      await settle(tester);
      expect(find.text('Küche Decke'), findsOneWidget);
      expect(find.textContaining('Schaltet in kurzer Folge: 30 Wechsel in 10 Minuten'), findsOneWidget);
      expect(find.textContaining('Angenommen: 100.000 Schaltspiele'), findsOneWidget);
      expect(find.textContaining('nach Rückmeldung'), findsOneWidget);
      expect(find.textContaining('nach Schaltbefehl'), findsNWidgets(2));
      expect(find.textContaining('am Tag'), findsWidgets);
      expect(find.textContaining('Lebensdauer reicht bei diesem Tempo'), findsWidgets);
    });

    testWidgets('Ohne Verlauf und mit kurzer Aufzeichnung: Hinweis statt Hochrechnung', (tester) async {
      log.add(bit('1/4/1', 0));
      log.add(bit('1/4/1', 1, at: const Duration(minutes: 30)));
      await open(tester, SwitchCyclesScreen(log: log, history: FakeHistory({})), phoneWindow);
      await settle(tester);
      expect(find.textContaining('Erst 30 min beobachtet'), findsOneWidget);
      expect(find.text('Für Durchschnitt und Hochrechnung zu kurz beobachtet'), findsOneWidget);
    });

    testWidgets('Unlesbarer Tag: Ergebnis mit Hinweis statt ewigem Lesen', (tester) async {
      await open(
        tester,
        SwitchCyclesScreen(log: log, history: BrokenHistory(history.byDay, {DateTime(2026, 11, 3)})),
        const Size(375, 2400),
      );
      await settle(tester);
      expect(find.text('Ein Tag des Verlaufs ließ sich nicht lesen und fehlt in der Zählung.'), findsOneWidget);
      expect(find.text('Küche Decke'), findsOneWidget);
    });

    testWidgets('Fehler beim Zählen: „Erneut versuchen“ zählt noch einmal', (tester) async {
      final flaky = FlakyLog();
      addTearDown(flaky.dispose);
      await open(tester, SwitchCyclesScreen(log: flaky, history: history), const Size(375, 2400));
      await settle(tester);
      expect(find.text('Erneut versuchen'), findsOneWidget);
      await tester.tap(find.text('Erneut versuchen'));
      await settle(tester);
      expect(find.text('Erneut versuchen'), findsNothing);
      expect(find.text('Küche Decke'), findsOneWidget);
    });

    testWidgets('Aufzeichnung und Demo-Haus lesen den Verlauf der Anlage nicht', (tester) async {
      final recording = TelegramLog()..add(bit('1/4/1', 0));
      addTearDown(recording.dispose);
      await open(tester, SwitchCyclesScreen(log: recording, history: history), const Size(375, 2400));
      await settle(tester);
      expect(find.textContaining('Schaltet in kurzer Folge'), findsNothing, reason: 'nur die eigenen Telegramme');
      expect(find.textContaining('Erst'), findsWidgets);
      DemoTunnel.active = true;
      addTearDown(() => DemoTunnel.active = false);
      await open(tester, SwitchCyclesScreen(log: log, history: history, key: UniqueKey()), const Size(375, 2400));
      await settle(tester);
      expect(find.textContaining('Schaltet in kurzer Folge'), findsNothing);
    });

    testWidgets('Nur ein Gerät, aus seinem Gerätefenster', (tester) async {
      await open(tester, SwitchCyclesScreen(log: log, device: dimmer, history: history), phoneWindow);
      await settle(tester);
      expect(find.text('Keine Relaiskanäle erkannt'), findsOneWidget);
    });

    testWidgets('Telefon, Tablet und breites Fenster ohne Überlauf, auch bei doppelter Schrift', (tester) async {
      for (final (size, scale) in [
        (phoneWindow, 1.0),
        (phoneWindow, 2.0),
        (const Size(800, 1000), 2.0),
        (wideWindow, 1.0),
      ]) {
        await open(
          tester,
          SwitchCyclesScreen(log: log, history: history),
          size,
          textScale: scale,
        );
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$size × $scale');
      }
      final columns = columnsOf(tester, find.textContaining('Kanal')).length;
      expect(columns, greaterThan(1), reason: 'breit: Kartenraster');
    });
  });
}
