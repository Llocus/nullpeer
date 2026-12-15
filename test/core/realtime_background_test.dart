import 'dart:async';
import 'dart:convert';

import 'package:nullpeer/core/realtime/realtime_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class FakeSink implements WebSocketSink {
  final sent = <Map<String, dynamic>>[];

  @override
  void add(dynamic data) => sent.add((jsonDecode(data as String) as Map).cast<String, dynamic>());

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) async {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}

  @override
  Future<void> get done => Completer<void>().future;
}

class FakeSocket with StreamChannelMixin<dynamic> implements WebSocketChannel {
  final incoming = StreamController<dynamic>();

  @override
  final FakeSink sink = FakeSink();

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  Future<void> get ready async {}

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;
}

void main() {
  testWidgets('in the background the heartbeat slows down and the server is told, and presence is refreshed on return', (tester) async {
    {
      final socket = FakeSocket();
      final client = RealtimeClient(uri: Uri.parse('ws://test'), token: () => 't', deviceId: 'd', connector: (_) => socket);
      unawaited(client.connect());
      await tester.pump();
      socket.incoming.add(jsonEncode({'type': 'ready'}));
      await tester.pump();
      int pings() => socket.sink.sent.where((event) => event['type'] == 'ping').length;

      await tester.pump(const Duration(minutes: 3));
      expect(pings(), 7);

      client.background = true;
      expect(socket.sink.sent.last, {
        'type': 'background',
        'payload': {'on': true},
      });
      final before = pings();
      await tester.pump(const Duration(minutes: 9));
      expect(pings() - before, 3);

      client.background = false;
      final types = socket.sink.sent.reversed.take(2).map((event) => event['type']).toList();
      expect(types, ['sync_presence', 'background']);
      await client.dispose();
    }
  });

  testWidgets('a reconnect in the background tells the server again', (tester) async {
    {
      final socket = FakeSocket();
      final client = RealtimeClient(uri: Uri.parse('ws://test'), token: () => 't', deviceId: 'd', connector: (_) => socket)..background = true;
      unawaited(client.connect());
      await tester.pump();
      socket.incoming.add(jsonEncode({'type': 'ready'}));
      await tester.pump();
      expect(socket.sink.sent.map((event) => event['type']), ['auth', 'background']);
      await client.dispose();
    }
  });

  testWidgets('a network change opens a fresh connection to the server right away instead of waiting out the backoff', (tester) async {
    {
      final sockets = <FakeSocket>[];
      final client = RealtimeClient(uri: Uri.parse('ws://test'), token: () => 't', deviceId: 'd', connector: (_) => (sockets..add(FakeSocket())).last);
      final statuses = <RealtimeStatus>[];
      client.statusChanges.listen(statuses.add);
      unawaited(client.connect());
      await tester.pump();
      sockets.last.incoming.add(jsonEncode({'type': 'ready'}));
      await tester.pump();
      expect(client.isConnected, isTrue);

      client.networkChanged();
      await tester.pump();
      expect(sockets, hasLength(2));
      expect(sockets.last.sink.sent.single['type'], 'auth');
      sockets.last.incoming.add(jsonEncode({'type': 'ready'}));
      await tester.pump();
      expect(client.isConnected, isTrue);
      expect(statuses.where((status) => status == RealtimeStatus.connected), hasLength(2));

      unawaited(sockets.first.incoming.close());
      await tester.pump();
      expect(client.isConnected, isTrue, reason: 'the old socket closing late does not drop the new one');

      unawaited(sockets.last.incoming.close());
      await tester.pump();
      expect(client.isConnected, isFalse);
      client.networkChanged();
      await tester.pump();
      expect(sockets, hasLength(3), reason: 'a network change skips the retry wait');
      await client.dispose();
    }
  });

  testWidgets('a suspected stale server connection is reopened, but one that just connected is left alone', (tester) async {
    {
      final sockets = <FakeSocket>[];
      final client = RealtimeClient(
        uri: Uri.parse('ws://test'),
        token: () => 't',
        deviceId: 'd',
        connector: (_) => (sockets..add(FakeSocket())).last,
        refreshGrace: const Duration(milliseconds: 50),
      );
      unawaited(client.connect());
      await tester.pump();
      sockets.last.incoming.add(jsonEncode({'type': 'ready'}));
      await tester.pump();
      client.refresh();
      await tester.pump();
      expect(sockets, hasLength(1));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      client.refresh();
      await tester.pump();
      expect(sockets, hasLength(2));
      client.refresh();
      await tester.pump();
      expect(sockets, hasLength(2), reason: 'an attempt that just started gets time to finish');
      await client.dispose();
    }
  });

  testWidgets('a connection attempt that hangs on a dead network is abandoned and tried again right away', (tester) async {
    {
      final sockets = <HangingSocket>[];
      final client = RealtimeClient(
        uri: Uri.parse('ws://test'),
        token: () => 't',
        deviceId: 'd',
        connector: (_) => (sockets..add(HangingSocket())).last,
        attemptTimeout: const Duration(seconds: 6),
      );
      unawaited(client.connect());
      await tester.pump();
      expect(sockets, hasLength(1));
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 1));
      expect(sockets, hasLength(2));
      await tester.pump(const Duration(seconds: 7));
      expect(sockets, hasLength(3), reason: 'no growing backoff while the network is just silent');
      await client.dispose();
      await tester.pump(const Duration(seconds: 7));
    }
  });
}

class HangingSocket extends FakeSocket {
  @override
  Future<void> get ready => Completer<void>().future;
}
