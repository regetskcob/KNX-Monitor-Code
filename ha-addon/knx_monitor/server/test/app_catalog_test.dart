import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:knx_monitor_server/bus.dart';
import 'package:knx_monitor_server/files.dart';
import 'package:knx_monitor_server/src/catalog_info.dart';
import 'package:test/test.dart';

/// Names learned by teach-in (`learned.json`) reach everything on the server that resolves names,
/// merged exactly as the app does (`mergeLearned`, `withNames` in lib/model/teach_in.dart).
void main() {
  Map<String, Object?> ga(int a, String n, {String? p, List<int?>? d}) => {'a': a, 'n': n, 'p': p, 'd': ?d};
  Map<String, Object?> catalog(
    List<Map<String, Object?>> groups, {
    List<Map<String, Object?>> devices = const [],
    String? style,
  }) => {'project': 'Haus', 'style': ?style, 'groups': groups, 'devices': devices};
  Map<int, Map<String, Object?>> byAddress(Map<String, Object?> c) => {
    for (final g in (c['groups']! as List).cast<Map<String, Object?>>()) g['a']! as int: g,
  };

  group('merge like the app', () {
    test('ohne Angelerntes bleibt das Projekt unverändert (alte Box ohne learned.json)', () {
      final project = catalog([ga(1, 'Licht')]);
      expect(mergeAppCatalog(project, null, const {}), same(project));
      expect(mergeAppCatalog(project, catalog([]), const {}), same(project));
    });

    test('ohne Projekt gilt das Angelernte samt Stil', () {
      final learned = catalog([ga(5, 'Küche')], style: 'twoLevel');
      expect(mergeAppCatalog(null, learned, const {}), same(learned));
    });

    test('Projektname hat Vorrang, angelernter Name füllt Lücken', () {
      final merged = byAddress(
        mergeAppCatalog(
          catalog([
            ga(1, 'Licht Bad', d: [1, 1]),
            ga(2, '0/0/2'),
            ga(3, 'Neue Gruppenadresse', p: 'EG'),
          ]),
          catalog([ga(1, 'Bad'), ga(2, 'Küche Decke'), ga(3, 'Flur', p: 'Flur'), ga(9, 'Garage')]),
          const {},
        ),
      );
      expect(merged[1]!['n'], 'Licht Bad');
      expect(merged[2]!['n'], 'Küche Decke', reason: 'die ETS-Vorgabe zählt nicht als Name');
      expect(merged[3]!['n'], 'Flur');
      expect(merged[3]!['p'], 'EG', reason: 'Raum bleibt aus dem Projekt');
      expect(merged[9]!['n'], 'Garage', reason: 'fehlt im Projekt: angelernt');
    });

    test('Standardname im Stil des Projekts, nicht des Angelernten', () {
      final merged = byAddress(
        mergeAppCatalog(catalog([ga(2, '0/2')], style: 'twoLevel'), catalog([ga(2, 'Küche')]), const {}),
      );
      expect(merged[2]!['n'], 'Küche');
      final threeLevel = byAddress(mergeAppCatalog(catalog([ga(2, '0/2')]), catalog([ga(2, 'Küche')]), const {}));
      expect(threeLevel[2]!['n'], '0/2', reason: 'in dreistufiger Darstellung ist 0/2 ein echter Name');
    });

    test('fehlender Typ kommt aus dem Angelernten, vorhandener bleibt', () {
      final merged = byAddress(
        mergeAppCatalog(
          catalog([
            ga(1, 'Licht'),
            ga(2, 'Dimmer', d: [5, 1]),
          ]),
          catalog([
            ga(1, 'x', d: [1, 1]),
            ga(2, 'y', d: [1, 1]),
          ]),
          const {},
        ),
      );
      expect(merged[1]!['d'], [1, 1]);
      expect(merged[1]!['n'], 'Licht');
      expect(merged[2]!['d'], [5, 1]);
    });

    test('Geräte: Projekt vor Angelerntem', () {
      final merged = mergeAppCatalog(
        catalog(
          [ga(1, 'Licht')],
          devices: [
            {'a': 0x1101, 'n': 'Aktor'},
          ],
        ),
        catalog(
          [],
          devices: [
            {'a': 0x1101, 'n': 'Taster'},
            {'a': 0x1102, 'n': 'Taster Küche'},
          ],
        ),
        const {},
      );
      expect(
        {for (final d in (merged['devices']! as List).cast<Map<String, Object?>>()) d['a']: d['n']},
        {0x1101: 'Aktor', 0x1102: 'Taster Küche'},
      );
    });

    test('korrigierte Namen ersetzen beides, unbekannte Adressen bleiben weg', () {
      final merged = byAddress(
        mergeAppCatalog(catalog([ga(1, 'Licht')]), catalog([ga(9, 'Garage')]), {1: 'Licht Bad', 9: 'Carport', 7: 'x'}),
      );
      expect(merged[1]!['n'], 'Licht Bad');
      expect(merged[9]!['n'], 'Carport');
      expect(merged.containsKey(7), isFalse);
    });
  });

  group('files in the data folder', () {
    late Directory data;
    setUp(() async => data = await Directory.systemTemp.createTemp('app_catalog'));
    tearDown(() => data.delete(recursive: true));

    Future<void> write(String name, Object json) => File('${data.path}/$name').writeAsString(jsonEncode(json));

    test('ohne Dateien kein Katalog, kaputtes learned.json schadet nicht', () async {
      expect(await loadAppCatalog(data), isNull);
      await write('catalog.json', catalog([ga(1, 'Licht')]));
      await File('${data.path}/learned.json').writeAsString('{kaputt');
      final c = await loadAppCatalog(data);
      expect(byAddress(c!)[1]!['n'], 'Licht');
    });

    test('Projektprüfung und Namen sehen das Angelernte, die ETS-Übergabe nicht', () async {
      await write('catalog.json', catalog([ga(1, 'Licht')]));
      await write(
        'learned.json',
        catalog(
          [ga(9, 'Garage')],
          devices: [
            {'a': 0x1102, 'n': 'Taster'},
          ],
        ),
      );
      await write('name_overrides.json', {'1': 'Licht Bad'});
      final merged = await LintCatalog.load(data);
      expect(merged.groups[9]?.name, 'Garage');
      expect(merged.groups[1]?.name, 'Licht Bad');
      expect(merged.devices[0x1102]?.name, 'Taster');
      final project = await LintCatalog.load(data, projectOnly: true);
      expect(project.groups.keys, [1]);
      expect(project.groups[1]?.name, 'Licht', reason: 'die Korrektur wird erst in der Übergabe zur Umbenennung');
    });

    test('nur Angelerntes, kein Projekt: Namen trotzdem da', () async {
      await write('learned.json', catalog([ga(9, 'Garage')]));
      expect((await LintCatalog.load(data)).groups[9]?.name, 'Garage');
      expect((await LintCatalog.load(data, projectOnly: true)).isEmpty, isTrue);
    });

    test('Mitteilungen: Umbenennen und Vergessen kommen an', () async {
      final alarms = AlarmWatch(data, notify: ({required id, required title, required message}) async {});
      await write('learned.json', catalog([ga(9, 'Rauchmelder Flur')]));
      await alarms.loadCatalog();
      expect(alarms.nameOf(9), 'Rauchmelder Flur');
      expect(alarms.kindOf(9), 'alarm');
      final file = File('${data.path}/learned.json');
      await write('learned.json', catalog([ga(9, 'Rauchmelder Keller')]));
      await file.setLastModified(DateTime.now().add(const Duration(minutes: 1)));
      await alarms.loadCatalog();
      expect(alarms.nameOf(9), 'Rauchmelder Keller');
      await write('learned.json', catalog([]));
      await file.setLastModified(DateTime.now().add(const Duration(minutes: 2)));
      await alarms.loadCatalog();
      expect(alarms.nameOf(9), isNull);
    });

    test('Mitteilungen: Datenpunkttyp nur mit Haupttyp schaltet sie nicht ab', () async {
      final alarms = AlarmWatch(data, notify: ({required id, required title, required message}) async {});
      await write(
        'learned.json',
        catalog([
          ga(9, 'Rauchmelder Flur', d: [1]),
          ga(10, 'Licht', d: []),
        ]),
      );
      await alarms.loadCatalog();
      expect(alarms.nameOf(9), 'Rauchmelder Flur');
      expect(alarms.dptMainOf(9), 1);
      expect(alarms.nameOf(10), 'Licht');
    });

    test('Telegrammstrom: angelernte Gerätenamen, auch ohne Projekt', () async {
      var now = DateTime(2026, 11, 30);
      final info = CatalogInfo(clock: () => now);
      await write(
        'learned.json',
        catalog(
          [],
          devices: [
            {'a': 0x1102, 'n': 'Taster Küche'},
          ],
        ),
      );
      info.poll(data);
      await info.ready;
      expect(info.deviceName(0x1102), 'Taster Küche');
      expect(info.project, isNull, reason: 'Angelerntes ist kein Projektstand');
      await write(
        'catalog.json',
        catalog(
          [],
          devices: [
            {'a': 0x1101, 'n': 'Aktor'},
          ],
        ),
      );
      now = now.add(const Duration(seconds: 11));
      info.poll(data);
      await info.ready;
      expect(info.deviceName(0x1101), 'Aktor');
      expect(info.deviceName(0x1102), 'Taster Küche');
      final id = info.project!['id'];
      await write(
        'learned.json',
        catalog(
          [],
          devices: [
            {'a': 0x1102, 'n': 'Taster Bad'},
          ],
        ),
      );
      await File('${data.path}/learned.json').setLastModified(DateTime.now().add(const Duration(minutes: 1)));
      now = now.add(const Duration(seconds: 11));
      info.poll(data);
      await info.ready;
      expect(info.deviceName(0x1102), 'Taster Bad');
      expect(info.project!['id'], id, reason: 'umbenennen ändert den Projektstand nicht');
    });

    test('Telegrammstrom: ein halb geschriebenes learned.json wird beim nächsten Mal neu gelesen', () async {
      var now = DateTime(2026, 11, 30);
      final info = CatalogInfo(clock: () => now);
      final file = File('${data.path}/learned.json');
      await file.writeAsString('{"groups": [');
      final at = DateTime(2026, 11, 30, 12);
      await file.setLastModified(at);
      info.poll(data);
      await info.ready;
      expect(info.deviceName(0x1102), isNull);
      // Fertig geschrieben, dieselbe Änderungszeit (auf groben Dateisystemen gleich).
      await write(
        'learned.json',
        catalog(
          [],
          devices: [
            {'a': 0x1102, 'n': 'Taster Küche'},
          ],
        ),
      );
      await file.setLastModified(at);
      now = now.add(const Duration(seconds: 11));
      info.poll(data);
      await info.ready;
      expect(info.deviceName(0x1102), 'Taster Küche');
    });
  });

  group('validation', () {
    List<int> bytes(Object json) => utf8.encode(jsonEncode(json));

    test('was die App schreibt, geht durch', () {
      expect(
        invalidAppFile(
          'learned.json',
          bytes({'project': null, 'groups': <Object?>[], 'devices': <Object?>[], 'manufacturers': <String, Object?>{}}),
        ),
        isNull,
      );
      expect(
        invalidAppFile(
          'learned.json',
          bytes(
            catalog(
              [
                ga(2049, 'Licht', p: 'Küche', d: [1, 1]),
                ga(3, 'Wert', d: [9, null]),
                {
                  'a': 4,
                  'n': 'Schalten',
                  'ds': 'Licht',
                  'l': [
                    {'d': 0x1101, 'o': 3, 't': 'Taste', 's': true, 'f': 'CWT', 'r': 'O-1'},
                  ],
                },
              ],
              devices: [
                {
                  'a': 0x1101,
                  'n': 'Taster',
                  'l': 'Küche',
                  'p': 'Taster 4fach',
                  'm': 'MDT',
                  'mi': 'M-0083',
                  'on': 'BE-TA55',
                  'ds': null,
                  'sn': '0083:1',
                  'tu': 0x1100,
                  'pd': ['application'],
                },
              ],
            ),
          ),
        ),
        isNull,
      );
      expect(invalidAppFile('name_overrides.json', bytes({'2049': 'Licht Bad'})), isNull);
      expect(invalidAppFile('catalog.json', utf8.encode('egal')), isNull, reason: 'prüft nur die Namensdateien');
    });

    test('Kaputtes wird abgewiesen', () {
      for (final bad in <Object>[
        <Object?>[],
        {'devices': <Object?>[]},
        {'groups': 'x'},
        {
          'groups': [
            {'a': 70000, 'n': 'x'},
          ],
        },
        {
          'groups': [
            {'a': 1},
          ],
        },
        {
          'groups': [
            {'a': 1, 'n': 'x', 'd': 'DPT1'},
          ],
        },
        {
          'groups': [
            {'a': 1, 'n': 'x' * (maxLearnedName + 1)},
          ],
        },
        {
          'groups': <Object?>[],
          'devices': [
            {'a': '1.1.1', 'n': 'x'},
          ],
        },
        {'groups': <Object?>[], 'style': 'vierstufig'},
        // Readers take the sub type from the second entry and convert every field below hard.
        {
          'groups': [
            {
              'a': 1,
              'n': 'x',
              'd': [9],
            },
          ],
        },
        {
          'groups': [
            {
              'a': 1,
              'n': 'x',
              'd': [9, 1, 2],
            },
          ],
        },
        {
          'groups': [
            {'a': 1, 'n': 'x', 'ds': 5},
          ],
        },
        {
          'groups': [
            {'a': 1, 'n': 'x', 'l': 'x'},
          ],
        },
        {
          'groups': [
            {
              'a': 1,
              'n': 'x',
              'l': [
                {'d': '1.1.1'},
              ],
            },
          ],
        },
        {
          'groups': [
            {
              'a': 1,
              'n': 'x',
              'l': [
                {'d': 1, 'o': 'x'},
              ],
            },
          ],
        },
        for (final field in ['p', 'm', 'mi', 'on', 'l', 'ds', 'sn', 'tu', 'pd'])
          {
            'groups': <Object?>[],
            'devices': [
              {'a': 1, 'n': 'x', field: field == 'tu' || field == 'pd' ? 'x' : 5},
            ],
          },
        {'groups': <Object?>[], 'project': 5},
        {
          'groups': <Object?>[],
          'manufacturers': {'x': 'MDT'},
        },
        {
          'groups': <Object?>[],
          'manufacturers': {'131': 5},
        },
        {'groups': <Object?>[], 'xs': 5},
      ]) {
        expect(invalidAppFile('learned.json', bytes(bad)), isNotNull, reason: jsonEncode(bad));
      }
      expect(invalidAppFile('learned.json', utf8.encode('{kaputt')), isNotNull);
      expect(invalidAppFile('name_overrides.json', bytes({'x': 'Licht'})), isNotNull);
      expect(invalidAppFile('name_overrides.json', bytes({'1': 5})), isNotNull);
    });

    group('über die Datei-API', () {
      late Directory data;
      late HttpServer server;
      final client = HttpClient();
      setUp(() async {
        data = await Directory.systemTemp.createTemp('app_catalog_api');
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) => serveFile(request, data, request.uri.path.substring(1)));
      });
      tearDown(() async {
        await server.close(force: true);
        await data.delete(recursive: true);
      });

      Future<int> send(String method, String path, String body) async {
        final request = await client.openUrl(method, Uri.parse('http://127.0.0.1:${server.port}/$path'));
        request.write(body);
        final response = await request.close();
        await response.drain<void>();
        return response.statusCode;
      }

      test('gültig gespeichert, ungültig abgewiesen und alter Stand bleibt', () async {
        final good = jsonEncode(catalog([ga(1, 'Licht')]));
        expect(await send('PUT', 'learned.json', good), HttpStatus.noContent);
        expect(await send('PUT', 'learned.json', '{"groups":[{"a":"1/0/1"}]}'), HttpStatus.badRequest);
        expect(File('${data.path}/learned.json').readAsStringSync(), good);
        expect(await send('POST', 'learned.json', good), HttpStatus.methodNotAllowed, reason: 'anhängen zerstört JSON');
        expect(await send('PUT', 'name_overrides.json', '{"1":null}'), HttpStatus.badRequest);
        expect(await send('PUT', 'name_overrides.json', '{"1":"Licht Bad"}'), HttpStatus.noContent);
      });

      test('bedingtes Schreiben: abgewiesen, wenn die Datei seit dem Lesen geändert wurde', () async {
        Future<int> put(String body, String basedOn) async {
          final request = await client.openUrl('PUT', Uri.parse('http://127.0.0.1:${server.port}/learned.json'));
          request.headers.set(basedOnHeader, basedOn);
          request.write(body);
          final response = await request.close();
          await response.drain<void>();
          return response.statusCode;
        }

        String hash(String text) => sha256.convert(utf8.encode(text)).toString();
        final first = jsonEncode(catalog([ga(1, 'Licht')]));
        final second = jsonEncode(catalog([ga(2, 'Rollo')]));
        expect(await put(first, 'none'), HttpStatus.noContent);
        // Another device read the missing file too and writes after: refused, the first stays.
        expect(await put(second, 'none'), HttpStatus.conflict);
        expect(File('${data.path}/learned.json').readAsStringSync(), first);
        expect(await put(second, hash(first)), HttpStatus.noContent);
        expect(File('${data.path}/learned.json').readAsStringSync(), second);
        expect(await put(first, hash(first)), HttpStatus.conflict);
      });

      test('Sicherungen der App (.bak, .corrupt-…) werden nicht geprüft', () async {
        expect(await send('PUT', 'learned.json.corrupt-1', '{kaputt'), HttpStatus.noContent);
      });
    });
  });
}
