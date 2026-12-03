// Compares the width of each device graphic with the manufacturer's
// WidthInMillimeter from the ETS product data.
//
//   cd tool/device_art && dart run bin/check_width.dart [--src <dir>] <file>…
//
// <file> is a .knxprod (manufacturer product database), a .knxproj (carries
// the Hardware.xml of every product it uses) or a Hardware.xml. Each graphic
// under src/ (or --src, e.g. the MDT tracings outside the repository) is
// matched by manufacturer ID and order number. DIN rail devices must have the
// same number of modules (18 mm), other devices the same width within 1 mm.
// Exits with 1 on a mismatch; graphics without product data are only listed.
import 'dart:io';

import 'package:device_art/width_check.dart';

void main(List<String> args) {
  final tool = File(Platform.script.toFilePath()).parent.parent;
  exitCode = run(args, defaultSrc: Directory('${tool.path}/src'), out: stdout, err: stderr);
}
