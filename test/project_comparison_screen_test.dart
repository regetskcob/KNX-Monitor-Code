import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/l10n/delegates.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/l10n/locale_controller.dart';
import 'package:knx_monitor/model/plan.dart';
import 'package:knx_monitor/model/project_states.dart';
import 'package:knx_monitor/platform/storage.dart';
import 'package:knx_monitor/theme/app_theme.dart';
import 'package:knx_monitor/ui/project_comparison_screen.dart';
import 'package:knx_monitor/ui/project_states_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'memory_storage.dart';

// Project comparison on the smallest phone at text size 2.0 and in a wide window, light and dark:
// nothing overflows, the filters and the swap do what they say, every empty state has its sentence.

Future<void> _loadFonts() async {
  const fonts = {
    'Literata': ['Literata-Light.ttf', 'Literata-SemiBold.ttf'],
    'MonaSans': ['MonaSans-Regular.ttf', 'MonaSans-Medium.ttf', 'MonaSans-SemiBold.ttf'],
    'MonaspaceArgon': ['MonaspaceArgon-Regular.otf', 'MonaspaceArgon-SemiBold.otf'],
    'MaterialSymbolsSharp': ['MaterialSymbolsSharp-300.ttf'],
  };
  for (final entry in fonts.entries) {
    final loader = FontLoader('packages/horizont/${entry.key}');
    for (final file in entry.value) {
      loader.addFont(rootBundle.load('packages/horizont/fonts/$file'));
    }
    await loader.load();
  }
}

const _path = 'Beleuchtung › Erdgeschoss';

final _old = GroupCatalog(
  {
    0x0801: const GroupInfo(address: 0x0801, name: 'Licht Küche Arbeitsfläche schalten', path: _path, dpt: Dpt(1, 1)),
    0x0802: const GroupInfo(address: 0x0802, name: 'Licht Flur', path: _path, dpt: Dpt(1, 1)),
    0x0803: const GroupInfo(address: 0x0803, name: 'Rollladen Wohnzimmer Süd', path: 'Beschattung › Erdgeschoss'),
  },
  devices: const {
    0x1101: DeviceInfo(address: 0x1101, name: 'Schaltaktor 8fach', product: 'AKS-0816.03', location: 'Keller › UV 1'),
    0x1102: DeviceInfo(address: 0x1102, name: 'Taster Flur', product: 'BE-TA55P4.01'),
  },
  projectName: 'Einfamilienhaus Mustermann 2024',
);

final _new = GroupCatalog(
  {
    0x0801: const GroupInfo(address: 0x0801, name: 'Temperatur Küche Istwert', path: _path, dpt: Dpt(9, 1)),
    0x0802: const GroupInfo(address: 0x0802, name: 'Licht Flur', path: _path, dpt: Dpt(1, 1)),
    0x0804: const GroupInfo(address: 0x0804, name: 'Präsenzmelder Hauswirtschaftsraum', path: _path, dpt: Dpt(1, 1)),
  },
  devices: const {
    0x1101: DeviceInfo(address: 0x1101, name: 'Schaltaktor 16fach', product: 'AKS-1616.03', location: 'Keller › UV 1'),
    0x1103: DeviceInfo(address: 0x1103, name: 'Präsenzmelder HWR', product: 'SCN-P360D3.02'),
  },
  projectName: 'Einfamilienhaus Mustermann 2026',
);

