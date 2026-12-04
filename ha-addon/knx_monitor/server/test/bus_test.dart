import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:knx_monitor_server/bus.dart';
import 'package:test/test.dart';

import 'fake_gateway.dart';

/// Schreibtelegramm 1.1.5 → 1/2/3, Wert 1 (DPT 1).
final writeOn = [0x29, 0x00, 0xBC, 0xE0, 0x11, 0x05, 0x0A, 0x03, 0x01, 0x00, 0x81];

/// L_Data.req: GroupValueWrite an 1/2/3, Wert 0.
final requestOff = Uint8List.fromList([0x11, 0x00, 0xBC, 0xE0, 0x00, 0x00, 0x0A, 0x03, 0x01, 0x00, 0x80]);

void main() {
  late FakeGateway gw;
  setUp(() async => gw = await FakeGateway.start());
  tearDown(() => gw.close());

  group('KnxIpTunnel', () {
    for (final tcp in [false, true]) {
      test('${tcp ? 'TCP' : 'UDP'}: verbindet, empfängt und sendet', () async {
        final tunnel = KnxIpTunnel(host: '127.0.0.1', port: gw.port, tcp: tcp);
        await tunnel.connect();
        expect(tunnel.address, 0x1126);
        final frames = <Uint8List>[];
        tunnel.frames.listen(frames.add);
        gw.indicate(writeOn);
        await until(() => frames.isNotEmpty);
        expect(frames.first, writeOn);
        await tunnel.send(requestOff);
        await until(() => gw.requests.length == 1 && frames.length == 2);
        expect(frames.last[0], 0x2E); // Bestätigung
        await tunnel.close();
      });
    }

    test('fordert feste Tunneladresse an', () async {
      final tunnel = KnxIpTunnel(host: '127.0.0.1', port: gw.port, requestedAddress: 0x11F0);
      await tunnel.connect();
      expect(tunnel.address, 0x11F0);
      expect(gw.connectCris.single, [6, 4, 2, 0, 0x11, 0xF0]);
      await tunnel.close();
    });

    test('belegte Tunneladresse: nimmt einen freien Platz', () async {
      final tunnel = KnxIpTunnel(host: '127.0.0.1', port: gw.port, requestedAddress: 0x11F5);
      await tunnel.connect();
      expect(tunnel.address, 0x1126);
      expect(gw.connects, 2);
      await tunnel.close();
    });

    test('Tunnelling v1: Extended CRI abgelehnt, Basis-CRI klappt', () async {
      gw.v1Only = true;
      final tunnel = KnxIpTunnel(host: '127.0.0.1', port: gw.port, requestedAddress: 0x11F0);
      await tunnel.connect();
      expect(gw.connectCris.last, [4, 4, 2, 0]);
      await tunnel.close();
    });

    test('ohne Ausweichen: Fehler mit Statuscode', () async {
      final tunnel = KnxIpTunnel(host: '127.0.0.1', port: gw.port, requestedAddress: 0x11F5, fallback: false);
      expect(
        tunnel.connect(),
        throwsA(isA<LinkException>().having((e) => e.status, 'status', KnxIpStatus.connectionInUse)),
      );
    });

    test('keine freien Tunnel: verständliche Meldung', () async {
      gw.full = true;
      final tunnel = KnxIpTunnel(host: '127.0.0.1', port: gw.port);
      await expectLater(
        tunnel.connect(),
        throwsA(isA<LinkException>().having((e) => linkText(e), 'message', contains('keine freien Tunnel'))),
      );
    });

    test('Trennung durch das Gateway wird gemeldet', () async {
      final tunnel = KnxIpTunnel(host: '127.0.0.1', port: gw.port);
      await tunnel.connect();
      gw.kick();
      expect(linkText(await tunnel.lost.timeout(const Duration(seconds: 2))), contains('beendet'));
    });

    test('UDP: Wiederholung wird nur quittiert, nicht doppelt gemeldet', () async {
      final tunnel = KnxIpTunnel(host: '127.0.0.1', port: gw.port);
      await tunnel.connect();
      final frames = <Uint8List>[];
      tunnel.frames.listen(frames.add);
      gw.indicate(writeOn);
      await until(() => frames.length == 1);
      gw.repeatLast();
      gw.indicate(writeOn);
      await until(() => frames.length == 2);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(frames, hasLength(2));
      await tunnel.close();
    });
  });

  test('telegramJson entspricht Telegram.toJson der App', () {
    final t = DateTime.fromMicrosecondsSinceEpoch(1700000000000000);
    expect(telegramJson(Uint8List.fromList(writeOn), t), {
      't': 1700000000000000,
      's': 0x1105,
      'd': 0x0A03,
      'y': 2,
      'x': '01',
      'm': true,
      'r': '2900BCE011050A03010081',
    });
    // 2-Byte-Wert (DPT 9), Antwort, wiederholt, über Koppler (Hop 5)
    final response = [0x29, 0x00, 0x9C, 0xD0, 0x11, 0x05, 0x0A, 0x04, 0x03, 0x00, 0x40, 0x0C, 0x1A];
    expect(telegramJson(Uint8List.fromList(response), t), {
      't': 1700000000000000,
      's': 0x1105,
      'd': 0x0A04,
      'y': 1,
      'x': '0C1A',
      'rp': true,
      'h': 5,
      'r': '29009CD011050A040300400C1A',
    });
    // Einzeladressiert → kein Gruppentelegramm
    expect(telegramJson(Uint8List.fromList([0x29, 0x00, 0xB0, 0x60, 0x11, 0x05, 0x11, 0x06, 0x00, 0x80]), t), isNull);
  });

  group('BusService', () {
    late Directory data;
    late BusService bus;
    final notes = <String>[];

    setUp(() async {
      data = await Directory.systemTemp.createTemp('knx_bus');
      notes.clear();
      bus = BusService(
        data,
        notify: ({required id, required title, required message}) async => notes.add(title),
        describe: (_, _) async => null,
      );
      await bus.start();
    });
    tearDown(() async {
      await bus.shutdown();
      await data.delete(recursive: true);
    });

    Future<_WsClient> client({bool maySend = true}) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async => bus.serve(await WebSocketTransformer.upgrade(r), maySend: maySend));
      // Not closed here on purpose: closed when the test ends.
      // ignore: close_sinks
      final ws = await WebSocket.connect('ws://127.0.0.1:${server.port}');
      return _WsClient(ws, server);
    }

    test('no connected heartbeat while recording is paused or the disk is full', () async {
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => bus.state == 'connected');
      List<String> beats() => [
        for (final f in Directory('${data.path}/status').listSync().whereType<File>())
          if (f.uri.pathSegments.last.startsWith('availability-'))
            ...f.readAsLinesSync().where((l) => l.contains('"c"')),
      ];
      await bus.heartbeatNow();
      expect(beats(), hasLength(1));
      // Paused time must show as a gap, not as a quiet bus that was recorded.
      bus.recorder.paused = true;
      await bus.heartbeatNow();
      expect(beats(), hasLength(1));
      bus.recorder
        ..paused = false
        ..lowSpace = true;
      await bus.heartbeatNow();
      expect(beats(), hasLength(1));
      bus.recorder.lowSpace = false;
      await bus.heartbeatNow();
      expect(beats(), hasLength(2));
    });

    test('verbindet nach Konfiguration, verteilt, sendet, zeichnet auf', () async {
      final a = await client();
      final b = await client();
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port, 'flushSeconds': 0});
      await until(() => bus.state == 'connected');
      await until(() => a.states.any((s) => s['state'] == 'connected'));

      gw.indicate(writeOn);
      await until(() => a.frames.isNotEmpty && b.frames.isNotEmpty);
      expect(a.frames.first, writeOn);

      a.send(7, requestOff);
      await until(() => a.results.containsKey(7));
      expect(a.results[7], 0);
      expect(gw.requests.single, requestOff);
      // Bestätigung sehen beide – der andere Tab sieht das Telegramm als „gesendet“.
      await until(() => b.frames.length == 2);
      expect(b.frames.last[0], 0x2E);

      await bus.recorder.flush();
      final day = File('${data.path}/history/${Recorder.dayName(DateTime.now())}.ndjson');
      final lines = (await day.readAsLines()).map((l) => jsonDecode(l) as Map<String, Object?>).toList();
      expect(lines, hasLength(2));
      expect(lines.first['d'], 0x0A03);
      expect(lines.last['o'], true);
      await a.close();
      await b.close();
    });

    test('nur ansehen: sieht alles, sendet nichts', () async {
      final viewer = await client(maySend: false);
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => bus.state == 'connected');
      await until(() => viewer.states.any((s) => s['state'] == 'connected'));
      expect(viewer.states.last['readOnly'], isTrue, reason: 'the app hides sending');
      gw.indicate(writeOn);
      await until(() => viewer.frames.isNotEmpty);
      viewer.send(9, requestOff);
      await until(() => viewer.results.containsKey(9));
      expect(viewer.results[9], 5);
      expect(gw.requests, isEmpty);
      // Nor hand the connection to an own tunnel.
      viewer.release(true);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(viewer.states.any((s) => s['state'] == 'yielded'), isFalse);
      await viewer.close();
    });

    test('verbindet nach Trennung sofort neu', () async {
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => bus.state == 'connected');
      gw.kick();
      await until(() => gw.connects == 2 && bus.state == 'connected');
      expect(bus.lastLost, isNotNull);
    });

    test('Tunnel für den Busmonitor freigeben, zurücknehmen und beim Trennen zurückholen', () async {
      final a = await client();
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => bus.state == 'connected');
      a.release(true);
      await until(() => a.states.any((s) => s['state'] == 'yielded'));
      expect(bus.state, 'yielded');
      // Konfiguration ändern verbindet nicht vorzeitig neu.
      await bus.update({'tunnelAddress': '1.1.241'});
      expect(bus.state, 'yielded');
      var before = gw.connects;
      a.release(false);
      await until(() => gw.connects > before && bus.state == 'connected');

      a.release(true);
      await until(() => bus.state == 'yielded');
      before = gw.connects;
      await a.close();
      await until(() => gw.connects > before && bus.state == 'connected');
    });

    test('Ereignisse für Home Assistant: Bus verbunden, Wächter, Bus getrennt', () async {
      final events = <(String, Map<String, Object?>)>[];
      final dir = await Directory.systemTemp.createTemp('knx_bus_events');
      final own = BusService(
        dir,
        describe: (_, _) async => null,
        event: (type, data) async => events.add((type, data)),
        installation: {'id': 'a', 'name': 'Zuhause'},
      );
      await own.start();
      // Zweistufige Adressen: Das Ereignis nutzt den Stil des Projekts.
      await File('${dir.path}/catalog.json').writeAsString(jsonEncode({'style': 'twoLevel', 'groups': <Object?>[]}));
      await File('${dir.path}/watch_rules.json').writeAsString(
        jsonEncode({
          'rules': [
            {
              'id': 'licht',
              'address': 0x0A03,
              'label': '1/2/3 Licht',
              'check': {'any': true},
            },
          ],
        }),
      );
      await own.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => events.any((e) => e.$1 == 'knx_monitor_bus'));
      expect(events.first.$2, {'connected': true, 'state': 'connected', 'installation': 'Zuhause'});

      gw.indicate(writeOn);
      await until(() => events.any((e) => e.$1 == 'knx_monitor_watcher'));
      final hit = events.firstWhere((e) => e.$1 == 'knx_monitor_watcher').$2;
      expect(hit['watcher_id'], 'licht');
      expect(hit['address'], '1/515');
      expect(hit['source'], '1.1.5');
      expect(hit['raw'], '01');
      expect(hit['installation'], 'Zuhause');
      expect(hit.containsKey('value'), isFalse);

      // Gateway beendet den Tunnel und ist danach weg: genau ein „getrennt“,
      // nicht eines je Verbindungsversuch.
      gw.kick();
      await gw.close();
      await until(
        () => events.where((e) => e.$1 == 'knx_monitor_bus').length == 2,
        timeout: const Duration(seconds: 5),
      );
      await Future<void>.delayed(const Duration(seconds: 4));
      final bus = events.where((e) => e.$1 == 'knx_monitor_bus').toList();
      expect(bus, hasLength(2));
      expect(bus.last.$2['connected'], isFalse);
      await own.shutdown();
      await dir.delete(recursive: true);
    });

    test('Wächter: Mitteilung an Home Assistant und Treffer an die Ansicht', () async {
      await File('${data.path}/watch_rules.json').writeAsString(
        jsonEncode({
          'rules': [
            {
              'id': 'w1',
              'address': 0x0A03,
              'name': 'Licht',
              'label': '1/2/3 Licht',
              'check': {'any': true},
            },
          ],
        }),
      );
      final a = await client();
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => bus.state == 'connected');
      gw.indicate(writeOn);
      await until(() => a.hits.isNotEmpty);
      expect(a.hits.single['ids'], ['w1']);
      expect((a.hits.single['line']! as Map)['d'], 0x0A03);
      expect(notes, contains('Wächter: Licht'));
      await a.close();
    });

    test('Gerätesitzung exklusiv je Ansicht', () async {
      final a = await client();
      final b = await client();
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => bus.state == 'connected');
      final connect = Uint8List.fromList([0x11, 0x00, 0xB0, 0x60, 0x00, 0x00, 0x11, 0x05, 0x00, 0x80]);
      final disconnect = Uint8List.fromList([0x11, 0x00, 0xB0, 0x60, 0x00, 0x00, 0x11, 0x05, 0x00, 0x81]);
      a.send(1, connect);
      await until(() => a.results.containsKey(1));
      b.send(2, connect);
      await until(() => b.results.containsKey(2));
      expect(b.results[2], 4); // belegt
      a.send(3, disconnect);
      await until(() => a.results.containsKey(3));
      b.send(4, connect);
      await until(() => b.results.containsKey(4));
      expect(b.results[4], 0);
      await a.close();
      await b.close();
    });

    test('meldet Alarm einmal beim Wechsel in den aktiven Zustand', () async {
      await File('${data.path}/catalog.json').writeAsString(
        jsonEncode({
          'groups': [
            {
              'a': 0x0A03,
              'n': 'Rauchmelder Flur',
              'd': [1, 5],
            },
          ],
        }),
      );
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => bus.state == 'connected');
      gw.indicate(writeOn);
      gw.indicate(writeOn);
      await until(() => notes.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(notes, ['Alarm: Rauchmelder Flur']);
    });

    test('Probeverbinden: gescheiterte neue Verbindung lässt die bisherige stehen', () async {
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => bus.state == 'connected');
      final saved = await File('${data.path}/server.json').readAsString();
      final other = await FakeGateway.start();
      addTearDown(other.close);
      other.full = true;
      await expectLater(
        bus.update({'host': '127.0.0.1', 'port': other.port, 'probe': true}),
        throwsA(isA<BusProbeException>().having((e) => e.problem, 'problem', 'noFreeTunnel')),
      );
      expect(bus.config.port, gw.port);
      expect(await File('${data.path}/server.json').readAsString(), saved);
      await until(() => bus.state == 'connected' && gw.connects == 2);

      // Klappt sie, wird umgestellt – ohne zweiten Verbindungsaufbau.
      other.full = false;
      await bus.update({'host': '127.0.0.1', 'port': other.port, 'probe': true});
      await until(() => bus.state == 'connected');
      expect(bus.config.port, other.port);
      expect(other.connects, 2, reason: 'ein abgelehnter, ein erfolgreicher Versuch');
      expect(jsonDecode(await File('${data.path}/server.json').readAsString())['port'], other.port);
    });

    test('Grund des Fehlers im Status für die Verbindungshilfe', () async {
      gw.full = true;
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await until(() => bus.error != null);
      expect(bus.status()['problem'], 'noFreeTunnel');
    });

    test('kaputte server.json: beiseitelegen, Sicherung übernehmen, sonst Hinweis im Status', () async {
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await bus.update({'retentionDays': 30});
      await bus.shutdown();
      await File('${data.path}/server.json').writeAsString('{kaputt');
      bus = BusService(data, describe: (_, _) async => null);
      await bus.start();
      expect(bus.config.host, '127.0.0.1', reason: 'aus server.json.bak');
      expect(bus.configLost, isFalse);
      expect(data.listSync().map((f) => f.uri.pathSegments.last), contains(startsWith('server.json.corrupt-')));

      await bus.shutdown();
      await File('${data.path}/server.json').writeAsString('{kaputt');
      await File('${data.path}/server.json.bak').delete();
      bus = BusService(data, describe: (_, _) async => null);
      await bus.start();
      expect(bus.config.enabled, isFalse);
      expect(bus.status()['configLost'], isTrue);
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      expect(bus.status().containsKey('configLost'), isFalse);
    });

    test('kaputte server.json: nichts wird nach Alter gelöscht, bis die Aufbewahrung neu gesetzt ist', () async {
      await bus.update({'retentionDays': 365});
      await bus.shutdown();
      final old = Recorder.dayName(DateTime.now().subtract(const Duration(days: 100)));
      final history = Directory('${data.path}/history')..createSync();
      File('${history.path}/$old.ndjson').writeAsStringSync('{"t":1}\n');
      await File('${data.path}/server.json').writeAsString('{kaputt');

      // Ohne Einstellungen gälten 7 Tage: der alte Tag bliebe nicht.
      bus = BusService(data, describe: (_, _) async => null);
      await bus.start();
      expect(bus.config.retentionDays, 7);
      expect(bus.status()['retentionUnconfirmed'], isTrue);
      expect(File('${history.path}/$old.ndjson.gz').existsSync(), isTrue);

      // Neu verbinden bestätigt die Aufbewahrung nicht, auch nicht über einen Neustart.
      await bus.update({'enabled': false, 'host': '127.0.0.1'});
      await bus.shutdown();
      bus = BusService(data, describe: (_, _) async => null);
      await bus.start();
      expect(bus.status()['retentionUnconfirmed'], isTrue);
      expect(File('${history.path}/$old.ndjson.gz').existsSync(), isTrue);

      await bus.update({'retentionDays': 7});
      expect(bus.status().containsKey('retentionUnconfirmed'), isFalse);
      expect(File('${history.path}/$old.ndjson.gz').existsSync(), isFalse);
    });

    test('server.json gone: backup taken over, retention unconfirmed', () async {
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': gw.port});
      await bus.update({'retentionDays': 365});
      await bus.shutdown();
      await File('${data.path}/server.json').delete();
      bus = BusService(data, describe: (_, _) async => null);
      await bus.start();
      expect(bus.config.host, '127.0.0.1', reason: 'from server.json.bak');
      expect(bus.configLost, isFalse);
      expect(bus.status()['retentionUnconfirmed'], isTrue);
      expect(File('${data.path}/server.json').existsSync(), isTrue);
    });

    test('server.json and backup gone, history there: nothing expires by age', () async {
      await bus.update({'retentionDays': 365});
      await bus.shutdown();
      final old = Recorder.dayName(DateTime.now().subtract(const Duration(days: 100)));
      final history = Directory('${data.path}/history')..createSync();
      File('${history.path}/$old.ndjson').writeAsStringSync('{"t":1}\n');
      await File('${data.path}/server.json').delete();
      await File('${data.path}/server.json.bak').delete().catchError((Object _) => File(''));
      bus = BusService(data, describe: (_, _) async => null);
      await bus.start();
      expect(bus.config.retentionDays, 7);
      expect(bus.status()['retentionUnconfirmed'], isTrue);
      expect(bus.status()['configLost'], isTrue);
      expect(File('${history.path}/$old.ndjson.gz').existsSync(), isTrue);
    });

    test('a new installation without server.json is no lost one', () async {
      await bus.shutdown();
      final fresh = await Directory.systemTemp.createTemp('knx_fresh');
      addTearDown(() => fresh.delete(recursive: true));
      final b = BusService(fresh, describe: (_, _) async => null);
      await b.start();
      expect(b.status().containsKey('retentionUnconfirmed'), isFalse);
      expect(b.status().containsKey('configLost'), isFalse);
      await b.shutdown();
    });

    test('Verbindung, die sofort wieder abreißt: nicht im Kreis neu verbinden', () async {
      await bus.shutdown();
      var connects = 0;
      bus = BusService(
        data,
        describe: (_, _) async => null,
        link: (_) {
          connects++;
          return _DroppingLink();
        },
      );
      await bus.start();
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': 1});
      await Future<void>.delayed(const Duration(milliseconds: 400));
      // Erste Wartezeit ist 1 s; ohne sie wären es hunderte Versuche.
      expect(connects, lessThanOrEqualTo(2));
    });

    test('ohne Gateway: nicht verbunden, versucht weiter', () async {
      await bus.update({'enabled': true, 'host': '127.0.0.1', 'port': 1});
      await until(() => bus.error != null, timeout: const Duration(seconds: 8));
      expect(bus.state, isNot('connected'));
    });

    test('Status gibt Passwörter nicht heraus', () async {
      await bus.update({
        'secure': {'userId': 2, 'userPassword': 'geheim'},
      });
      final json = jsonEncode(bus.status());
      expect(json, isNot(contains('geheim')));
      expect(json, contains('"hasUserPassword":true'));
      // leeres Passwort aus der App = unverändert
      await bus.update({
        'secure': {'userId': 2, 'userPassword': ''},
      });
      expect(bus.config.secure['userPassword'], 'geheim');
    });
  });

  test('Telegramme heute: nach dem Neustart aus der Aufzeichnung des Tages vorbelegt', () async {
    final data = await Directory.systemTemp.createTemp('knx_today');
    addTearDown(() => data.delete(recursive: true));
    final now = DateTime.now();
    final dir = Directory('${data.path}/history')..createSync();
    final earlier = now.subtract(const Duration(seconds: 5)).microsecondsSinceEpoch;
    final later = now.add(const Duration(hours: 1)).microsecondsSinceEpoch;
    File('${dir.path}/${Recorder.dayName(now)}.ndjson').writeAsStringSync(
      [
        for (var i = 0; i < 3; i++) jsonEncode({'t': earlier + i, 'd': 0x0A03, 's': 0x1105}),
        // After the start: counted by the running server itself, not twice.
        jsonEncode({'t': later, 'd': 0x0A03, 's': 0x1105}),
        '',
      ].join('\n'),
    );
    final bus = BusService(
      data,
      notify: ({required id, required title, required message}) async {},
      describe: (_, _) async => null,
    );
    await bus.start();
    addTearDown(bus.shutdown);
    await bus.todayCounted;
    expect(bus.today, 3);
    expect(bus.status()['today'], 3);
  });

  group('Recorder', () {
    late Directory data;
    setUp(() async => data = await Directory.systemTemp.createTemp('knx_rec'));
    tearDown(() => data.delete(recursive: true));

    test('packt alte Tage, liest sie gleich, räumt nach Tagen auf', () async {
      final dir = Directory('${data.path}/history')..createSync();
      final now = DateTime.now();
      String day(int back) => Recorder.dayName(DateTime(now.year, now.month, now.day - back));
      File('${dir.path}/${day(1)}.ndjson').writeAsStringSync('{"t":1}\n');
      File('${dir.path}/${day(10)}.ndjson').writeAsStringSync('{"t":2}\n');
      File('${dir.path}/${day(0)}.ndjson').writeAsStringSync('{"t":3}\n');
      final rec = Recorder(data, retentionDays: 7);
      await rec.start();
      final names = dir.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(names, {'${day(1)}.ndjson.gz', '${day(0)}.ndjson'});
      final unpacked = utf8.decode(gzip.decode(File('${dir.path}/${day(1)}.ndjson.gz').readAsBytesSync()));
      expect(unpacked, '{"t":1}\n');
    });

    test('Größenlimit löscht älteste Tage, nie heute', () async {
      final dir = Directory('${data.path}/history')..createSync();
      final now = DateTime.now();
      String day(int back) => Recorder.dayName(DateTime(now.year, now.month, now.day - back));
      final big = 'x' * (600 * 1024);
      for (final back in [0, 1, 2]) {
        File('${dir.path}/${day(back)}.ndjson.gz').writeAsStringSync(big);
      }
      final rec = Recorder(data, retentionDays: 30, maxMegabytes: 1)..retentionDays = 30;
      await rec.start();
      final names = dir.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(names, {'${day(0)}.ndjson.gz'});
    });

    test('Auswertung: Heatmap, Tage, aktivste Adressen und Absender', () async {
      final rec = Recorder(data, flushInterval: const Duration(hours: 1));
      await rec.start();
      final now = DateTime.now();
      final monday9 = DateTime(now.year, now.month, now.day, 9);
      for (var i = 0; i < 3; i++) {
        rec.add({'t': monday9.microsecondsSinceEpoch, 's': 0x1105, 'd': 0x0A03, 'y': 2, 'x': '01'});
      }
      rec.add({'t': monday9.microsecondsSinceEpoch, 's': 0x1126, 'd': 0x0A04, 'y': 2, 'x': '01', 'o': true});
      final stats = await rec.stats(1);
      expect(stats['total'], 4);
      expect((stats['heatmap']! as List)[monday9.weekday - 1][9], 4);
      expect(stats['groups'], [
        [0x0A03, 3],
        [0x0A04, 1],
      ]);
      expect(stats['senders'], [
        [0x1105, 3],
      ]);
    });

    test('voller Puffer zählt verworfene Telegramme', () {
      final rec = Recorder(data, flushInterval: const Duration(hours: 1));
      for (var i = 0; i < Recorder.maxBuffered + 3; i++) {
        rec.add({'t': i});
      }
      expect(rec.dropped, 3);
    });
  });

  test('Verfügbarkeit erklärt Lücken', () async {
    final data = await Directory.systemTemp.createTemp('knx_avail');
    addTearDown(() => data.delete(recursive: true));
    final a = Availability(data);
    final t0 = DateTime(2026, 10, 1, 12);
    for (var m = 0; m < 5; m++) {
      await a.beat(connected: true, telegrams: 3, now: t0.add(Duration(minutes: m)));
    }
    // Verbindung weg
    await a.beat(connected: false, telegrams: 0, now: t0.add(const Duration(minutes: 5)));
    await a.beat(connected: false, telegrams: 0, now: t0.add(const Duration(minutes: 6)));
    await a.beat(connected: true, telegrams: 1, now: t0.add(const Duration(minutes: 7)));
    // Add-on lief eine Stunde nicht
    await a.beat(connected: true, telegrams: 2, now: t0.add(const Duration(minutes: 67)));
    final outages = await a.outages(t0, t0.add(const Duration(minutes: 67)));
    expect(outages.map((o) => o['kind']), ['disconnected', 'offline']);
    expect(outages.first['from'], t0.add(const Duration(minutes: 4)).millisecondsSinceEpoch);
    expect(outages.first['to'], t0.add(const Duration(minutes: 7)).millisecondsSinceEpoch);
  });

  test('drops keep their reason, also when they reconnect within the minute', () async {
    final data = await Directory.systemTemp.createTemp('knx_avail');
    addTearDown(() => data.delete(recursive: true));
    final a = Availability(data);
    final t0 = DateTime(2026, 11, 9, 12);
    for (var m = 0; m < 10; m++) {
      await a.beat(
        connected: m != 6,
        telegrams: 3,
        now: t0.add(Duration(minutes: m)),
      );
    }
    // Short drop between two heartbeats: invisible in the heartbeats alone.
    await a.connectionEvent(reason: 'Gira X1: Tunnel beendet', now: t0.add(const Duration(minutes: 2, seconds: 10)));
    await a.connectionEvent(now: t0.add(const Duration(minutes: 2, seconds: 13)));
    // Longer drop, seen by the heartbeat at minute 6 too.
    await a.connectionEvent(reason: 'Gira X1: keine Antwort', now: t0.add(const Duration(minutes: 5, seconds: 50)));
    await a.connectionEvent(now: t0.add(const Duration(minutes: 6, seconds: 40)));
    final outages = await a.outages(t0, t0.add(const Duration(minutes: 9)));
    expect(outages, hasLength(2));
    expect(outages.first, {
      'from': t0.add(const Duration(minutes: 2, seconds: 10)).millisecondsSinceEpoch,
      'to': t0.add(const Duration(minutes: 2, seconds: 13)).millisecondsSinceEpoch,
      'kind': 'disconnected',
      'reason': 'Gira X1: Tunnel beendet',
    });
    expect(outages.last['from'], t0.add(const Duration(minutes: 5)).millisecondsSinceEpoch);
    expect(outages.last['reason'], 'Gira X1: keine Antwort');
    // Event lines are no heartbeats: the share stays as before.
    expect(await a.ratio(t0, t0.add(const Duration(minutes: 9))), closeTo(7 / 9, 0.001));
  });

  test('a tap point that was not reachable is a gap of its own, not a bus outage', () async {
    final data = await Directory.systemTemp.createTemp('knx_avail');
    addTearDown(() => data.delete(recursive: true));
    final a = Availability(data);
    final t0 = DateTime(2026, 11, 9, 12);
    for (var m = 0; m < 10; m++) {
      await a.beat(connected: true, telegrams: 3, now: t0.add(Duration(minutes: m)));
    }
    await a.connectionEvent(reason: 'keine Antwort', tap: 'Linie 1.2', now: t0.add(const Duration(minutes: 2)));
    await a.connectionEvent(tap: 'Linie 1.2', now: t0.add(const Duration(minutes: 5)));
    await a.connectionEvent(reason: 'VPN weg', tap: 'Ferienhaus', now: t0.add(const Duration(minutes: 8)));
    final to = t0.add(const Duration(minutes: 9));
    // Without taps: as before, the bus was connected throughout.
    expect(await a.outages(t0, to), isEmpty);
    expect(await a.ratio(t0, to), 1.0);
    final gaps = await a.outages(t0, to, taps: true);
    expect(gaps, [
      {
        'from': t0.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
        'to': t0.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
        'kind': 'tap',
        'tap': 'Linie 1.2',
        'reason': 'keine Antwort',
      },
      {
        'from': t0.add(const Duration(minutes: 8)).millisecondsSinceEpoch,
        'to': to.millisecondsSinceEpoch,
        'kind': 'tap',
        'tap': 'Ferienhaus',
        'reason': 'VPN weg',
      },
    ]);
  });

  test('requests with invalid settings are rejected instead of clamped', () {
    expect(BusConfig.invalidChange({'retentionDays': 30, 'port': 3671, 'host': 'gw'}), isNull);
    expect(BusConfig.invalidChange({'retentionDays': 0}), isNull, reason: 'off is a valid choice');
    for (final bad in <Map<String, Object?>>[
      {'retentionDays': -5},
      {'retentionDays': '7'},
      {'retentionDays': 1e309},
      {'retentionDays': 99999999999},
      {'port': 0},
      {'maxMegabytes': 1},
      {'flushSeconds': 601},
      {'host': 42},
      {'secure': 'x'},
      {'enabled': 'false'},
      {'fallback': 0},
    ]) {
      expect(BusConfig.invalidChange(bad), isNotNull, reason: '$bad');
    }
  });
}

