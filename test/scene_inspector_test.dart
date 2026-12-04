import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/knx/telegram.dart';
import 'package:knx_monitor/model/cause_chain.dart';
import 'package:knx_monitor/model/history_store.dart';
import 'package:knx_monitor/model/history_window.dart';
import 'package:knx_monitor/model/scene_inspector.dart';
import 'package:knx_monitor/model/who_switched.dart';

int _ga(String s) => parseGroup(s)!;
int _pa(String s) => parseIndividual(s)!;

final _t0 = DateTime(2026, 11, 20, 20);

Telegram _t(int ms, String source, String ga, int value, {bool small = true, DateTime? at}) => Telegram(
  time: (at ?? _t0).add(Duration(milliseconds: ms)),
  source: _pa(source),
  destination: _ga(ga),
  type: TelegramType.write,
  data: Uint8List.fromList([value]),
  isSmall: small,
);

/// Byte value of a scene call: number 1–64, bit 7 for teach-in.
Telegram _scene(int ms, int number, {bool learn = false, String ga = '0/0/1', DateTime? at}) =>
    _t(ms, '1.1.200', ga, (number - 1) | (learn ? 0x80 : 0), small: false, at: at);

GroupLink _send(String pa) => GroupLink(device: _pa(pa), sends: true);
GroupLink _hear(String pa) => GroupLink(device: _pa(pa));

/// Scene address 0/0/1 (DPT 18.001) heard by three actuators 1.1.10–12, each with
/// command 1/1/i and status 1/4/i. A presence detector 1.1.60 feeds a logic
/// 1.1.150 that switches 1/1/9.
final _catalog = GroupCatalog({
  for (final g in [
    GroupInfo(
      address: _ga('0/0/1'),
      name: 'Szene Wohnen',
      dpt: const Dpt(18, 1),
      links: [_send('1.1.200'), for (var i = 0; i < 3; i++) _hear('1.1.${10 + i}')],
    ),
    for (var i = 0; i < 3; i++) ...[
      GroupInfo(
        address: _ga('1/1/$i'),
        name: 'WZ L0$i Schalten',
        dpt: const Dpt(1, 1),
        links: [_hear('1.1.${10 + i}')],
      ),
      GroupInfo(
        address: _ga('1/4/$i'),
        name: 'WZ L0$i Rückmeldung Schalten',
        dpt: const Dpt(1, 1),
        links: [_send('1.1.${10 + i}')],
      ),
    ],
    GroupInfo(
      address: _ga('8/0/0'),
      name: 'Flur Präsenz',
      dpt: const Dpt(1, 18),
      links: [_send('1.1.60'), _hear('1.1.150')],
    ),
    GroupInfo(
      address: _ga('1/1/9'),
      name: 'Flur Licht',
      dpt: const Dpt(1, 1),
      links: [_send('1.1.150'), _hear('1.1.19')],
    ),
  ])
    g.address: g,
});

/// One recall of scene [number] at [ms] with the given actuators reporting [value].
List<Telegram> _recall(int ms, int number, {List<int> actuators = const [0, 1, 2], int value = 1}) => [
  _scene(ms, number),
  for (final i in actuators) _t(ms + 120 + 40 * i, '1.1.${10 + i}', '1/4/$i', value),
];