void main() {
  final store = CatalogStore.instance;
  setUpAll(_loadFonts);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppStorage.instance = MemoryStorage();
    await store.reload();
    CatalogStore.now = () => DateTime(2026, 3, 10, 9, 30);
    await store.adopt(_old, name: 'Mustermann-alt.knxproj');
    CatalogStore.now = () => DateTime(2026, 9, 14, 16);
    await store.adopt(_new, name: 'Mustermann-Umbau-Herbst.knxproj');
    CatalogStore.now = () => DateTime(2026, 11, 11);
  });

  tearDown(() {
    CatalogStore.now = DateTime.now;
    LocaleController.instance.debugSetLocale(const Locale('de'));
  });

  /// Pumps [home] and returns the layout errors (overflow) of its first frames.
  Future<List<String>> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(375, 667),
    double scale = 2,
    Locale locale = const Locale('de'),
    bool dark = true,
  }) async {
    LocaleController.instance.debugSetLocale(locale);
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString().split('\n').first);
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
    FlutterError.onError = previous;
    return errors;
  }

  test('a Pro feature on the paywall', () {
    expect(Feature.projectComparison.tier, Tier.pro);
    expect(Feature.projectComparison.listed, isTrue);
  });

  for (final locale in const [Locale('de'), Locale('en')]) {
    for (final dark in const [false, true]) {
      testWidgets('phone at text size 2.0 (${locale.languageCode}, ${dark ? 'dark' : 'light'})', (tester) async {
        final l = lookupAppLocalizations(locale);
        final errors = await pump(tester, const ProjectComparisonScreen(), locale: locale, dark: dark);
        expect(find.text(l.pcBefore), findsOneWidget);
        expect(find.text(l.pcAfter), findsOneWidget);
        expect(find.text(l.pcTotal), findsOneWidget);
        final list = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(find.textContaining('1/0/1  Temperatur Küche Istwert'), 200, scrollable: list);
        await tester.scrollUntilVisible(find.textContaining('1.1.1  Schaltaktor 16fach'), 200, scrollable: list);
        expect(errors, isEmpty);
      });
    }
  }

  testWidgets('wide window, light: pickers side by side, nothing overflows', (tester) async {
    final l = lookupAppLocalizations(const Locale('de'));
    final errors = await pump(
      tester,
      const ProjectComparisonScreen(),
      size: const Size(1400, 900),
      scale: 1,
      dark: false,
    );
    final before = tester.getTopLeft(find.text(l.pcBefore));
    final after = tester.getTopLeft(find.text(l.pcAfter));
    expect(after.dy, before.dy);
    expect(after.dx, greaterThan(before.dx + 200));
    expect(find.text('${l.pcGroups} · ${l.pcAdded}'), findsOneWidget);
    expect(errors, isEmpty);
  });

  testWidgets('filters by kind, kind of entry and search; empty filter offers to show all', (tester) async {
    final l = lookupAppLocalizations(const Locale('de'));
    await pump(tester, const ProjectComparisonScreen(), size: const Size(1000, 2400), scale: 1);
    expect(find.textContaining('Rollladen Wohnzimmer Süd'), findsOneWidget);
    expect(find.textContaining('Datentyp: DPT 1.001 → DPT 9.001'), findsOneWidget);
    expect(find.textContaining('Produkt: AKS-0816.03 → AKS-1616.03'), findsOneWidget);

    await tester.tap(find.text(l.pcAdded).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Präsenzmelder Hauswirtschaftsraum'), findsOneWidget);
    expect(find.textContaining('Rollladen Wohnzimmer Süd'), findsNothing);

    await tester.tap(find.text(l.pcDevices).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Präsenzmelder Hauswirtschaftsraum'), findsNothing);
    expect(find.textContaining('Präsenzmelder HWR'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'gibt es nicht');
    await tester.pumpAndSettle();
    expect(find.text(l.pcNoMatch), findsOneWidget);
    await tester.tap(find.text(l.pcShowAll));
    await tester.pumpAndSettle();
    expect(find.textContaining('Rollladen Wohnzimmer Süd'), findsOneWidget);
    expect(find.textContaining('Präsenzmelder HWR'), findsOneWidget);

    // By address too.
    await tester.enterText(find.byType(TextField), '1/0/4');
    await tester.pumpAndSettle();
    expect(find.textContaining('Präsenzmelder Hauswirtschaftsraum'), findsOneWidget);
    expect(find.textContaining('Licht Flur'), findsNothing);
  });

  testWidgets('swapping gives the same differences; the same state twice says so', (tester) async {
    final l = lookupAppLocalizations(const Locale('de'));
    await pump(tester, const ProjectComparisonScreen(), size: const Size(1000, 2400), scale: 1);
    await tester.tap(find.byTooltip(l.pcSwap));
    await tester.pumpAndSettle();
    expect(find.text(l.pcTotal), findsOneWidget);

    await pump(tester, ProjectComparisonScreen(key: UniqueKey(), older: 1, newer: 1), scale: 1);
    expect(find.text(l.pcSameState), findsOneWidget);
    expect(find.text(l.pcPdf), findsNothing);
  });

  testWidgets('identical states: nothing changed, the PDF still offered', (tester) async {
    final l = lookupAppLocalizations(const Locale('de'));
    CatalogStore.now = () => DateTime(2026, 11, 12);
    // A state with one more address, then the autumn project again: states 1 and 3 are the same.
    await store.adopt(
      GroupCatalog({..._new.groups, 0x0805: const GroupInfo(address: 0x0805, name: 'x')}, devices: _new.devices),
      name: 'Zwischenstand.knxproj',
    );
    CatalogStore.now = () => DateTime(2026, 11, 13);
    await store.adopt(_new, name: 'Mustermann-Umbau-Herbst.knxproj');
    await pump(tester, const ProjectComparisonScreen(older: 1, newer: 3), scale: 1);
    expect(find.text(l.pcNoDifferences), findsOneWidget);
    expect(find.text(l.pcPdf), findsOneWidget);
  });

  testWidgets('one state: the comparison says what it needs', (tester) async {
    final l = lookupAppLocalizations(const Locale('de'));
    await store.clear();
    await store.adopt(_old, name: 'a.knxproj');
    final errors = await pump(tester, const ProjectComparisonScreen());
    expect(find.text(l.pcNeedTwo), findsOneWidget);
    expect(find.text(l.pcNeedTwoDetail), findsOneWidget);
    // The first step is right there.
    expect(find.text(l.pcImport), findsOneWidget);
    expect(errors, isEmpty);
  });

  testWidgets('the list of states opens the comparison', (tester) async {
    final l = lookupAppLocalizations(const Locale('de'));
    await pump(tester, const ProjectStatesScreen(), scale: 1);
    await tester.tap(find.byTooltip(l.pcAction));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectComparisonScreen), findsOneWidget);
    expect(find.text(l.pcTotal), findsOneWidget);
  });

  test('Zwei Stände vom selben Tag tragen die Uhrzeit, sonst nur das Datum', () {
    final morning = ProjectState(from: DateTime(2026, 12, 2, 8, 15), name: 'Haus.knxproj');
    final afternoon = ProjectState(from: DateTime(2026, 12, 2, 16, 40), name: 'Haus.knxproj');
    final other = ProjectState(from: DateTime(2026, 11, 20, 10), name: 'Haus.knxproj');
    final all = [other, morning, afternoon];
    final a = projectStateLabel(morning, all: all);
    final b = projectStateLabel(afternoon, all: all);
    expect(a, isNot(b));
    expect(a, contains('08:15'));
    expect(projectStateLabel(other, all: all), isNot(contains('10:00')));
  });
}