class _WsClient {
  _WsClient(this.ws, this.server) {
    ws.listen((m) {
      final b = m as List<int>;
      switch (b[0]) {
        case 0x01:
          frames.add(Uint8List.fromList(b.sublist(1)));
        case 0x02:
          states.add(jsonDecode(utf8.decode(b.sublist(1))) as Map<String, Object?>);
        case 0x03:
          hits.add(jsonDecode(utf8.decode(b.sublist(1))) as Map<String, Object?>);
        case 0x11:
          results[(b[1] << 8) | b[2]] = b[3];
      }
    });
  }

  final WebSocket ws;
  final HttpServer server;
  final frames = <Uint8List>[];
  final states = <Map<String, Object?>>[];
  final hits = <Map<String, Object?>>[];
  final results = <int, int>{};

  void send(int id, Uint8List cemi) => ws.add(Uint8List.fromList([0x10, id >> 8, id & 0xFF, ...cemi]));

  void release(bool release) => ws.add(Uint8List.fromList([0x12, release ? 1 : 0]));

  Future<void> close() async {
    await ws.close();
    await server.close(force: true);
  }
}

/// Gateway, das die Verbindung annimmt und sofort wieder trennt.
class _DroppingLink implements BusLink {
  @override
  Stream<Uint8List> get frames => const Stream.empty();
  @override
  int? get address => 0x1101;
  @override
  String get label => 'Test';
  @override
  Future<void> connect() async {}
  @override
  Future<void> send(Uint8List cemi) async {}
  @override
  Future<String> get lost async => 'Getrennt';
  @override
  Future<void> close() async {}
}
