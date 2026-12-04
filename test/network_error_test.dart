import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/knx/network_error.dart';
import 'package:knx_monitor/l10n/locale_controller.dart';
import 'package:knx_monitor/platform/addon.dart';

void main() {
  test('system network errors become known causes, never the raw text', () {
    expect(networkErrorText('No route to host'), s.errorNetworkUnreachable);
    expect(
      networkErrorText('SocketException: Network is unreachable (OS Error: errno = 51)'),
      s.errorNetworkUnreachable,
    );
    expect(networkErrorText("Failed host lookup: 'knx.local'"), s.errorHostUnknown);
    expect(networkErrorText('Connection refused'), s.errorConnectionRefused);
    expect(networkErrorText('Connection reset by peer'), s.errorConnectionClosed);
    expect(networkErrorText(s.errorConnectionClosed), s.errorConnectionClosed);
    expect(networkErrorText('Connection timed out'), s.errorGatewayNoResponse);
    final other = networkErrorText('SocketException: something odd (OS Error: errno = 65)');
    expect(other, s.errorNetworkOther);
    expect(other, isNot(contains('errno')));
  });

  test('refused downloads: known server texts in the app\'s words, others general', () {
    List<int> text(String t) => utf8.encode(t);
    expect(Addon.downloadError(429, text('Es läuft schon ein ETS-Export.')).message, s.boxExportBusy);
    expect(Addon.downloadError(400, text('Noch kein Verlauf aufgezeichnet.')).message, s.boxNoHistoryYet);
    expect(Addon.downloadError(400, text('to muss nach from liegen.')).message, s.boxRequestFailed);
    expect(Addon.downloadError(500, const []).message, s.boxRequestFailed);
    final structured = Addon.downloadError(403, text(jsonEncode({'error': 'x', 'problem': 'p'})));
    expect(structured.problem, 'p');
  });
}
