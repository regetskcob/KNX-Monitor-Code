/// Compares the width of each device graphic with the manufacturer's product
/// data (`WidthInMillimeter` and `IsRailMounted` on `Product` in the ETS
/// `Hardware.xml`), so a graphic drawn with the wrong number of modules is
/// caught before it ships. The data comes from a `.knxprod` (product
/// database), a `.knxproj` (it carries the `Hardware.xml` of every product it
/// uses) or a bare `Hardware.xml`; none of these lives in the repository.
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

/// Width of one DIN rail module (Teilungseinheit) in mm.
const moduleWidth = 18.0;

/// Tolerance in mm for devices that are not rail mounted (push buttons,
/// detectors): the graphic shows the visible front, the ETS the housing.
const flushTolerance = 1.0;

/// A product as the ETS describes it.
class Product {
  const Product({
    required this.id,
    required this.manufacturer,
    required this.orderNumber,
    this.text,
    this.railMounted,
    this.width,
  });

  /// Product ID ("M-0083_H-0001-…-P-…").
  final String id;

  /// Manufacturer ID ("M-0083") from the product ID.
  final String manufacturer;
  final String orderNumber;
  final String? text;

  /// `IsRailMounted`; `null` when the data does not say.
  final bool? railMounted;

  /// `WidthInMillimeter`; `null` when missing or 0.
  final double? width;
}

/// The part of a manifest the check needs.
class Graphic {
  const Graphic({required this.id, required this.manufacturer, required this.orderNumbers, required this.width});

  /// Reads `manifest.json` in [dir]; the folder name is the id.
  factory Graphic.fromDirectory(Directory dir) {
    final m = jsonDecode(File('${dir.path}/manifest.json').readAsStringSync()) as Map<String, Object?>;
    return Graphic(
      id: dir.uri.pathSegments.where((s) => s.isNotEmpty).last,
      manufacturer: m['manufacturer']! as String,
      orderNumbers: [for (final o in m['orderNumbers']! as List) o as String],
      width: ((m['image']! as Map)['width']! as num).toDouble(),
    );
  }

  final String id;
  final String manufacturer;
  final List<String> orderNumbers;

  /// Width of the graphic in mm (`image.width`).
  final double width;
}

/// Result of the check for one order number of a graphic.
class Finding {
  const Finding(this.graphic, this.orderNumber, this.message, {this.error = false, this.compared = true});

  final String graphic;
  final String orderNumber;
  final String message;

  /// A mismatch; otherwise a note (match, or no data to compare with).
  final bool error;

  /// Whether there was a width to compare with.
  final bool compared;

  @override
  String toString() =>
      '${error
          ? 'FEHLER'
          : compared
          ? 'ok    '
          : '–     '} $graphic ($orderNumber): $message';
}

/// Order number as used for matching, like the app's `orderNumberKey`: upper
/// case, without spaces.
String orderNumberKey(String orderNumber) => orderNumber.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// All products with an order number in a `Hardware.xml` (read with a regular
/// expression, as the files can be large).
List<Product> productsOfHardwareXml(String xml) {
  final out = <Product>[];
  for (final m in RegExp(r'<Product\s[^>]*>').allMatches(xml)) {
    final tag = m.group(0)!;
    String? attr(String name) => switch (RegExp('\\s$name="([^"]*)"').firstMatch(tag)) {
      final a? => _unescape(a.group(1)!),
      null => null,
    };
    final id = attr('Id');
    final order = attr('OrderNumber')?.trim();
    final maker = RegExp(r'^(M-[0-9A-Fa-f]{4})_').firstMatch(id ?? '')?.group(1);
    if (id == null || order == null || order.isEmpty || maker == null) continue;
    final width = double.tryParse(attr('WidthInMillimeter') ?? '');
    out.add(
      Product(
        id: id,
        manufacturer: maker.toUpperCase(),
        orderNumber: order,
        text: attr('Text'),
        railMounted: switch (attr('IsRailMounted')) {
          'true' || '1' => true,
          'false' || '0' => false,
          _ => null,
        },
        width: width == null || width <= 0 ? null : width,
      ),
    );
  }
  return out;
}

/// Products from a `.knxprod`, `.knxproj` (both ZIP archives; every
/// `Hardware.xml` inside) or a `Hardware.xml`.
List<Product> productsOfFile(File file) {
  final bytes = file.readAsBytesSync();
  if (file.path.toLowerCase().endsWith('.xml')) return productsOfHardwareXml(utf8.decode(bytes, allowMalformed: true));
  final archive = ZipDecoder().decodeBytes(bytes);
  return [
    for (final f in archive.files)
      if (f.isFile && f.name.toLowerCase().endsWith('hardware.xml'))
        ...productsOfHardwareXml(utf8.decode(f.content, allowMalformed: true)),
  ];
}

