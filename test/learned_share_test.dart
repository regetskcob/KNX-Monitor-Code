import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/model/box_share.dart';
import 'package:knx_monitor/model/learned_share.dart';
import 'package:knx_monitor/platform/addon.dart';
import 'package:knx_monitor/platform/box_link.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Names learned by teach-in go to the box merged with what other devices learned there.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  GroupInfo ga(int a, String n) => GroupInfo(address: a, name: n);
  GroupCatalog learned(List<GroupInfo> groups, {List<DeviceInfo> devices = const []}) =>
      GroupCatalog({for (final g in groups) g.address: g}, devices: {for (final d in devices) d.address: d});
  Map<int, String> names(GroupCatalog c) => {for (final g in c.groups.values) g.address: g.name};

  List<int>? onBox;
  var writes = 0;
  Future<({GroupCatalog learned, BoxShareOutcome outcome})> sync(GroupCatalog local) => LearnedShare.sync(
    'a',
    local: local,
    readBox: () async => onBox,
    writeBox: (bytes, _) async {
      onBox = bytes;
      writes++;
    },
  );
  GroupCatalog box() => GroupCatalog.fromJson((jsonDecode(utf8.decode(onBox!)) as Map).cast<String, Object?>());

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    onBox = null;
    writes = 0;
  });

  group('mergeLearnedWithBox', () {
    test('Stand der Box, nur Geändertes von hier', () {
      final merged = mergeLearnedWithBox(
        learned([ga(1, 'Küche'), ga(2, 'Bad neu')]),
        learned([ga(1, 'Küche alt'), ga(2, 'Bad'), ga(3, 'Flur'), ga(4, 'Keller')]),
        const LearnedChanges(groups: {2, 4}),
      );
      expect(names(merged), {1: 'Küche alt', 2: 'Bad neu', 3: 'Flur'});
    });

    test('Geräte genauso', () {
      final merged = mergeLearnedWithBox(
        learned([], devices: [const DeviceInfo(address: 0x1101, name: 'Taster Bad')]),
        learned([], devices: [const DeviceInfo(address: 0x1102, name: 'Taster Flur')]),
        const LearnedChanges(devices: {0x1101}),
      );
      expect({for (final d in merged.devices.values) d.address: d.name}, {0x1101: 'Taster Bad', 0x1102: 'Taster Flur'});
    });
  });

  test('frische Box bekommt die Namen, danach ist nichts offen', () async {
    await LearnedShare.markChanged('a', groups: [1]);
    final r = await sync(learned([ga(1, 'Küche')]));
    expect(r.outcome, BoxShareOutcome.pushed);
    expect(names(box()), {1: 'Küche'});
    expect((await LearnedShare.changes('a')).isEmpty, isTrue);
  });

  test('nichts angelernt, keine Datei auf der Box: nichts zu tun', () async {
    final r = await sync(GroupCatalog.empty);
    expect(r.outcome, BoxShareOutcome.same);
    expect(onBox, isNull);
  });

  test('zwei Geräte lernen verschiedene Adressen: beide Namen bleiben, auf der Box und hier', () async {
    // Gerät A hat 1 geteilt; Gerät B hat danach 2 dazugelernt und die Box überschrieben.
    await LearnedShare.markChanged('a', groups: [1]);
    await sync(learned([ga(1, 'Küche')]));
    onBox = utf8.encode(jsonEncode(learned([ga(1, 'Küche'), ga(2, 'Bad')]).toJson()));
    // A lernt 3.
    await LearnedShare.markChanged('a', groups: [3]);
    final r = await sync(learned([ga(1, 'Küche'), ga(3, 'Flur')]));
    expect(names(box()), {1: 'Küche', 2: 'Bad', 3: 'Flur'});
    expect(names(r.learned), {1: 'Küche', 2: 'Bad', 3: 'Flur'}, reason: 'A übernimmt Bs Namen');
  });

  test('umbenennen und vergessen hier kommen an, ohne Fremdes zu verlieren', () async {
    await LearnedShare.markChanged('a', groups: [1, 2]);
    await sync(learned([ga(1, 'Küche'), ga(2, 'Bad')]));
    // Ein anderes Gerät hat 5 dazugelernt.
    onBox = utf8.encode(jsonEncode(learned([ga(1, 'Küche'), ga(2, 'Bad'), ga(5, 'Garage')]).toJson()));
    await LearnedShare.markChanged('a', groups: [1, 2]);
    final r = await sync(learned([ga(1, 'Küche Decke')]));
    expect(names(box()), {1: 'Küche Decke', 5: 'Garage'});
    expect(names(r.learned), {1: 'Küche Decke', 5: 'Garage'});
  });

  test('anderswo umbenannt, hier unverändert: der neue Name gilt auch hier', () async {
    await LearnedShare.markChanged('a', groups: [1]);
    await sync(learned([ga(1, 'Küche')]));
    onBox = utf8.encode(jsonEncode(learned([ga(1, 'Küche Decke')]).toJson()));
    final r = await sync(learned([ga(1, 'Küche')]));
    expect(names(r.learned), {1: 'Küche Decke'});
    expect(r.outcome, BoxShareOutcome.same);
    expect(writes, 1);
  });

  test('nie geteilt und die Box hat schon Namen: Fehlendes kommt dazu, nur hier Geändertes gewinnt', () async {
    onBox = utf8.encode(jsonEncode(learned([ga(1, 'Küche'), ga(2, 'Bad'), ga(4, 'Keller')]).toJson()));
    await LearnedShare.markChanged('a', groups: [4]);
    final r = await sync(learned([ga(1, 'Küche alt'), ga(2, 'Badezimmer'), ga(3, 'Flur'), ga(4, 'Kellerraum')]));
    expect(names(box()), {1: 'Küche', 2: 'Bad', 3: 'Flur', 4: 'Kellerraum'});
    expect(names(r.learned), names(box()));
  });

  test('gemerkter Stand fehlt (Box unter anderer Adresse): alter Stand setzt nichts zurück', () async {
    // Elsewhere 1 was renamed and 2 forgotten; this device still has the old names, nothing changed here.
    onBox = utf8.encode(jsonEncode(learned([ga(1, 'Küche Decke')]).toJson()));
    final r = await sync(learned([ga(1, 'Küche')]));
    expect(names(box()), {1: 'Küche Decke'});
    expect(names(r.learned), {1: 'Küche Decke'});
  });

  test('ein anderes Gerät schreibt zwischen Lesen und Schreiben: neu lesen, beide Namen bleiben', () async {
    await LearnedShare.markChanged('a', groups: [1]);
    await sync(learned([ga(1, 'Küche')]));
    await LearnedShare.markChanged('a', groups: [2]);
    final based = <String>[];
    var raced = false;
    final r = await LearnedShare.sync(
      'a',
      local: learned([ga(1, 'Küche'), ga(2, 'Bad')]),
      readBox: () async => onBox,
      writeBox: (bytes, basedOn) async {
        based.add(basedOn);
        if (!raced) {
          // The tablet wrote address 3 after this read the box: the box refuses.
          raced = true;
          onBox = utf8.encode(jsonEncode(learned([ga(1, 'Küche'), ga(3, 'Flur')]).toJson()));
          throw const AddonException('geändert', status: 409);
        }
        onBox = bytes;
      },
    );
    expect(names(box()), {1: 'Küche', 2: 'Bad', 3: 'Flur'});
    expect(names(r.learned), names(box()));
    expect(based.last, BoxShare.hashOf(utf8.encode(jsonEncode(learned([ga(1, 'Küche'), ga(3, 'Flur')]).toJson()))));
    expect((await LearnedShare.changes('a')).isEmpty, isTrue);
  });

  test('unlesbare Datei auf der Box wird ersetzt', () async {
    onBox = utf8.encode('{kaputt');
    await LearnedShare.markChanged('a', groups: [1]);
    await sync(learned([ga(1, 'Küche')]));
    expect(names(box()), {1: 'Küche'});
  });

  test('während des Teilens Geändertes bleibt für das nächste Mal offen', () async {
    await LearnedShare.markChanged('a', groups: [1]);
    await LearnedShare.sync(
      'a',
      local: learned([ga(1, 'Küche')]),
      readBox: () async {
        await LearnedShare.markChanged('a', groups: [2]);
        return null;
      },
      writeBox: (bytes, _) async => onBox = bytes,
    );
    expect((await LearnedShare.changes('a')).groups, {2});
  });

  group('unverschlüsselte Box', () {
    setUp(() => Addon.box = BoxLink(url: Uri.parse('http://192.168.1.50/'), key: 'testzugang'));
    tearDown(() => Addon.box = null);

    test('geteilte Datei fehlt plötzlich: nichts geht hin', () async {
      await BoxShare.remember('a', LearnedShare.path, 'x');
      await LearnedShare.markChanged('a', groups: [1]);
      final r = await sync(learned([ga(1, 'Küche')]));
      expect(r.outcome, BoxShareOutcome.boxDiffers);
      expect(writes, 0);
      expect((await LearnedShare.changes('a')).groups, {1}, reason: 'bleibt offen');
    });

    test('„Ersetzen“ gewählt: die Namen gehen trotzdem hin', () async {
      await BoxShare.remember('a', LearnedShare.path, 'x');
      await LearnedShare.markChanged('a', groups: [1]);
      final r = await LearnedShare.sync(
        'a',
        local: learned([ga(1, 'Küche')]),
        readBox: () async => onBox,
        writeBox: (bytes, basedOn) async {
          expect(basedOn, 'none');
          onBox = bytes;
        },
        replace: true,
      );
      expect(r.outcome, BoxShareOutcome.pushed);
      expect(names(box()), {1: 'Küche'});
    });
  });
}
