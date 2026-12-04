// Platzhalter im öffentlichen Quellstand (tool/public_source/private.txt): Das
// Original gehört zu einem kommerziellen Teil von Busclear (Konto,
// Betriebslösung oder Bauherren-Paket). Hier ist alles aus.

import 'dart:typed_data';

/// Hausplan des Bauherren-Pakets: Dateinamen, damit Löschen und Sicherung sie
/// kennen, falls sie aus einer anderen Fassung stammen.
class HomePlanStore {
  HomePlanStore._();

  static final instance = HomePlanStore._();

  /// Ohne Bauherren-Paket ist keine Datei ein Hausplan-Paket.
  static bool isPlanPackage(Uint8List bytes) => false;

  static const path = 'home_plan.json';
  static const imageDir = 'home_plan_images';
  static const exchangePath = 'home_plan_exchange.json';
  static const livePath = 'home_plan_live.json';
  static const previousPath = 'home_plan_previous.json';
  static const previousImageDir = 'home_plan_previous_images';

  Future<void> load() async {}

  Future<void> flush() async {}
}