/// Checks every order number of every graphic against [products]. Products are
/// matched by manufacturer ID and order number, like devices in the app.
List<Finding> checkWidths(List<Graphic> graphics, List<Product> products) {
  final byKey = <String, List<Product>>{};
  for (final p in products) {
    byKey.putIfAbsent('${p.manufacturer}|${orderNumberKey(p.orderNumber)}', () => []).add(p);
  }
  final out = <Finding>[];
  for (final g in graphics) {
    for (final order in g.orderNumbers) {
      final matches = byKey['${g.manufacturer.toUpperCase()}|${orderNumberKey(order)}'] ?? const [];
      final known = matches.where((p) => p.width != null).toList();
      if (matches.isEmpty) {
        out.add(Finding(g.id, order, 'keine Herstellerdaten', compared: false));
      } else if (known.isEmpty) {
        out.add(Finding(g.id, order, 'Herstellerdaten ohne WidthInMillimeter', compared: false));
      } else {
        // Several product IDs (hardware versions) can share an order number; each must fit.
        for (final width in {for (final p in known) p.width!}) {
          final rail = known.firstWhere((p) => p.width == width).railMounted ?? false;
          out.add(_compare(g, order, width, rail: rail));
        }
      }
    }
  }
  return out;
}

Finding _compare(Graphic g, String order, double ets, {required bool rail}) {
  String mm(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  if (!rail) {
    final ok = (g.width - ets).abs() <= flushTolerance;
    return Finding(
      g.id,
      order,
      ok ? '${mm(g.width)} mm wie ETS' : 'Grafik ${mm(g.width)} mm breit, ETS ${mm(ets)} mm',
      error: !ok,
    );
  }
  // DIN rail: the ETS width is the housing (often a little under n × 18 mm), the
  // graphic is exactly n modules wide.
  final modules = (ets / moduleWidth).round();
  final graphicModules = g.width / moduleWidth;
  if ((graphicModules - graphicModules.round()).abs() > 0.01) {
    return Finding(g.id, order, 'Grafik ${mm(g.width)} mm ist kein Vielfaches von 18 mm (TE)', error: true);
  }
  final ok = graphicModules.round() == modules;
  return Finding(
    g.id,
    order,
    ok
        ? '$modules TE wie ETS (${mm(ets)} mm)'
        : 'Grafik ${graphicModules.round()} TE (${mm(g.width)} mm), ETS $modules TE (${mm(ets)} mm)',
    error: !ok,
  );
}

/// Command line: `[--src <dir>] <file>…`. Returns the exit code: 0 when all
/// widths fit (graphics without data only noted), 1 on a mismatch, 64 on
/// wrong usage.
int run(List<String> args, {required Directory defaultSrc, required StringSink out, required StringSink err}) {
  var src = defaultSrc;
  final files = <File>[];
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--src' && i + 1 < args.length) {
      src = Directory(args[++i]);
    } else {
      files.add(File(args[i]));
    }
  }
  if (files.isEmpty) {
    err.writeln('Aufruf: dart run bin/check_width.dart [--src <ordner>] <datei.knxprod|.knxproj|Hardware.xml>…');
    return 64;
  }
  for (final f in files.where((f) => !f.existsSync())) {
    err.writeln('${f.path} fehlt');
    return 64;
  }
  if (!src.existsSync()) {
    err.writeln('${src.path} fehlt');
    return 64;
  }
  final graphics = [
    for (final dir in src.listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path)))
      if (File('${dir.path}/manifest.json').existsSync()) Graphic.fromDirectory(dir),
  ];
  final products = [for (final f in files) ...productsOfFile(f)];
  final findings = checkWidths(graphics, products);
  findings.forEach(out.writeln);
  final errors = findings.where((f) => f.error).length;
  final compared = findings.where((f) => f.compared).length;
  out.writeln(
    '${graphics.length} Grafiken, ${products.length} Produkte: $compared verglichen, $errors Abweichungen, '
    '${findings.length - compared} ohne Daten',
  );
  return errors == 0 ? 0 : 1;
}

String _unescape(String s) => s.replaceAllMapped(RegExp(r'&(#x[0-9A-Fa-f]+|#\d+|amp|lt|gt|quot|apos);'), (m) {
  final e = m.group(1)!;
  return switch (e) {
    'amp' => '&',
    'lt' => '<',
    'gt' => '>',
    'quot' => '"',
    'apos' => "'",
    _ when e.startsWith('#x') => String.fromCharCode(int.parse(e.substring(2), radix: 16)),
    _ => String.fromCharCode(int.parse(e.substring(1))),
  };
});
