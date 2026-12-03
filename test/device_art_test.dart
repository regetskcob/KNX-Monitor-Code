import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/demo_tunnel.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/l10n/app_localizations.dart';
import 'package:knx_monitor/model/device_art.dart';
import 'package:knx_monitor/model/telegram_log.dart';
import 'package:knx_monitor/theme/app_theme.dart';
import 'package:knx_monitor/ui/device_sheet.dart';
import 'package:vector_graphics/vector_graphics.dart';
import 'package:knx_monitor/l10n/delegates.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Mitgelieferte Grafik passt zum Demo-Schaltaktor, Kanäle über ihren Kurznamen', () async {
    final art = DeviceArtCatalog.instance..debugReset();
    await art.load();
    final cat = demoCatalog();
    final sa8 = art.of(cat.devices[0x110A]);
    expect(sa8, isNotNull);
    expect(sa8!.size, const Size(72, 90));
    expect(sa8.asset, 'assets/device_art/demo-sa-8.vec');
    expect(sa8.channels.map((c) => c.key), ['1', '2', '3', '4', '5', '6', '7', '8']);
    expect(sa8.channel('3')!.area, const Rect.fromLTWH(34, 25, 14, 17));
    expect(sa8.channel('9'), isNull);
    // Andere Geräte haben keine Grafik und bleiben bei der Zeichnung.
    expect(art.of(cat.devices[0x110C]), isNull);
  });

  group('Zuordnung über Hersteller-ID und Bestellnummer', () {
    DeviceArt manifest(String id, String manufacturer, List<String> orders, {String? name}) => DeviceArt.fromJson({
      'id': id,
      'manufacturer': manufacturer,
      'manufacturerName': ?name,
      'orderNumbers': orders,
      'image': {'file': '$id.vec', 'width': 72, 'height': 90},
      'channels': const <Object>[],
    });
    final akd = manifest('mdt-akd-0401-02', 'M-0083', ['AKD-0401.02'], name: 'MDT technologies');
    final aks = manifest('mdt-aks-0816-03', 'M-0083', ['AKS-0816.03', 'AKS-0816.02']);
    final gira = manifest('gira-sa-4', 'M-0008', ['1028 00']);
    final art = DeviceArtCatalog.instance;
    setUp(() => art.debugUse([akd, aks, gira]));
    tearDown(art.debugReset);

    DeviceInfo device({String? id, String? order, String? product, String? maker}) => DeviceInfo(
      address: 0x1105,
      name: 'Aktor',
      product: product,
      manufacturer: maker,
      manufacturerId: id,
      orderNumber: order,
    );

    test('Bestellnummer aus dem Projekt findet genau ihre Grafik', () {
      expect(art.of(device(id: 'M-0083', order: 'AKD-0401.02')), same(akd));
      // Ein Manifest kann mehrere Bestellnummern (Gerätegenerationen) tragen.
      expect(art.of(device(id: 'M-0083', order: 'AKS-0816.02')), same(aks));
      // Schreibweise egal: Groß/klein und Leerzeichen.
      expect(art.of(device(id: 'm-0083', order: ' akd-0401.02 ')), same(akd));
      expect(art.of(device(id: 'M-0008', order: '102800')), same(gira));
      expect(orderNumberKey(' 1028 00 '), '102800');
    });

    test('Hersteller-ID zählt mit: gleiche Bestellnummer, anderer Hersteller, keine Grafik', () {
      expect(art.of(device(id: 'M-0008', order: 'AKD-0401.02')), isNull);
    });

    test('Bekannte, aber fremde Bestellnummer: keine Grafik, auch wenn der Produkttext passt', () {
      // Nachfolger mit gleichem Produkttextanfang: Die Bestellnummer entscheidet, die Zeichnung bleibt.
      final next = device(
        id: 'M-0083',
        order: 'AKD-0401.03',
        product: 'AKD-0401.02 Dimmaktor 4-fach',
        maker: 'MDT technologies',
      );
      expect(art.of(next), isNull);
    });

    test('Manifeste ohne Hersteller-ID: neue Kataloge finden sie weiter über Name und Produkttext', () {
      final demo = manifest('demo-sa-8', 'Demo', ['SA 8']);
      art.debugUse([akd, demo]);
      final sa8 = device(id: 'M-0FFF', order: 'SA 8', product: 'SA 8 Schaltaktor 8-fach', maker: 'Demo');
      expect(art.of(sa8), same(demo));
    });

    test('Alte Kataloge ohne Hersteller-ID und Bestellnummer: Herstellername und Produkttext', () {
      expect(art.of(device(product: 'AKD-0401.02 Dimmaktor 4-fach', maker: 'MDT technologies')), same(akd));
      expect(art.of(device(product: 'AKD-0401.02', maker: 'M-0083')), same(akd));
      // Nur eins von beiden bekannt: ebenfalls die alte Zuordnung.
      expect(
        art.of(device(id: 'M-0083', product: 'AKD-0401.02 Dimmaktor 4-fach', maker: 'MDT technologies')),
        same(akd),
      );
      expect(art.of(device(product: 'AKD-0401.02 Dimmaktor 4-fach', maker: 'Anderer')), isNull);
      expect(art.of(device(maker: 'MDT technologies')), isNull);
      expect(art.of(null), isNull);
    });
  });

  testWidgets('Gerätedetail zeigt die Herstellergrafik statt der Zeichnung', (tester) async {
    CatalogStore.instance.catalog = demoCatalog();
    final art = DeviceArtCatalog.instance..debugReset();
    await tester.runAsync(art.load);
    var now = DateTime(2026, 10, 14, 21, 50);
    DemoTunnel.clock = () => now = now.add(const Duration(milliseconds: 900));
    final tunnel = DemoTunnel();
    final log = TelegramLog()..addAll(tunnel.simulate());
    tunnel.dispose();
    DemoTunnel.clock = DateTime.now;
    await tester.binding.setSurfaceSize(const Size(1000, 1200));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale('de'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: DeviceTraffic(address: 0x110A, log: log)),
      ),
    );
    await tester.pump();
    expect(find.byType(VectorGraphic), findsOneWidget);
    // Kanal antippen: nur noch seine Objekte in der Kanalspalte.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Kanal 3 ')).first);
    await tester.pump();
    expect(find.textContaining('OG BZ L01'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.binding.setSurfaceSize(null);
  });
}
