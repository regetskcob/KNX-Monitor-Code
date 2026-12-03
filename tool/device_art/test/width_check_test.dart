import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:device_art/width_check.dart';
import 'package:test/test.dart';

const _hardware = '''<?xml version="1.0" encoding="utf-8"?>
<KNX xmlns="http://knx.org/xml/project/21"><ManufacturerData><Manufacturer RefId="M-0083">
  <Hardware><Hardware Id="M-0083_H-1" Name="AKD"><Products>
    <Product Id="M-0083_H-1_P-AKD" Text="Dimmaktor 4-fach" OrderNumber="AKD-0401.02" IsRailMounted="true" WidthInMillimeter="107.5" />
    <Product Id="M-0083_H-2_P-JAL" Text="Jalousieaktor &amp; Rolllade" OrderNumber=" JAL-0410M.02 " IsRailMounted="1" WidthInMillimeter="72" />
    <Product Id="M-0083_H-3_P-BE" Text="Binäreingang" OrderNumber="BE-02001.02" IsRailMounted="false" WidthInMillimeter="40" />
    <Product Id="M-0083_H-4_P-GT" Text="Glastaster" OrderNumber="BE-GT20W.02" IsRailMounted="false" WidthInMillimeter="0" />
    <Product Id="M-0083_H-5_P-X" Text="Ohne Bestellnummer" IsRailMounted="true" WidthInMillimeter="36" />
  </Products></Hardware></Hardware>
</Manufacturer></ManufacturerData></KNX>''';

void main() {
  test('reads products with order number, rail mounting and width from Hardware.xml', () {
    final products = productsOfHardwareXml(_hardware);
    expect(products.map((p) => p.orderNumber), ['AKD-0401.02', 'JAL-0410M.02', 'BE-02001.02', 'BE-GT20W.02']);
    final akd = products.first;
    expect((akd.id, akd.manufacturer, akd.railMounted, akd.width), ('M-0083_H-1_P-AKD', 'M-0083', true, 107.5));
    expect(products[1].text, 'Jalousieaktor & Rolllade');
    expect(products[1].railMounted, isTrue);
    expect(products[2].railMounted, isFalse);
    // WidthInMillimeter="0" means: not stated.
    expect(products[3].width, isNull);
  });

  group('checkWidths', () {
    final products = productsOfHardwareXml(_hardware);
    Graphic graphic(String order, double width, {String maker = 'M-0083'}) =>
        Graphic(id: 'g', manufacturer: maker, orderNumbers: [order], width: width);

    test('DIN rail: same number of modules passes, the housing may be a little narrower', () {
      final f = checkWidths([graphic('AKD-0401.02', 108)], products).single;
      expect(f.error, isFalse);
      expect(f.message, contains('6 TE'));
      // Order number in another spelling, as in the app.
      expect(checkWidths([graphic('jal-0410m.02', 72)], products).single.error, isFalse);
    });

    test('DIN rail: wrong number of modules fails', () {
      final f = checkWidths([graphic('AKD-0401.02', 72)], products).single;
      expect(f.error, isTrue);
      expect(f.message, 'Grafik 4 TE (72 mm), ETS 6 TE (107.5 mm)');
    });

    test('DIN rail: a graphic that is not a whole number of modules fails', () {
      expect(checkWidths([graphic('JAL-0410M.02', 70)], products).single.error, isTrue);
    });

    test('not rail mounted: width within 1 mm', () {
      expect(checkWidths([graphic('BE-02001.02', 40.8)], products).single.error, isFalse);
      expect(checkWidths([graphic('BE-02001.02', 55)], products).single.error, isTrue);
    });

    test('no data, no width or another manufacturer: noted, not an error', () {
      final findings = checkWidths([
        graphic('SA 8', 72, maker: 'Demo'),
        graphic('BE-GT20W.02', 88),
        graphic('AKD-0401.02', 72, maker: 'M-0008'),
      ], products);
      expect(findings.map((f) => (f.error, f.compared)), everyElement((false, false)));
      expect(findings.map((f) => f.message), [
        'keine Herstellerdaten',
        'Herstellerdaten ohne WidthInMillimeter',
        'keine Herstellerdaten',
      ]);
    });

    test('every order number of a graphic is checked', () {
      final g = Graphic(id: 'g', manufacturer: 'M-0083', orderNumbers: ['AKD-0401.02', 'JAL-0410M.02'], width: 108);
      expect(checkWidths([g], products).map((f) => f.error), [false, true]);
    });
  });

  group('run', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('width_check'));
    tearDown(() => tmp.deleteSync(recursive: true));

    void graphic(String id, String order, double width) {
      final dir = Directory('${tmp.path}/src/$id')..createSync(recursive: true);
      File('${dir.path}/manifest.json').writeAsStringSync(
        jsonEncode({
          'schema': 1,
          'manufacturer': 'M-0083',
          'orderNumbers': [order],
          'image': {'file': '$id.svg', 'width': width, 'height': 90},
          'channels': <Object>[],
        }),
      );
    }

    File knxprod() {
      final zip = Archive()..add(ArchiveFile.bytes('M-0083/Hardware.xml', utf8.encode(_hardware)));
      return File('${tmp.path}/mdt.knxprod')..writeAsBytesSync(ZipEncoder().encodeBytes(zip));
    }

    int check(List<String> args, StringBuffer out, [StringBuffer? err]) =>
        run(args, defaultSrc: Directory('${tmp.path}/src'), out: out, err: err ?? StringBuffer());

    test('reads the products from a .knxprod and fails on a mismatch', () {
      graphic('mdt-akd', 'AKD-0401.02', 108);
      graphic('mdt-jal', 'JAL-0410M.02', 108);
      final out = StringBuffer();
      expect(check([knxprod().path], out), 1);
      expect(out.toString(), contains('FEHLER mdt-jal (JAL-0410M.02)'));
      expect(out.toString(), contains('2 Grafiken, 4 Produkte: 2 verglichen, 1 Abweichungen, 0 ohne Daten'));
    });

    test('passes when all widths fit; a bare Hardware.xml and --src work too', () {
      graphic('mdt-akd', 'AKD-0401.02', 108);
      final xml = File('${tmp.path}/Hardware.xml')..writeAsStringSync(_hardware);
      final out = StringBuffer();
      expect(check(['--src', '${tmp.path}/src', xml.path], out), 0);
      expect(out.toString(), contains('ok     mdt-akd (AKD-0401.02): 6 TE wie ETS (107.5 mm)'));
    });

    test('without a data file or with a missing one: usage error', () {
      final err = StringBuffer();
      expect(check([], StringBuffer(), err), 64);
      expect(err.toString(), contains('Aufruf'));
      expect(check(['${tmp.path}/fehlt.knxprod'], StringBuffer()), 64);
    });
  });
}
