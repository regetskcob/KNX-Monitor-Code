import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:knx_monitor_server/bus.dart';
import 'package:test/test.dart';

/// Freier Platz, `fsync`-Takt und Aufräumen bei voller Platte.
void main() {
  late Directory data;
  late Directory history;
  late int free;
  late DateTime now;
  late List<String> synced;

  Map<String, Object?> line() => {
    't': DateTime.now().microsecondsSinceEpoch,
    's': 0x1105,
    'd': 0x0A03,
    'y': 2,
    'x': '01',
    'r': '00',
  };

  Recorder recorder({int minFree = 1000}) => Recorder(
    data,
    minFreeBytes: minFree,
    freeSpace: (_) async => free,
    syncFile: (f) async => synced.add(f.uri.pathSegments.last),
    clock: () => now,
  );

  String day(int back) {
    final n = DateTime.now();
    return Recorder.dayName(DateTime(n.year, n.month, n.day - back));
  }

  setUp(() async {
    data = await Directory.systemTemp.createTemp('recorder_space');
    history = Directory('${data.path}/history');
    await history.create();
    free = 1 << 40;
    now = DateTime(2026, 10, 31, 12);
    synced = [];
  });

  tearDown(() => data.delete(recursive: true));

  group('fsync', () {
    test('nicht bei jedem Schreiben, aber im Takt und beim Beenden', () async {
      final r = recorder();
      await r.start();
      r.add(line());
      await r.flush();
      expect(r.written, 1);
      expect(synced, isEmpty, reason: 'alle 5 s auf die SD-Karte hieße der Verschleiß, den das abstellt');

      now = now.add(const Duration(seconds: 10));
      r.add(line());
      await r.flush();
      expect(synced, isEmpty);

      now = now.add(const Duration(seconds: 21));
      r.add(line());
      await r.flush();
      expect(synced, ['${day(0)}.ndjson']);

      synced.clear();
      r.add(line());
      await r.flush(durable: true);
      expect(synced, ['${day(0)}.ndjson'], reason: 'Beim Beenden gehört alles fest auf die Platte');
    });

    test('ohne Änderung kein fsync', () async {
      final r = recorder();
      await r.start();
      now = now.add(const Duration(minutes: 5));
      await r.flush(durable: true);
      expect(synced, isEmpty);
    });

    test('echtes fsync schreibt die Datei und lässt sie unverändert', () async {
      final r = Recorder(data, freeSpace: (_) async => null);
      await r.start();
      r.add(line());
      await r.flush(durable: true);
      expect(await File('${history.path}/${day(0)}.ndjson').readAsLines(), hasLength(1));
    });

    test('Standard bleibt: 5 s sammeln, 30 s bis fest', () {
      final r = Recorder(data);
      expect(r.flushInterval, const Duration(seconds: 5));
      expect(r.syncInterval, const Duration(seconds: 30));
    });
  });

  group('exit', () {
    test('does not wait behind maintenance: lines are put aside and sorted in at the next start', () async {
      Completer<void>? gate;
      final r = Recorder(
        data,
        freeSpace: (_) async {
          await gate?.future;
          return 1 << 40;
        },
        syncFile: (_) async {},
        clock: () => now,
      );
      await r.start();
      gate = Completer<void>();
      // Maintenance hangs (packing a large day on a Pi).
      unawaited(r.maintain());
      await Future<void>.delayed(Duration.zero);
      r.add(line());
      unawaited(r.flush());
      r.add(line());
      await r.flushForExit().timeout(const Duration(seconds: 2));
      final spill = history.listSync().where((f) => f.path.contains('spill-')).toList();
      expect(spill, hasLength(1));
      expect(File(spill.single.path).readAsLinesSync(), hasLength(2));

      // Next start: into the day, the spill file goes.
      final next = Recorder(data, freeSpace: (_) async => 1 << 40, syncFile: (_) async {}, clock: () => now);
      await next.start();
      expect(history.listSync().where((f) => f.path.contains('spill-')), isEmpty);
      // (Packed by the start: the test's clock is another day.)
      List<String> lines() => [
        for (final f in history.listSync().whereType<File>())
          if (f.path.contains(day(0)))
            ...(f.path.endsWith('.gz') ? utf8.decode(gzip.decode(f.readAsBytesSync())) : f.readAsStringSync())
                .split('\n')
                .where((l) => l.isNotEmpty),
      ];
      expect(lines(), hasLength(2));
      // The hanging run ends; its queued batch was saved already and is not written twice.
      gate.complete();
      await r.flush();
      expect(lines(), hasLength(2));
    });

    test('a maintenance run queued behind a write counts as busy too', () async {
      Completer<void>? gate;
      final r = Recorder(data, freeSpace: (_) async => 1 << 40, syncFile: (_) async => gate?.future);
      await r.start();
      gate = Completer<void>();
      // A durable write hangs in fsync; maintenance waits behind it, not running yet.
      r.add(line());
      unawaited(r.flush(durable: true));
      unawaited(r.maintain());
      await Future<void>.delayed(Duration.zero);
      r.add(line());
      await r.flushForExit().timeout(const Duration(seconds: 2));
      final spill = history.listSync().where((f) => f.path.contains('spill-')).toList();
      expect(spill, hasLength(1));
      expect(File(spill.single.path).readAsLinesSync(), hasLength(1));
      gate.complete();
      await r.flush();
    });

    test('spill lines survive an interrupted retime finished at the same start', () async {
      final today = day(0);
      final daily = File('${history.path}/$today.ndjson');
      final a = jsonEncode({...line(), 'x': 'AA'});
      daily.writeAsStringSync('$a\n');
      final offset = daily.lengthSync();
      // Retime cut off while appending its part: half of it is in the day already.
      final b = jsonEncode({...line(), 'x': 'BB'});
      daily.writeAsStringSync(b.substring(0, 10), mode: FileMode.append);
      File('${history.path}/$today.ndjson.retime-$offset').writeAsStringSync('$b\n');
      File('${history.path}/unsynced-1.ndjson.retimed').writeAsStringSync('');
      final c = jsonEncode({...line(), 'x': 'CC'});
      File('${history.path}/spill-${DateTime.now().microsecondsSinceEpoch}.ndjson').writeAsStringSync('$c\n');

      await Recorder(data, freeSpace: (_) async => 1 << 40, syncFile: (_) async {}).start();
      expect(daily.readAsLinesSync(), [a, b, c]);
      expect(history.listSync().map((e) => e.uri.pathSegments.last), [today + '.ndjson']);
    });

    test('spill recovery cut off while appending does not duplicate lines', () async {
      final today = day(0);
      final daily = File('${history.path}/$today.ndjson');
      final a = jsonEncode({...line(), 'x': 'AA'});
      daily.writeAsStringSync('$a\n');
      final offset = daily.lengthSync();
      final c = jsonEncode({...line(), 'x': 'CC'});
      // State after a power cut in the middle of the append: mark set, part half applied.
      daily.writeAsStringSync('$c\n', mode: FileMode.append);
      File('${history.path}/$today.ndjson.retime-$offset').writeAsStringSync('$c\n');
      File('${history.path}/spill-123.ndjson.retimed').writeAsStringSync('$c\n');

      await Recorder(data, freeSpace: (_) async => 1 << 40, syncFile: (_) async {}).start();
      expect(daily.readAsLinesSync(), [a, c]);
      expect(history.listSync().map((e) => e.uri.pathSegments.last), [today + '.ndjson']);
    });

    test('spill recovery cut off before its mark: parts dropped, spill sorted in once', () async {
      final today = day(0);
      final daily = File('${history.path}/$today.ndjson');
      final c = jsonEncode({...line(), 'x': 'CC'});
      final mono = jsonEncode({...line(), 'mono': 5});
      File('${history.path}/$today.ndjson.retime-tmp').writeAsStringSync('$c\n');
      File('${history.path}/spill-123000.ndjson').writeAsStringSync('$c\n$mono\n');

      await Recorder(data, freeSpace: (_) async => 1 << 40, syncFile: (_) async {}).start();
      expect(daily.readAsLinesSync(), [c]);
      final names = history.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(names.where((n) => n.contains('retime') || n.startsWith('spill-')), isEmpty);
      final section = names.singleWhere((n) => n.startsWith('unsynced-123'));
      expect(File('${history.path}/$section').readAsLinesSync(), [mono]);
    });

    test('paused: nothing is written', () async {
      final r = recorder();
      await r.start();
      r.paused = true;
      r.add(line());
      await r.flush();
      expect(r.written, 0);
      r.paused = false;
      r.add(line());
      await r.flush();
      expect(r.written, 1);
    });

    test('without maintenance running: written as usual', () async {
      final r = recorder();
      await r.start();
      r.add(line());
      await r.flushForExit();
      expect(File('${history.path}/${day(0)}.ndjson').readAsLinesSync(), hasLength(1));
      expect(synced, isNotEmpty);
    });
  });

  group('Platz', () {
    test('wird es eng, fallen die ältesten Tage, heute bleibt', () async {
      // Incompressible, so each packed day still takes about 1 kB.
      final random = Random(1);
      for (final back in [0, 1, 2, 3]) {
        await File('${history.path}/${day(back)}.ndjson')
            .writeAsString('${base64.encode([for (var i = 0; i < 900; i++) random.nextInt(256)])}\n');
      }
      int bytes() => history.listSync().whereType<File>().fold(0, (sum, f) => sum + f.lengthSync());
      int? before;
      final r = Recorder(
        data,
        retentionDays: 30,
        minFreeBytes: 1000,
        clock: () => now,
        // Whatever is deleted becomes free.
        freeSpace: (_) async => before == null ? 1 << 40 : 100 + before - bytes(),
        syncFile: (_) async {},
      );
      await r.start();
      before = bytes();
      // The start measured already; the next measurement is due in a minute.
      now = now.add(const Duration(minutes: 2));
      r.add(line());
      await r.flush();
      final left = history.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(left, contains(startsWith(day(0))), reason: 'heute bleibt');
      expect(left, isNot(contains(startsWith(day(3)))), reason: 'ältester zuerst');
      expect(left, contains(startsWith(day(1))), reason: 'only as much as needed');
      expect(r.lowSpace, isFalse);
      expect(r.spaceTakenElsewhere, isFalse);
      expect(r.written, 1);
    });

    test('something else fills the disk: the history is not deleted for nothing', () async {
      for (final back in [1, 2, 3]) {
        await File('${history.path}/${day(back)}.ndjson').writeAsString('x\n');
      }
      final reported = <(int, int)>[];
      final r = recorder()..onSpaceTakenElsewhere = (own, free) => reported.add((own, free));
      await r.start();
      // 6 bytes of history could never bring 10 bytes up to 1,500.
      free = 10;
      now = now.add(const Duration(minutes: 2));
      r.add(line());
      await r.flush();
      expect(history.listSync().whereType<File>(), hasLength(3), reason: 'nothing deleted');
      expect(r.lowSpace, isTrue);
      expect(r.spaceTakenElsewhere, isTrue);
      expect(r.written, 0);
      expect(reported.single.$2, 10);
      expect(reported.single.$1, lessThan(1500));
      expect((await r.usage())['lowSpaceElsewhere'], isTrue);
      // Reported once, not every minute.
      now = now.add(const Duration(minutes: 2));
      r.add(line());
      await r.flush();
      expect(reported, hasLength(1));
      // Space freed elsewhere: recording resumes, the flag goes.
      free = 1 << 40;
      now = now.add(const Duration(minutes: 2));
      r.add(line());
      await r.flush();
      expect(r.lowSpace, isFalse);
      expect(r.spaceTakenElsewhere, isFalse);
      expect(r.written, 1);
    });

    test('reicht das nicht: Schreiben hält an, wird gemeldet und läuft wieder an', () async {
      final r = recorder();
      await r.start();
      free = 10;
      now = now.add(const Duration(minutes: 2));
      r.add(line());
      await r.flush();
      expect(r.lowSpace, isTrue);
      expect(r.written, 0);
      expect(r.droppedLowSpace, 1);
      expect(await File('${history.path}/${day(0)}.ndjson').exists(), isFalse);
      final usage = await r.usage();
      expect(usage['lowSpace'], isTrue);
      expect(usage['droppedLowSpace'], 1);
      expect(usage['free'], 10);

      // Knapp über der Grenze: bleibt aus, sonst flattert es.
      free = 1200;
      now = now.add(const Duration(minutes: 2));
      r.add(line());
      await r.flush();
      expect(r.lowSpace, isTrue);

      free = 2000;
      now = now.add(const Duration(minutes: 2));
      r.add(line());
      await r.flush();
      expect(r.lowSpace, isFalse);
      expect(r.written, 1);
      expect((await r.usage())['droppedLowSpace'], 2);
    });

    test('misst höchstens einmal pro Minute', () async {
      var calls = 0;
      final r = Recorder(
        data,
        minFreeBytes: 1000,
        clock: () => now,
        syncFile: (_) async {},
        freeSpace: (_) async {
          calls++;
          return free;
        },
      );
      await r.start();
      final before = calls;
      for (var i = 0; i < 5; i++) {
        r.add(line());
        await r.flush();
      }
      expect(calls, before);
      now = now.add(const Duration(minutes: 1));
      r.add(line());
      await r.flush();
      expect(calls, before + 1);
    });

    test('nicht messbar: schreibt wie bisher', () async {
      final r = Recorder(data, freeSpace: (_) async => null, clock: () => now);
      await r.start();
      r.add(line());
      await r.flush();
      expect(r.written, 1);
      expect(r.lowSpace, isFalse);
    });

    test('Schreibfehler werden gezählt, nicht verschluckt', () async {
      final r = recorder();
      await r.start();
      // Ordner statt Datei: FileSystemException beim Schreiben, wie bei voller Platte.
      await Directory('${history.path}/${day(0)}.ndjson').create();
      r.add(line());
      await r.flush();
      expect(r.droppedLowSpace, 1);
      expect(r.lowSpace, isTrue);
    });

    test('freeBytes misst diese Platte', () async {
      final measured = await freeBytes(data.path);
      expect(measured, isNotNull);
      final df = await Process.run('df', ['-Pk', data.path]);
      final kb = int.parse((df.stdout as String).trim().split('\n').last.trim().split(RegExp(r'\s+'))[3]);
      // Andere Prozesse schreiben mit; 5 % reichen als Spielraum.
      expect((measured! / 1024 - kb).abs(), lessThan(kb * 0.05 + 1024 * 1024));
    });

    test('freeBytes: unbekannter Pfad ist kein Absturz', () async {
      expect(await freeBytes('/gibt/es/nicht'), isNull);
    });
  });
}
