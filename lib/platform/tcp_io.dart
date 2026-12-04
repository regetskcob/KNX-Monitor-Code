import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../l10n/locale_controller.dart';
import 'tcp.dart';
import 'udp.dart';

const tcpSupported = true;

class _IoTcp implements TcpStream {
  _IoTcp(this._socket) {
    _socket.listen(
      (chunk) {
        try {
          for (final f in _splitter.add(chunk)) {
            _packets.add(f);
          }
        } on FormatException catch (e) {
          _packets.addError(UdpException(e.message));
          _socket.destroy();
        }
      },
      onError: (Object e) => _packets.addError(UdpException('$e')),
      onDone: () {
        if (!_packets.isClosed) {
          _packets.addError(UdpException(s.errorConnectionClosed));
          _packets.close();
        }
      },
    );
    // A write to a connection the gateway reset fails here, not in the stream above.
    _socket.done.then<void>(
      (_) {},
      onError: (Object e) {
        if (!_packets.isClosed) _packets.addError(UdpException('$e'));
      },
    );
  }

  final Socket _socket;
  final _splitter = KnxFrameSplitter();
  final _packets = StreamController<Uint8List>.broadcast();

  @override
  Stream<Uint8List> get packets => _packets.stream;

  @override
  void send(List<int> data) => _socket.add(data);

  @override
  void close() {
    _socket.destroy();
    if (!_packets.isClosed) _packets.close();
  }
}

Future<TcpStream> openTcp(String host, int port) async {
  try {
    // Closed by the returned TcpStream.
    // ignore: close_sinks
    final socket = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
    socket.setOption(SocketOption.tcpNoDelay, true);
    return _IoTcp(socket);
  } on SocketException catch (e) {
    throw UdpException(e.osError?.message ?? e.message);
  }
}
