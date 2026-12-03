import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the add-on server or box the app is connected to can do beyond the basics, as it reports
/// in its status (`features`). Empty without a server and for older servers: the app then does the
/// work itself.
class ServerFeatures extends ValueNotifier<Set<String>> {
  ServerFeatures._() : super(const {});

  static final instance = ServerFeatures._();

  /// The server checks watchers of the kind `bits` (flags of a datapoint, e.g. DALI diagnostics).
  bool get bitsCheck => value.contains('bitsCheck');

  /// The server checks watchers of the kind `senders` (new senders on the bus) and leaves out its
  /// own interfaces.
  bool get sendersCheck => value.contains('sendersCheck');

  /// The server reports DALI faults per luminaire and keeps the emergency lighting log.
  bool get dali => value.contains('dali');

  /// Whether a server status arrived (on a server's tunnel: before it, nothing is known).
  bool known = false;

  /// Features of the last server that reported, kept after disconnecting and across restarts: the
  /// watcher rules stored on the box or add-on while no monitor is open must keep the checks that
  /// server does ([WatchRule.serverCheck]), otherwise it would stop checking them.
  Set<String> get lastServer => _lastServer;
  Set<String> _lastServer = const {};

  static const _lastKey = 'server_features_last';

  /// Reads [lastServer] from the previous session.
  Future<void> loadLast() async {
    final stored = (await SharedPreferences.getInstance()).getStringList(_lastKey);
    if (stored != null && !known) _lastServer = stored.toSet();
  }

  /// Takes the features from a server status; `null` = no server.
  void update(Map<String, Object?>? status) {
    known = status != null;
    final features = status?['features'];
    final next = {
      if (features is List)
        for (final f in features.take(64))
          if (f is String) f,
    };
    if (status != null && !setEquals(next, _lastServer)) {
      _lastServer = next;
      unawaited(_storeLast(next));
    }
    if (!setEquals(next, value)) value = next;
  }

  static Future<void> _storeLast(Set<String> features) async {
    try {
      await (await SharedPreferences.getInstance()).setStringList(_lastKey, features.toList()..sort());
    } on Object catch (e) {
      debugPrint('Server-Merkmale nicht gespeichert: $e');
    }
  }

  @visibleForTesting
  void debugReset() {
    known = false;
    _lastServer = const {};
    value = const {};
  }
}
