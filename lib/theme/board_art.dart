import 'package:flutter/painting.dart';

/// Farben und Schriftgrößen der Verteiler-Zeichnung (company edition). Die Geräte sind
/// Nachbildungen echter Reiheneinbaugeräte und bleiben deshalb in beiden Themes hell; ihre
/// Farben sind Gerätefarben, keine Oberflächenfarben, und liegen darum hier statt in der Palette.
abstract final class BoardArt {
  // Gehäuse
  static const housing = Color(0xFFEDECE6);
  static const hood = Color(0xFFF8F8F4);
  static const edge = Color(0xFFAFAEA6);
  static const edgeDark = Color(0xFF8C8B84);
  static const shadow = Color(0x26000000);
  static const ink = Color(0xFF1B1C19);
  static const inkMuted = Color(0xFF5C5E57);
  static const print = Color(0xFF3B3C38);

  // Bedienteile
  static const lever = Color(0xFF2B2C29);
  static const leverRecess = Color(0xFF5E5F59);
  static const leverMain = Color(0xFFC62828);
  static const testButton = Color(0xFFD8D3C2);
  static const window = Color(0xFFB9BCB2);
  static const screw = Color(0xFFC9CBC4);
  static const screwSlot = Color(0xFF6B6C66);
  static const spdWindow = Color(0xFF6FA35A);

  // Hutschiene
  static const rail = Color(0xFFC4C6C0);
  static const railEdge = Color(0xFF9EA19A);
  static const railSlot = Color(0xFFA9ACA5);

  // Reihenklemmen (Phoenix-Farben): L grau, N blau, PE grün-gelb, Drücker orange.
  static const terminalL = Color(0xFFB4B6B1);
  static const terminalLEdge = Color(0xFF8E908B);
  static const terminalN = Color(0xFF2F6DB5);
  static const terminalPeGreen = Color(0xFF3E8A3E);
  static const terminalPeYellow = Color(0xFFE2C431);
  static const pusher = Color(0xFFF08A24);
  static const opening = Color(0xFF2E2F2C);
  static const marker = Color(0xFFFFFFFF);
  static const endBracket = Color(0xFF5A5C57);
  static const endCover = Color(0xFF9A9C96);

  // KNX
  static const busRed = Color(0xFFC8102E);
  static const busBlack = Color(0xFF1B1C19);
  static const ledOff = Color(0xFF8D8E88);
  static const ledOn = Color(0xFFF2B233);
  static const ledRun = Color(0xFF4CAF50);
  static const progLed = Color(0xFFD84A3A);
  static const button = Color(0xFFDCDBD4);

  // Leitungen: Zuleitung schwarz, Phase zum Abgang braun.
  static const wireFeed = Color(0xFF3A3B37);
  static const wirePhase = Color(0xFF7A4B2A);

  static const onMark = Color(0xFFFFFFFF);

  /// Schrift auf den Geräten. [font] ist die Schrift der App.
  static TextStyle text(double size, {Color color = ink, FontWeight weight = FontWeight.w500, String? font}) =>
      TextStyle(fontFamily: font, fontSize: size, color: color, fontWeight: weight, height: 1.1);

  /// Größen der Gerätebeschriftung.
  static const double tiny = 7;
  static const double small = 8.5;
  static const double body = 10;
  static const double label = 11;
  static const double title = 13;
}