void main() {
  group('Szenennummer und Lernen-Bit', () {
    test('18.001: Nummer und Bit 7', () {
      expect(SceneInspector.decode(_scene(0, 3), const Dpt(18, 1)), (scene: 3, learn: false));
      expect(SceneInspector.decode(_scene(0, 64, learn: true), const Dpt(18, 1)), (scene: 64, learn: true));
    });

    test('17.001 kennt kein Lernen', () {
      expect(SceneInspector.decode(_scene(0, 5, learn: true), const Dpt(17, 1)), (scene: 5, learn: false));
    });

    test('ein 1-Bit-Auslöser ist keine Szenennummer', () {
      expect(SceneInspector.decode(_t(0, '1.1.1', '0/0/9', 1), const Dpt(1, 17)), (scene: null, learn: false));
    });
  });

  test('stabile Szene: jede Adresse bei jedem Aufruf mit demselben Wert', () {
    final log = [..._recall(0, 2), ..._recall(60000, 2)];
    final profiles = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, _catalog));
    expect(profiles, hasLength(1));
    final p = profiles.single;
    expect(p.scene, 2);
    expect(p.calls, hasLength(2));
    expect(p.learns, isEmpty);
    expect(p.reactions.map((r) => r.address), [_ga('1/4/0'), _ga('1/4/1'), _ga('1/4/2')]);
    expect(p.reactions.first.median, const Duration(milliseconds: 120));
    expect(p.reactions.every((r) => r.count == 2), isTrue);
    expect(p.steady, isTrue);
    expect(p.settled, const Duration(milliseconds: 200));
    expect(p.callers, [_pa('1.1.200')]);
    expect(p.byTime, isFalse);
  });

  test('Dimmer mit Dimmzeit: zählt der Endwert, nicht der erste Zwischenwert', () {
    // Unterwegs 10 % bzw. 40 %, am Ende jedes Mal 80 % (Rohwert 204).
    List<Telegram> dim(int ms, int first) => [
      _scene(ms, 1),
      _t(ms + 150, '1.1.10', '1/4/0', first, small: false),
      _t(ms + 600, '1.1.10', '1/4/0', 150, small: false),
      _t(ms + 1200, '1.1.10', '1/4/0', 204, small: false),
    ];
    final log = [...dim(0, 26), ...dim(60000, 102)];
    final p = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, _catalog)).single;
    final r = p.reactions.single;
    expect(r.count, 2);
    expect(r.median, const Duration(milliseconds: 150));
    expect(r.values.map((t) => t.data.single), [204]);
    expect(p.steady, isTrue);
  });

  test('Lernen zwischen zwei Aufrufen: verglichen wird ab dem Lernen, der alte Wert bleibt sichtbar', () {
    final log = [
      ..._recall(0, 1, actuators: [0], value: 1),
      _scene(30000, 1, learn: true),
      ..._recall(60000, 1, actuators: [0], value: 0),
      ..._recall(120000, 1, actuators: [0], value: 0),
    ];
    final p = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, _catalog)).single;
    expect(p.learnedAt, _t0.add(const Duration(seconds: 30)));
    expect(p.comparedCalls, 2);
    expect(p.steady, isTrue);
    final r = p.reactions.single;
    expect(r.valuesSince(p.learnedAt).map((t) => t.data.single), [0]);
    expect(p.changedByLearn(r).map((t) => t.data.single), [1]);
  });

  test('Lernen nach dem letzten Aufruf: alle Aufrufe zählen', () {
    final log = [..._recall(0, 1, value: 1), ..._recall(60000, 1, value: 0), _scene(90000, 1, learn: true)];
    final p = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, _catalog)).single;
    expect(p.learnedAt, isNull);
    expect(p.comparedCalls, 2);
    expect(p.steady, isFalse);
  });

  test('Abweichung: ein Aktor fehlt einmal, ein anderer meldet einen anderen Wert', () {
    final log = [
      ..._recall(0, 1),
      ..._recall(60000, 1, actuators: [0, 1]),
      _scene(120000, 1),
      _t(120120, '1.1.10', '1/4/0', 0),
      _t(120160, '1.1.11', '1/4/1', 1),
      _t(120200, '1.1.12', '1/4/2', 1),
    ];
    final p = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, _catalog)).single;
    expect(p.steady, isFalse);
    final byAddress = {for (final r in p.reactions) r.address: r};
    expect(byAddress[_ga('1/4/2')]!.count, 2);
    expect(byAddress[_ga('1/4/0')]!.values, hasLength(2));
    // Die regelmäßigsten zuerst.
    expect(p.reactions.last.address, _ga('1/4/2'));
  });

  test('Lernen steht getrennt und zählt nicht als Aufruf', () {
    final log = [..._recall(0, 4), _scene(30000, 4, learn: true), _t(30100, '1.1.10', '1/4/0', 1)];
    final p = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, _catalog)).single;
    expect(p.calls, hasLength(1));
    expect(p.learns, hasLength(1));
    expect(p.reactions.first.count, 1);
  });

  test('mehrere Szenen in Nummernfolge, nur gelernte ohne Aufruf', () {
    final log = [..._recall(0, 7), ..._recall(10000, 2), _scene(20000, 9, learn: true)];
    final profiles = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, _catalog));
    expect(profiles.map((p) => p.scene), [2, 7, 9]);
    expect(profiles.last.calls, isEmpty);
    expect(profiles.last.sample.learn, isTrue);
  });

  test('ohne Projekt: alles kurz danach von anderen Geräten, als zeitnah markiert', () {
    final log = [..._recall(0, 1), _t(5000, '1.1.99', '5/5/5', 1)];
    final p = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, GroupCatalog.empty)).single;
    expect(p.byTime, isTrue);
    expect(p.reactions, hasLength(3));
  });

  group('Wer hat geschaltet?', () {
    test('Logik nach Präsenz und Taster direkt, gruppiert nach Auslöser', () {
      final night = DateTime(2026, 11, 20, 23, 30);
      final log = [
        _t(0, '1.1.60', '8/0/0', 1, at: night),
        _t(300, '1.1.150', '1/1/9', 1, at: night),
        _t(60000, '1.1.60', '8/0/0', 1, at: night),
        _t(60250, '1.1.150', '1/1/9', 1, at: night),
        _t(0, '1.1.70', '1/1/9', 0, at: DateTime(2026, 11, 21, 7)),
      ];
      final events = WhoSwitched.events(_ga('1/1/9'), log, _catalog);
      expect(events, hasLength(3));
      final triggers = WhoSwitched.group(events);
      expect(triggers.first.device, _pa('1.1.150'));
      expect(triggers.first.causeAddress, _ga('8/0/0'));
      expect(triggers.first.events, hasLength(2));
      // Neueste zuerst.
      expect(triggers.first.events.first.telegram.time.isAfter(triggers.first.events.last.telegram.time), isTrue);
      expect(triggers.last.causeAddress, isNull);
      expect(events.where((e) => WhoSwitched.atNight(e.telegram.time)), hasLength(2));
    });

    test('Rückmeldungen und Leseantworten zählen nicht als Schalten', () {
      final read = Telegram(
        time: _t0,
        source: _pa('1.1.19'),
        destination: _ga('1/1/9'),
        type: TelegramType.response,
        data: Uint8List.fromList([1]),
        isSmall: true,
      );
      expect(WhoSwitched.events(_ga('1/1/9'), [read], _catalog), isEmpty);
    });
  });

  test('Fenster der Kette: nur die Telegramme um das Ereignis', () {
    final log = [
      _t(-5000, '1.1.1', '1/1/1', 1),
      _t(-1000, '1.1.1', '1/1/1', 1),
      _t(0, '1.1.2', '1/1/2', 1),
      _t(1900, '1.1.3', '1/1/3', 1),
      _t(2500, '1.1.4', '1/1/4', 1),
    ];
    expect(chainWindow(log, 2).map((t) => t.source), [_pa('1.1.1'), _pa('1.1.2'), _pa('1.1.3')]);
  });

  group('Zeitraum aus dem Verlauf', () {
    final now = DateTime(2026, 11, 22, 12);

    test('Mitschnitt: ein Stück, ohne Verlauf zu lesen', () async {
      final chunks = <List<Telegram>>[];
      final reader = _Reader({});
      final r = await walkRange(
        range: CauseRange.capture,
        capture: [_t(0, '1.1.1', '1/1/1', 1)],
        history: reader,
        visit: chunks.add,
      );
      expect(chunks, hasLength(1));
      expect(reader.read, 0);
      expect(r.days, 0);
    });

    test('Woche: Tag für Tag, älteres fällt weg, Neues aus dem Mitschnitt kommt dazu', () async {
      final old = _t(0, '1.1.1', '1/1/1', 1, at: DateTime(2026, 11, 10));
      final day1 = _t(0, '1.1.1', '1/1/1', 1, at: DateTime(2026, 11, 20, 9));
      final day2 = _t(0, '1.1.1', '1/1/1', 1, at: DateTime(2026, 11, 22, 11));
      final fresh = _t(0, '1.1.1', '1/1/1', 0, at: DateTime(2026, 11, 22, 11, 59));
      final reader = _Reader({
        DateTime(2026, 11, 10): [old],
        DateTime(2026, 11, 20): [day1],
        DateTime(2026, 11, 22): [day2],
      });
      final chunks = <List<Telegram>>[];
      final progress = <(int, int)>[];
      final r = await walkRange(
        range: CauseRange.week,
        capture: [day2, fresh],
        history: reader,
        visit: chunks.add,
        now: now,
        progress: (d, t) => progress.add((d, t)),
      );
      expect(r.days, 2);
      expect(reader.read, 2);
      expect(chunks, [
        [day1],
        [day2],
        [fresh],
      ]);
      expect(progress.last, (2, 2));
    });

    test('24 Stunden ohne Verlaufstage: nur der Mitschnitt, Tage 0', () async {
      final r = await walkRange(
        range: CauseRange.day,
        capture: [_t(0, '1.1.1', '1/1/1', 1, at: DateTime(2026, 11, 22, 11))],
        history: _Reader({}),
        visit: (_) {},
        now: now,
      );
      expect(r.days, 0);
    });

    test('abgebrochen: kein weiteres Stück', () async {
      final reader = _Reader({
        DateTime(2026, 11, 21): [_t(0, '1.1.1', '1/1/1', 1, at: DateTime(2026, 11, 21, 13))],
      });
      var visited = 0;
      final r = await walkRange(
        range: CauseRange.day,
        capture: const [],
        history: reader,
        visit: (_) => visited++,
        now: now,
        cancelled: () => true,
      );
      expect(r.cancelled, isTrue);
      expect(visited, 0);
    });
  });

  test('Reaktionszeiten über mehrere Tage zusammengeführt', () {
    final day1 = ReactionStats.of([_t(0, '1.1.60', '1/1/0', 1), _t(100, '1.1.10', '1/4/0', 1)], _catalog);
    final day2 = ReactionStats.of([_t(0, '1.1.60', '1/1/0', 1), _t(300, '1.1.10', '1/4/0', 1)], _catalog);
    final merged = ReactionStats.merge([day1, day2]);
    expect(merged.single.count, 2);
    expect(merged.single.max, const Duration(milliseconds: 300));
  });

  group('Befunde Dezember 2026', () {
    test('Eine fremde Meldung eines lauschenden Aktors bei einem Aufruf kippt das Urteil nicht', () {
      final log = [
        for (var i = 0; i < 4; i++) ..._recall(i * 60000, 1),
        // Ein Bewegungsmelder schaltet einen anderen Kanal desselben Aktors, 1 s nach dem dritten Aufruf.
        _t(2 * 60000 + 1000, '1.1.10', '1/4/7', 1),
      ]..sort((a, b) => a.time.compareTo(b.time));
      final profile = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, _catalog)).single;
      expect(profile.reactions.firstWhere((r) => r.address == _ga('1/4/7')).count, 1);
      expect(profile.steady, isTrue);
    });

    test('Messwerte sind keine Reaktion', () {
      final power = GroupInfo(
        address: _ga('1/6/0'),
        name: 'WZ L00 Leistung',
        dpt: const Dpt(14, 56),
        links: [_send('1.1.10')],
      );
      final catalog = GroupCatalog({..._catalog.groups, power.address: power});
      final log = [
        for (var i = 0; i < 3; i++) ...[
          ..._recall(i * 60000, 1),
          _t(i * 60000 + 600, '1.1.10', '1/6/0', i, small: false),
        ],
      ];
      final profile = SceneInspector.profiles(SceneInspector.calls(_ga('0/0/1'), log, catalog)).single;
      expect(profile.reactions.map((r) => r.address), isNot(contains(_ga('1/6/0'))));
      expect(profile.steady, isTrue);
    });

    test('Ein zweiter Aufruf binnen 2 s beendet das Fenster des ersten', () {
      final log = [
        for (var i = 0; i < 3; i++) ...[
          ..._recall(i * 60000, 1),
          // Nach 1 s korrigiert auf Szene 2 (vom Aktor 1.1.10 selbst, der auf die Szene hört).
          _t(i * 60000 + 1000, '1.1.10', '0/0/1', 1, small: false),
          for (final a in [0, 1, 2]) _t(i * 60000 + 1120 + 40 * a, '1.1.${10 + a}', '1/4/$a', 0),
        ],
      ];
      final calls = SceneInspector.calls(_ga('0/0/1'), log, _catalog);
      final profiles = SceneInspector.profiles(calls);
      final first = profiles.firstWhere((p) => p.scene == 1);
      for (final r in first.reactions) {
        expect(r.values.map((t) => t.data.single), [1], reason: formatGroup(r.address));
      }
      expect(first.steady, isTrue);
      for (final c in calls) {
        expect(c.reactions.map((l) => l.telegram.destination), isNot(contains(_ga('0/0/1'))));
      }
    });

    test('Auslöser: weder die eigene Adresse noch ein Messwert', () {
      final temp = GroupInfo(
        address: _ga('7/0/0'),
        name: 'Außentemperatur',
        dpt: const Dpt(9, 1),
        links: [_send('1.1.60'), _hear('1.1.150')],
      );
      final light = GroupInfo(
        address: _ga('1/1/9'),
        name: 'Flur Licht',
        dpt: const Dpt(1, 1),
        links: [_send('1.1.150'), _hear('1.1.19'), _hear('1.1.150')],
      );
      final catalog = GroupCatalog({..._catalog.groups, temp.address: temp, light.address: light});
      // Zyklischer Messwert 0,8 s vorher.
      final focus = _t(1000, '1.1.150', '1/1/9', 1);
      expect(CauseChain.of(focus, [_t(200, '1.1.60', '7/0/0', 1, small: false), focus], catalog).cause, isNull);
      // Dieselbe Adresse kurz vorher, von einem anderen Gerät geschaltet.
      final again = _t(1000, '1.1.150', '1/1/9', 0);
      expect(CauseChain.of(again, [_t(200, '1.1.19', '1/1/9', 1), again], catalog).cause, isNull);
      // Ein echter Auslöser bleibt einer.
      expect(CauseChain.of(focus, [_t(200, '1.1.60', '8/0/0', 1), focus], catalog).cause, isNotNull);
    });
  });
}

/// History in memory: one list of telegrams per day.
class _Reader implements HistoryReader {
  @override
  Future<Coverage> coverage(DateTime from, DateTime to) async => Coverage.unknown;

  _Reader(this.byDay);

  final Map<DateTime, List<Telegram>> byDay;
  int read = 0;

  @override
  Future<List<HistoryDay>> days() async => [for (final d in byDay.keys) HistoryDay(d, 'history/$d', 0)];

  @override
  Future<List<Telegram>> telegrams(HistoryDay day) async {
    read++;
    return byDay[day.date]!;
  }
}
