import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/knx/telegram.dart';
import 'package:knx_monitor/model/server_features.dart';
import 'package:knx_monitor/model/telegram_log.dart';
import 'package:knx_monitor/model/watch_rules.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final start = DateTime(2026, 11, 30, 8);
  final rules = WatchRules.instance;
  Telegram from(int source, {int sec = 0, TelegramType type = TelegramType.write, int ga = 0x0A03}) => Telegram(
    time: start.add(Duration(seconds: sec)),
    source: source,
    destination: ga,
    type: type,
    data: Uint8List.fromList([1]),
    isSmall: true,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ServerFeatures.instance.debugReset();
    CatalogStore.instance.catalog = GroupCatalog(
      const {},
      devices: const {0x1101: DeviceInfo(address: 0x1101, name: 'Aktor')},
    );
    for (final r in [...rules.value]) {
      await rules.remove(r.id);
    }
  });

  WatchRule senders({Set<int> known = const {0x1105}}) =>
      WatchRule.newSenders(id: 'neu', known: known, title: 'Neue Sender');

  test('JSON bleibt gleich und trägt die bekannten Sender', () {
    final rule = senders(known: {0x1203, 0x1105});
    final json = rule.toJson();
    expect(json['address'], 0);
    expect(json['value'], WatchRule.newSendersValue);
    expect(json['senders'], {
      'known': [0x1105, 0x1203],
    });
    final back = WatchRule.fromJson(json);
    expect(back.watchesSenders, isTrue);
    expect(back.known, {0x1105, 0x1203});
    expect(back.toJson(), json);
    // Kaputte Einträge fallen weg, die Regel bleibt.
    expect(
      WatchRule.tryParse({
        ...json,
        'senders': {
          'known': [1, 'x', -1, 0x10000],
        },
      })!.known,
      {1},
    );
  });

  test('eine ältere App ohne `senders` sieht eine Regel auf 0/0/0, die nie trifft', () {
    final old = WatchRule.tryParse({...senders().toJson()}..remove('senders'))!;
    expect(old.watchesSenders, isFalse);
    expect(old.matches(from(0x1201, ga: 0), TelegramLog()), isFalse);
    expect(old.matches(from(0x1201), TelegramLog()), isFalse);
    // Ihr Titel bleibt lesbar.
    expect(old.describe(), 'Neue Sender');
  });

  test('meldet jeden neuen Sender einmal; Projekt, bekannte und eigene nie', () async {
    await rules.add(senders());
    final hits = <WatchHit>[];
    final sub = rules.hits.listen(hits.add);
    final log = TelegramLog();
    const own = {0x11FF};

    rules.check(from(0x1101), log, now: start, own: own); // im Projekt
    rules.check(from(0x1105), log, now: start, own: own); // bekannt
    rules.check(from(0x11FF), log, now: start, own: own); // eigene Schnittstelle
    rules.check(from(0x1201), log, now: start, own: own);
    rules.check(from(0x1201, sec: 10), log, now: start.add(const Duration(seconds: 10)), own: own);
    // Gleich danach ein zweiter: keine Sperrzeit je Regel, auch eine Leseanfrage zählt.
    rules.check(
      from(0x1202, type: TelegramType.read),
      log,
      now: start.add(const Duration(seconds: 10)),
      own: own,
    );
    await pumpEventQueue();
    await sub.cancel();

    expect([for (final h in hits) h.telegram.source], [0x1201, 0x1202]);
    expect(watchHitKey(hits.first), 'neu/${0x1201}');
    expect(watchHitKey(hits.last), isNot(watchHitKey(hits.first)));
    expect(rules.forAddress(0), isNull, reason: 'die Glocke auf 0/0/0 ist nicht dieser Wächter');
  });

  test('vom Server gemeldet: auch nur einmal je Sender', () async {
    await rules.add(senders());
    final hits = <WatchHit>[];
    final sub = rules.hits.listen(hits.add);
    rules.report(['neu'], from(0x1201), now: start);
    rules.report(['neu'], from(0x1201), now: start.add(const Duration(minutes: 1)));
    await pumpEventQueue();
    await sub.cancel();
    expect(hits.single.fromServer, isTrue);
  });

  test('als bekannt markieren, lernen und wieder vergessen', () async {
    await rules.add(senders());
    expect(rules.isNewSender(0x1201), isTrue);
    expect(rules.isNewSender(0x1201, own: {0x1201}), isFalse);
    expect(await rules.markKnown([0x1201, 0x1202, 0x1105]), 2);
    expect(await rules.markKnown([0x1201]), 0);
    expect(rules.isNewSender(0x1201), isFalse);
    expect(rules.senderRule!.known, {0x1105, 0x1201, 0x1202});

    await rules.forgetKnown(0x1201);
    expect(rules.isNewSender(0x1201), isTrue);
    // Gespeichert: nach dem Laden noch da.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('watch_rules'), contains('"known":[4357,4610]'));
  });

  test('Prüfung im Add-on: nur mit sendersCheck, Projektgeräte inklusive', () {
    final rule = senders();
    expect(rule.serverCheck(), isNull, reason: 'älterer Server: die App prüft selbst');
    ServerFeatures.instance.update({
      'features': ['sendersCheck'],
    });
    expect(rule.serverCheck(), {
      'senders': {
        'known': [0x1101, 0x1105],
      },
    });
  });

  test('nach dem Trennen und nach einem Neustart behält die Box die Prüfung', () async {
    final rule = senders();
    ServerFeatures.instance.update({
      'features': ['sendersCheck'],
    });
    ServerFeatures.instance.update(null);
    expect(ServerFeatures.instance.sendersCheck, isFalse);
    expect(rule.serverCheck(), isNotNull, reason: 'sonst lädt die App die Regel ohne Prüfung hoch');
    await pumpEventQueue();
    ServerFeatures.instance.debugReset();
    await ServerFeatures.instance.loadLast();
    expect(rule.serverCheck(), isNotNull);
    // Ein älterer Server meldet sich: ab dann prüft wieder die App.
    ServerFeatures.instance.update({'features': <String>[]});
    expect(rule.serverCheck(), isNull);
  });

  test('bekannte Sender und Meldungen gelten je Anlage', () async {
    var installation = 'a';
    rules.installationId = () => installation;
    addTearDown(() async {
      rules.installationId = () => 'default';
      await rules.followInstallation();
    });
    await rules.load();
    await rules.add(senders());
    await rules.markKnown([0x1201]);
    final hits = <WatchHit>[];
    final sub = rules.hits.listen(hits.add);
    addTearDown(sub.cancel);
    rules.check(from(0x1301), TelegramLog());
    await pumpEventQueue();
    expect(hits, hasLength(1));

    installation = 'b';
    await rules.followInstallation();
    expect(rules.senderRule!.known, isEmpty);
    expect(rules.isNewSender(0x1201), isTrue);
    rules.check(from(0x1301), TelegramLog());
    await pumpEventQueue();
    expect(hits, hasLength(2), reason: 'in Anlage A gemeldet, in B wieder neu');

    installation = 'a';
    await rules.followInstallation();
    expect(rules.senderRule!.known, {0x1105, 0x1201});
  });

  test('ausgeschaltet: kein Treffer', () {
    final rule = senders().copyWith(enabled: false);
    expect(rule.matches(from(0x1201), TelegramLog()), isFalse);
  });
}
