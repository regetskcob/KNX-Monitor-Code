import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/knx/knx_tunnel.dart';
import 'package:knx_monitor/knx/telegram.dart';
import 'package:knx_monitor/model/history_store.dart';
import 'package:knx_monitor/platform/storage.dart';
import 'package:knx_monitor/platform/storage_io.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  final store = HistoryStore.instance;

  setUp(() async {
    HistoryStore.recordingAllowed = () => true;
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('knx_history');
    AppStorage.instance = IoStorage(dir);
    await store.load();
  });

  tearDown(() => dir.delete(recursive: true));

  Telegram t(DateTime time, int value) => Telegram(
    time: time,
    source: 0x1105,
    destination: 0x1001,
    type: TelegramType.write,
    data: Uint8List.fromList([value]),
    isSmall: true,
  );

  test('verlorene Einstellung löscht beim Laden nichts, Ausschalten schon', () async {
    await store.setRetention(7);
    store.add(t(DateTime.now(), 1));
    await store.flush();
    expect(await store.days(), hasLength(1));

    // Einstellungen weg (z. B. defekte Datei beiseitegelegt), Dateien noch da.
    SharedPreferences.setMockInitialValues({});
    await store.load();
    expect(store.retentionDays, 0);
    expect(await store.days(), hasLength(1));

    await store.setRetention(0);
    expect(await store.days(), isEmpty);
  });

  group('Stufe ohne Langzeitverlauf', () {
    test('pausiert: nichts Neues, Vorhandenes bleibt', () async {
      await store.setRetention(7);
      store.add(t(DateTime.now(), 1));
      await store.flush();
      expect(await store.days(), hasLength(1));

      HistoryStore.recordingAllowed = () => false;
      expect(store.paused, isTrue);
      store.add(t(DateTime.now(), 0));
      await store.flush();
      await store.load();
      final days = await store.days();
      expect(days, hasLength(1), reason: 'bleibt auch über das Aufräumen beim Laden');
      expect(days.single.bytes, greaterThan(0));
      final before = days.single.bytes;

      HistoryStore.recordingAllowed = () => true;
      expect(store.paused, isFalse);
      store.add(t(DateTime.now(), 0));
      await store.flush();
      expect((await store.days()).single.bytes, greaterThan(before));
    });

    test('ohne Aufbewahrung gilt nicht als pausiert', () async {
      HistoryStore.recordingAllowed = () => false;
      await store.setRetention(0);
      expect(store.paused, isFalse);
    });
  });

  test('aus: nichts wird geschrieben', () async {
    store.add(t(DateTime.now(), 1));
    await store.flush();
    expect(await store.days(), isEmpty);
  });

  test('schreibt je Tag, öffnet als Aufnahme, löscht außerhalb der Aufbewahrung', () async {
    await store.setRetention(3);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    store
      ..add(t(today, 1))
      ..add(t(today.add(const Duration(seconds: 1)), 0))
      ..add(t(today.subtract(const Duration(days: 1)), 1))
      ..add(t(today.subtract(const Duration(days: 5)), 1)); // außerhalb
    await store.flush();
    var days = await store.days();
    expect(days, hasLength(3));

    // Abgebrochene Zeile am Ende (App beendet) wird übersprungen.
    await AppStorage.instance.append(days.first.path, '{"t": 1');
    final r = await store.open(days.first, name: 'Heute');
    expect(r.telegrams, hasLength(2));
    expect(r.telegrams.last.data, [0]);

    await store.load(); // Aufräumen beim Start
    days = await store.days();
    expect(days.map((d) => d.date.day), [today.day, today.subtract(const Duration(days: 1)).day]);

    await store.setRetention(0); // aus = löschen
    expect(await store.days(), isEmpty);
  });

  test('Abschnitt ohne Uhr: eigene Liste, Abstände aus dem Monotonzähler, kein erfundenes Datum', () async {
    final history = Directory('${dir.path}/installations/default/history')..createSync(recursive: true);
    File('${history.path}/unsynced-100-200.ndjson').writeAsStringSync(
      '{"t":5000000,"mono":1000000,"s":1,"d":2,"y":2,"x":"01"}\n'
      '{"t":1000,"mono":3000000,"s":1,"d":2,"y":2,"x":"00"}\n',
    );
    expect(await store.days(), isEmpty, reason: 'gehört in keinen Tag');
    final found = await store.withoutTime();
    expect(found.single.withoutTime, isTrue);
    final recording = await store.open(found.single, name: 'x');
    expect(recording.telegrams, hasLength(2));
    expect(
      recording.telegrams[1].time.difference(recording.telegrams[0].time),
      const Duration(seconds: 2),
      reason: 'Systemzeit sprang rückwärts',
    );
  });

  group('Lebenszeichen', () {
    late ValueNotifier<TunnelState> state;
    late DateTime now;

    setUp(() {
      state = ValueNotifier(TunnelState.disconnected);
      now = DateTime(2026, 12, 4, 1);
      store.clock = () => now;
    });

    tearDown(() {
      store
        ..detach()
        ..clock = DateTime.now;
    });

    test('Verbunden: jede Minute ein Zeichen; ruhiger Bus ist belegt, Getrenntsein nicht', () async {
      await store.setRetention(7);
      state.value = TunnelState.connected;
      store.attach(state, persist: true);
      for (var i = 0; i < 60; i++) {
        now = now.add(HistoryStore.beatInterval);
        await store.debugBeat();
      }
      // Eine Stunde ohne Verbindung, dann noch eine halbe mit.
      state.value = TunnelState.disconnected;
      now = now.add(const Duration(hours: 1));
      state.value = TunnelState.connected;
      for (var i = 0; i < 30; i++) {
        now = now.add(HistoryStore.beatInterval);
        await store.debugBeat();
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final start = DateTime(2026, 12, 4, 1);
      final c = await store.coverage(start, now);
      expect(c.since, start);
      expect(c.leadKnown, isTrue);
      expect(c.missing(start, now), const Duration(hours: 1));

      // Nach einem Neustart der App aus den Dateien.
      store.attach(ValueNotifier(TunnelState.disconnected), persist: true);
      final again = await store.coverage(start, now);
      expect(again.since, start);
      expect(again.missing(start, now), const Duration(hours: 1));
    });

    test('Ohne Lebenszeichen weiß der Verlauf nichts', () async {
      expect((await store.coverage(DateTime(2026, 12, 1), DateTime(2026, 12, 2))).since, isNull);
    });

    test('Add-on und Box: lückenlos erst ab dem ersten Lebenszeichen, nicht seit 1970', () {
      int ms(int h) => DateTime(2026, 12, 4, h).millisecondsSinceEpoch;
      // Nothing reported and no connection: nothing known.
      expect(HistoryStore.serverCoverage(const []).since, isNull);
      // A quiet server: known from the first heartbeat of the current connection on.
      final quiet = HistoryStore.serverCoverage(const [], connectedSince: DateTime(2026, 12, 4, 8));
      expect(quiet.since, DateTime(2026, 12, 4, 8, 1));
      expect(quiet.knows(DateTime(2026, 12, 4, 7)), isFalse);
      expect(quiet.leadKnown, isFalse);
      // An earlier outage starts at a heartbeat: known from there on.
      final out = HistoryStore.serverCoverage([
        {'from': ms(10), 'to': ms(11), 'kind': 'offline'},
        {'from': ms(3), 'to': ms(4), 'kind': 'tap'},
        {'from': ms(5), 'to': ms(6), 'kind': 'disconnected'},
      ], connectedSince: DateTime(2026, 12, 4, 11));
      expect(out.since, DateTime(2026, 12, 4, 5));
      expect(out.gaps, hasLength(2), reason: 'Abgriffspunkte sind keine Lücke des Busses');
      expect(out.knows(DateTime(2026, 12, 4, 4)), isFalse);
      expect(out.missing(DateTime(2026, 12, 4, 5), DateTime(2026, 12, 4, 12)), const Duration(hours: 2));
    });
  });
}
