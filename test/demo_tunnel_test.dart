import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/knx/rf_info.dart';
import 'package:knx_monitor/model/health.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/demo_tunnel.dart';
import 'package:knx_monitor/knx/knx_tunnel.dart';
import 'package:knx_monitor/knx/telegram.dart';
import 'package:knx_monitor/model/cause_chain.dart';
import 'package:knx_monitor/model/scene_inspector.dart';

void main() {
  test('Verbindungsart heißt Demo-Haus, nicht UDP (Forenpaket)', () {
    final tunnel = DemoTunnel();
    addTearDown(tunnel.dispose);
    expect(tunnel.kind, 'Demo-Haus');
  });

  test('Demo: Musterhaus mit Projekt, Werten, Lesen und Schalten', () async {
    final catalog = demoCatalog();
    expect(catalog.groups.length, greaterThan(30));
    expect(catalog.devices, isNotEmpty);
    CatalogStore.instance.catalog = catalog;

    final tunnel = DemoTunnel();
    final seen = <Telegram>[];
    final sub = tunnel.telegrams.listen(seen.add);
    await tunnel.connect();
    expect(tunnel.state.value, TunnelState.connected);
    expect(DemoTunnel.active, isTrue);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(seen.where((t) => t.type == TelegramType.write), isNotEmpty);
    // Werte sind für ihren DPT lesbar (z. B. Temperatur in °C).
    final temp = seen.firstWhere((t) => CatalogStore.instance.info(t.destination)?.dpt?.main == 9);
    expect(CatalogStore.instance.value(temp), isNot(contains('?')));

    final light = parseGroup('1/0/0')!;
    final feedback = parseGroup('1/1/0')!;
    seen.clear();
    await tunnel.read(light);
    await Future<void>.delayed(const Duration(milliseconds: 50)); // Stream liefert asynchron
    expect(seen.map((t) => t.type), containsAllInOrder([TelegramType.read, TelegramType.response]));
    await tunnel.write(light, small: 1);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(seen.any((t) => t.destination == feedback && t.type == TelegramType.write), isTrue);

    await tunnel.disconnect();
    expect(DemoTunnel.active, isFalse);
    await sub.cancel();
    tunnel.dispose();
  });

  // Reaktionszeiten in the demo house: before, the initial state sent commands without their
  // status, and dim values, blinds and setpoints were never answered at all.
  group('Demo-Haus: jeder Befehl bekommt seine Rückmeldung', () {
    tearDown(() => DemoTunnel.clock = DateTime.now);

    test('zehn Minuten Verkehr und Befehle aus der App: keiner ohne Rückmeldung, keiner langsam', () {
      fakeAsync((async) {
        DemoTunnel.clock = () => async.getClock(DateTime(2026, 11, 11, 10)).now();
        final tunnel = DemoTunnel();
        final seen = <Telegram>[];
        tunnel.telegrams.listen(seen.add);
        tunnel.connect();
        async.elapse(const Duration(minutes: 10));
        // Light, dim value, blind up/down and stop, setpoint.
        tunnel.write(parseGroup('1/0/0')!, small: 1);
        tunnel.write(parseGroup('1/2/0')!, data: [128]);
        tunnel.write(parseGroup('3/1/0')!, small: 1);
        async.elapse(const Duration(seconds: 5));
        tunnel.write(parseGroup('3/2/0')!, small: 1);
        tunnel.write(parseGroup('2/1/0')!, data: [0x0C, 0x1A]);
        async.elapse(const Duration(seconds: 5));

        final stats = ReactionStats.of(seen, demoCatalog());
        // Lights, dimmers, blinds and rooms (setpoint) all appear.
        expect(stats.length, greaterThanOrEqualTo(4 * 8));
        expect([for (final r in stats) r.missing], everyElement(0));
        expect([for (final r in stats) r.max!], everyElement(lessThan(const Duration(seconds: 1))));
        // The blind reports the end position of the command.
        final position = seen.lastWhere((t) => t.destination == parseGroup('3/0/0'));
        expect(position.data, [255]);
        tunnel.disconnect();
        async.flushTimers();
        tunnel.dispose();
      });
    });

    test('simulate() für Bilder: ebenso', () {
      var now = DateTime(2026, 11, 11, 10);
      DemoTunnel.clock = () => now = now.add(const Duration(milliseconds: 400));
      final tunnel = DemoTunnel();
      addTearDown(tunnel.dispose);
      final stats = ReactionStats.of(tunnel.simulate(steps: 400), demoCatalog());
      expect(stats, isNotEmpty);
      expect([for (final r in stats) r.missing], everyElement(0));
    });

    test('gewollter Befund bleibt: DALI-Gruppe 2 meldet auf der Adresse von Gruppe 3', () {
      fakeAsync((async) {
        DemoTunnel.clock = () => async.getClock(DateTime(2026, 11, 11, 10)).now();
        final tunnel = DemoTunnel();
        final seen = <Telegram>[];
        tunnel.telegrams.listen(seen.add);
        tunnel.connect();
        async.elapse(const Duration(minutes: 1));
        tunnel.write(DemoDali.groupSwitch(2), small: 1);
        async.elapse(const Duration(seconds: 10));
        final stats = ReactionStats.of(seen, demoCatalog());
        expect(
          [
            for (final r in stats)
              if (r.missing > 0) r.object.key,
          ],
          ['DALI Gruppe 2'],
        );
        tunnel.disconnect();
        async.flushTimers();
        tunnel.dispose();
      });
    });
  });

  test('Demo: die Szene im Wohnzimmer für den Szenen-Inspektor, mit Lernen und Dimmzeit', () {
    fakeAsync((async) {
      DemoTunnel.clock = () => async.getClock(DateTime(2026, 11, 11, 10)).now();
      final tunnel = DemoTunnel();
      final seen = <Telegram>[];
      tunnel.telegrams.listen(seen.add);
      tunnel.connect();
      async.elapse(const Duration(minutes: 10));
      final catalog = demoCatalog();
      expect(CauseChain.isScene(catalog[DemoScene.address]), isTrue);
      final profiles = SceneInspector.profiles(SceneInspector.calls(DemoScene.address, seen, catalog));
      expect(profiles.map((p) => p.scene), [1, 2]);
      final evening = profiles.first;
      expect(evening.learns, isNotEmpty);
      expect(evening.learnedAt, isNotNull);
      // Schaltaktor, Dimmaktor und Jalousieaktor reagieren auf jeden Aufruf, der Dimmer mit
      // einem Zwischenwert; gezählt wird sein Endwert.
      final channels = {for (final r in evening.reactions) formatGroup(r.address)};
      expect(channels, {'1/1/0', '1/3/0', '3/0/0'});
      expect(evening.steady, isTrue);
      expect(profiles.last.steady, isTrue);
      tunnel.disconnect();
      async.flushTimers();
      tunnel.dispose();
      DemoTunnel.clock = DateTime.now;
    });
  });

  test('Demo: Antworten auf einen Szenenaufruf kommen nach Trennen und Einfrieren nicht mehr', () {
    for (final stop in ['trennen', 'einfrieren']) {
      fakeAsync((async) {
        DemoTunnel.clock = () => async.getClock(DateTime(2026, 11, 11, 10)).now();
        final tunnel = DemoTunnel();
        final seen = <Telegram>[];
        tunnel.telegrams.listen(seen.add);
        tunnel.connect();
        while (!seen.any((t) => t.destination == DemoScene.address && t.data.first & 0x80 == 0)) {
          async.elapse(const Duration(milliseconds: 100));
        }
        final called = seen.lastWhere((t) => t.destination == DemoScene.address).time;
        if (stop == 'trennen') {
          tunnel.disconnect();
        } else {
          DemoTunnel.frozen = true;
        }
        async.elapse(const Duration(seconds: 2));
        final shutter = parseGroup('3/0/0')!;
        expect(seen.where((t) => t.destination == shutter && t.time.isAfter(called)), isEmpty, reason: stop);
        DemoTunnel.frozen = false;
        tunnel.disconnect();
        async.flushTimers();
        tunnel.dispose();
        DemoTunnel.clock = DateTime.now;
      });
    }
  });

  test('Demo: der Rauchmelder Flur funkt, mit schwacher Batterie', () {
    final log = DemoTunnel().simulate(steps: 4000);
    final rf = RfDeviceStats.of(DemoTunnel.rfDevice, log);
    expect(rf, isNotNull);
    expect(rf!.batteryOk, isFalse);
    expect(rfFindings(log).map((f) => f.kind), contains(FindingKind.rfBattery));
  });
}
