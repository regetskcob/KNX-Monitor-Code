import 'package:flutter/foundation.dart';

import '../l10n/locale_controller.dart';

/// A network error of the system ("No route to host", "SocketException … errno = 65") in plain
/// words. The raw text tells the reader nothing and comes in the system's language; it only goes to
/// the debug log.
String networkErrorText(String raw) {
  final lower = raw.toLowerCase();
  bool has(List<String> words) => words.any(lower.contains);
  if (has(const [
    'failed host lookup',
    'nodename nor servname',
    'name or service not known',
    'no address associated',
  ])) {
    return s.errorHostUnknown;
  }
  if (has(const ['unreachable', 'no route', 'network is down', 'host is down'])) return s.errorNetworkUnreachable;
  if (has(const ['refused'])) return s.errorConnectionRefused;
  if (has(const ['reset by peer', 'broken pipe', 'connection closed', 'connection abort'])) {
    return s.errorConnectionClosed;
  }
  if (has(const ['timed out', 'timeout'])) return s.errorGatewayNoResponse;
  // Our own texts (already translated) pass.
  for (final known in [s.errorConnectionClosed, s.errorNetworkUnreachable, s.errorHostUnknown]) {
    if (raw == known) return raw;
  }
  debugPrint('Netzwerkfehler: $raw');
  return s.errorNetworkOther;
}
