import 'dart:convert';
import 'dart:io';

import 'package:knx_monitor_server/bus.dart';
import 'package:test/test.dart';

void main() {
  late Directory data;
  final sent = <(String, String, String)>[];
  late WatchRuleSet set;
  final t0 = DateTime(2026, 10, 21, 20, 15, 3);

  setUp(() async {
    data = await Directory.systemTemp.createTemp('knx_watch');
    sent.clear();
    set = WatchRuleSet(
      data,
      notify: ({required id, required title, required message}) async => sent.add((id, title, message)),
    );
  });
  tearDown(() => data.delete(recursive: true));

  Future<void> rules(List<Map<String, Object?>> list) async {
    await File('${data.path}/watch_rules.json').writeAsString(jsonEncode({'rules': list}));
  }

  Map<String, Object?> line(int ga, String hex, {bool small = false, int type = 2, DateTime? at}) => {
    't': (at ?? t0).microsecondsSinceEpoch,
    's': 0x1105,
    'd': ga,
    'y': type,
    'x': hex,
    if (small) 'm': true,
  };

  test('ohne Wert: jedes Schreiben, Mitteilung mit Name, Lesen zählt nicht', () async {
    await rules([
      {
        'id': 'a',
        'address': 0x0A03,
        'name': 'Außenleuchten',
        'label': '1/2/3 Außenleuchten',
        'check': {'any': true},
      },
    ]);
    expect(await set.check(line(0x0A03, '00', small: true, type: 0)), isEmpty);
    expect(await set.check(line(0x0A03, '01', small: true)), ['a']);
    expect(sent.single.$1, 'knx_watch_a');
    expect(sent.single.$2, 'Wächter: Außenleuchten');
    expect(sent.single.$3, '1/2/3 Außenleuchten · 20:15:03');
    expect(await set.check(line(0x0A04, '01', small: true)), isEmpty);
  });

  test('Rohwerte: nur die passenden, kleine Werte getrennt von Bytes', () async {
    await rules([
      {
        'id': 'on',
        'address': 0x0A03,
        'label': '1/2/3 = Ein',
        'check': {
          'small': true,
          'bytes': 0,
          'values': [1],
        },
      },
    ]);
    expect(await set.check(line(0x0A03, '00', small: true)), isEmpty);
    expect(await set.check(line(0x0A03, '01', small: true)), ['on']);
    expect(await set.check(line(0x0A03, '01', at: t0.add(const Duration(seconds: 10)))), isEmpty);
  });

  test('Zahlenvergleich DPT 9, Drosselung von Treffern und Mitteilungen', () async {
    await rules([
      {
        'id': 'wind',
        'address': 0x4101,
        'name': 'Wind',
        'label': '8/1/1 Wind > 10',
        'check': {
          'num': [9, 5],
          'op': 'greater',
          'n': 10,
        },
      },
      {
        'id': 'off',
        'address': 0x4101,
        'enabled': false,
        'label': '',
        'check': {'any': true},
      },
      {'id': 'app', 'address': 0x4101, 'label': 'nur App'},
    ]);
    // 0x0C1A: Exponent 1, Mantisse 1050 → 21 m/s.
    expect(await set.check(line(0x4101, '0C1A', at: t0)), ['wind']);
    expect(sent.single.$3, '8/1/1 Wind > 10 · 21 · 20:15:03');
    // Innerhalb der Sperrzeit kein zweiter Treffer.
    expect(await set.check(line(0x4101, '0C1A', at: t0.add(const Duration(seconds: 1)))), isEmpty);
    // Treffer ja, Mitteilung erst nach einer Minute wieder.
    expect(await set.check(line(0x4101, '0C1A', at: t0.add(const Duration(seconds: 5)))), ['wind']);
    expect(sent, hasLength(1));
    expect(await set.check(line(0x4101, '0C1A', at: t0.add(const Duration(minutes: 2)))), ['wind']);
    expect(sent, hasLength(2));
    // 0,5 m/s liegt darunter.
    expect(await set.check(line(0x4101, '0032', at: t0.add(const Duration(minutes: 5)))), isEmpty);
  });

  test('ohne Datei oder bei kaputter Datei: keine Treffer', () async {
    expect(await set.check(line(0x0A03, '01', small: true)), isEmpty);
    await File('${data.path}/watch_rules.json').writeAsString('{kaputt');
    expect(await set.check(line(0x0A03, '01', small: true)), isEmpty);
  });

  group('neue Sender', () {
    Map<String, Object?> from(int source, {int type = 2, bool own = false, DateTime? at}) => {
      't': (at ?? t0).microsecondsSinceEpoch,
      's': source,
      'd': 0x0A03,
      'y': type,
      'x': '01',
      'm': true,
      if (own) 'o': true,
    };

    Map<String, Object?> senderRule({bool enabled = true}) => {
      'id': 'neu',
      'address': 0,
      'value': 'senders',
      'enabled': enabled,
      'title': 'Neue Sender',
      'label': 'Neue Sender',
      'senders': {
        'known': [0x1105],
      },
      'check': {
        'senders': {
          'known': [0x1105, 0x1106],
        },
      },
    };

    test('meldet jeden unbekannten Sender einmal, bekannte und eigene nie', () async {
      set = WatchRuleSet(
        data,
        notify: ({required id, required title, required message}) async => sent.add((id, title, message)),
        ownAddresses: () => {0x11FF},
      );
      await rules([senderRule()]);
      expect(await set.check(from(0x1105)), isEmpty, reason: 'bekannt');
      expect(await set.check(from(0x1106)), isEmpty, reason: 'aus dem Projekt');
      expect(await set.check(from(0x11FF)), isEmpty, reason: 'eigene Schnittstelle');
      expect(await set.check(from(0x1201, own: true)), isEmpty, reason: 'eigenes Telegramm');
      final hits = <WatchHit>[];
      expect(await set.check(from(0x1201), onHit: hits.add), ['neu']);
      expect(hits.single.label, 'Neue Sender');
      expect(sent.single.$1, 'knx_watch_neu');
      expect(sent.single.$2, 'Wächter: Neue Sender');
      expect(sent.single.$3, 'Neuer Sender 1.2.1 · 20:15:03');
      // Derselbe Sender sendet weiter: kein zweiter Treffer, auch nicht nach der Sperrzeit.
      expect(await set.check(from(0x1201, at: t0.add(const Duration(minutes: 5)))), isEmpty);
      // Ein zweiter neuer Sender gleich danach wird nicht verschluckt, auch eine Leseanfrage zählt.
      expect(await set.check(from(0x1202, type: 0, at: t0.add(const Duration(seconds: 1)))), ['neu']);
      expect(sent, hasLength(2));
      expect(sent.last.$3, startsWith('Neuer Sender 1.2.2'));
    });

    test('ein Sender, der wieder von der Liste der bekannten kommt, meldet sich erneut', () async {
      Future<void> withKnown(List<int> known, int second) async {
        final rule = senderRule();
        await rules([
          {
            ...rule,
            'check': {
              'senders': {'known': known},
            },
          },
        ]);
        // Neue Fassung der Datei auch innerhalb derselben Sekunde erkennen.
        await File('${data.path}/watch_rules.json').setLastModified(t0.add(Duration(seconds: second)));
      }

      await withKnown([0x1105], 1);
      expect(await set.check(from(0x1201)), ['neu']);
      await withKnown([0x1105, 0x1201], 2);
      expect(await set.check(from(0x1201)), isEmpty, reason: 'als bekannt markiert');
      await withKnown([0x1105], 3);
      expect(await set.check(from(0x1201)), ['neu'], reason: 'wieder vergessen');
    });

    test('ausgeschaltet, ohne Prüfung oder kaputte Liste: kein Treffer', () async {
      await rules([
        senderRule(enabled: false),
        {...senderRule(), 'id': 'alt', 'check': null},
        {
          ...senderRule(),
          'id': 'kaputt',
          'check': {
            'senders': {'known': 'x'},
          },
        },
      ]);
      expect(await set.check(from(0x1201)), isEmpty);
      expect(await set.rules(), isEmpty);
    });

    test('ein älteres Format ohne `senders` trifft nichts: Adresse 0/0/0 mit Wert senders', () async {
      // So sieht die Regel für einen Server ohne sendersCheck aus: die App gibt ihm keine Prüfung.
      expect(parseServerRule({'id': 'neu', 'address': 0, 'label': 'Neue Sender'}), isNull);
      final rule = parseServerRule(senderRule())!;
      expect(rule.matches(from(0x1201)), isFalse, reason: 'Fehlerjagd: nie ein Treffer');
    });

    test('Server meldet die Prüfart', () {
      expect(BusService.features, contains('sendersCheck'));
    });
  });
}
