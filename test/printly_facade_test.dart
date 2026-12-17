import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:printly/printly.dart';
import 'package:printly/src/bluetooth/connection_controller.dart';

class _FakePlatform extends PrintlyPlatform with MockPlatformInterfaceMixin {
  final StreamController<PrintlyConnectionEvent> events =
      StreamController<PrintlyConnectionEvent>.broadcast();
  final StreamController<BluetoothAdapterState> adapter =
      StreamController<BluetoothAdapterState>.broadcast();

  int connectCalls = 0;
  final List<PrintlyDevice> connectDevices = <PrintlyDevice>[];
  int requestEnableBluetoothCalls = 0;
  bool requestEnableBluetoothResult = true;
  int isLocationServiceEnabledCalls = 0;
  bool isLocationServiceEnabledResult = true;
  int isLocationRequiredCalls = 0;
  bool isLocationRequiredResult = false;
  int openLocationSettingsCalls = 0;
  bool openLocationSettingsResult = true;
  int writeCalls = 0;
  ConnectionType? lastWriteTransport;

  @override
  Stream<PrintlyConnectionEvent> get connectionEvents => events.stream;

  @override
  Stream<BluetoothAdapterState> get adapterState => adapter.stream;

  @override
  Future<void> connect({
    required PrintlyDevice device,
    required ConnectionType transport,
    Duration? timeout,
  }) async {
    connectCalls++;
    connectDevices.add(device);
  }

  @override
  Future<void> disconnect({
    required PrintlyDevice device,
    required ConnectionType transport,
  }) async {}

  @override
  Stream<PrintlyDevice> get scanResults => const Stream<PrintlyDevice>.empty();

  @override
  Future<void> startScan({
    required Set<ConnectionType> types,
    bool includeUnnamed = false,
  }) async {}

  @override
  Future<void> stopScan() async {}

  @override
  Future<bool> requestEnableBluetooth() async {
    requestEnableBluetoothCalls++;
    return requestEnableBluetoothResult;
  }

  @override
  Future<bool> isLocationServiceEnabled() async {
    isLocationServiceEnabledCalls++;
    return isLocationServiceEnabledResult;
  }

  @override
  Future<bool> isLocationRequired() async {
    isLocationRequiredCalls++;
    return isLocationRequiredResult;
  }

  @override
  Future<bool> openLocationSettings() async {
    openLocationSettingsCalls++;
    return openLocationSettingsResult;
  }

  @override
  Future<void> write({
    required PrintlyDevice device,
    required ConnectionType transport,
    required Uint8List bytes,
  }) async {
    writeCalls++;
    lastWriteTransport = transport;
  }

  Future<void> close() async {
    await events.close();
    await adapter.close();
  }
}

final PrintlyDevice device = PrintlyDevice(
  address: 'AA:BB:CC:DD:EE:FF',
  availableTransports: <ConnectionType>{ConnectionType.classic},
  name: 'PTP-II',
);

/// A never-connected dual-mode device, used to exercise `print()`'s
/// transport-fallback path (see the `print() transport fallback` group).
final PrintlyDevice dualModeDevice = PrintlyDevice(
  address: '11:22:33:44:55:66',
  availableTransports: <ConnectionType>{
    ConnectionType.classic,
    ConnectionType.ble,
  },
  name: 'Dual-mode printer',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakePlatform platform;

  setUp(() {
    platform = _FakePlatform();
    PrintlyPlatform.instance = platform;
  });

  tearDown(() async {
    await platform.close();
  });

  group('newJob (synchronous)', () {
    test('returns a PrintJob synchronously with default 58 mm paper', () {
      final Printly printly = Printly.forTesting();
      final PrintJob job = printly.newJob();

      expect(job.paperWidth, PrintlyPaperWidth.mm58);
      expect(job.text('OK').build(), isNotEmpty);
    });

    test('config paperWidth takes precedence over paperWidth argument', () {
      final Printly printly = Printly.forTesting();
      final PrintJob job = printly.newJob(
        paperWidth: PrintlyPaperWidth.mm58,
        config: const PrintConfig(paperWidth: PrintlyPaperWidth.mm80),
      );

      expect(job.paperWidth, PrintlyPaperWidth.mm80);
    });
  });

  group('requestEnableBluetooth', () {
    test('delegates to the platform and returns its flag', () async {
      final Printly printly = Printly.forTesting();
      platform.requestEnableBluetoothResult = true;

      expect(await printly.requestEnableBluetooth(), isTrue);
      expect(platform.requestEnableBluetoothCalls, 1);
    });

    test('passes through a false (already-on / no-op) result', () async {
      final Printly printly = Printly.forTesting();
      platform.requestEnableBluetoothResult = false;

      expect(await printly.requestEnableBluetooth(), isFalse);
      expect(platform.requestEnableBluetoothCalls, 1);
    });
  });

  group('isLocationServiceEnabled', () {
    test('delegates to the platform and returns its flag', () async {
      final Printly printly = Printly.forTesting();
      platform.isLocationServiceEnabledResult = false;

      expect(await printly.isLocationServiceEnabled(), isFalse);
      expect(platform.isLocationServiceEnabledCalls, 1);
    });
  });

  group('isLocationRequired', () {
    test('delegates to the platform and returns its flag', () async {
      final Printly printly = Printly.forTesting();
      platform.isLocationRequiredResult = true;

      expect(await printly.isLocationRequired(), isTrue);
      expect(platform.isLocationRequiredCalls, 1);
    });

    test('is independent of the location service answer', () async {
      // The two questions can disagree: a pre-31 device with the permission
      // still required, but the location service switched off. A consumer
      // that conflates them shows the wrong prompt, so the facade must keep
      // the two calls separate rather than deriving one from the other.
      final Printly printly = Printly.forTesting();
      platform.isLocationRequiredResult = true;
      platform.isLocationServiceEnabledResult = false;

      expect(await printly.isLocationRequired(), isTrue);
      expect(await printly.isLocationServiceEnabled(), isFalse);
    });
  });

  group('openLocationSettings', () {
    test('delegates to the platform and returns its flag', () async {
      final Printly printly = Printly.forTesting();
      platform.openLocationSettingsResult = true;

      expect(await printly.openLocationSettings(), isTrue);
      expect(platform.openLocationSettingsCalls, 1);
    });
  });

  group('print() transport fallback', () {
    test('a never-connected device resolves its transport via '
        'resolveTransport() instead of requiring a prior connect()', () async {
      final Printly printly = Printly.forTesting();

      // dualModeDevice has never been passed to connect(), so
      // ConnectionController.transportOf() is null and print() must fall
      // back to ConnectionController.resolveTransport(). The test host is
      // neither iOS nor Android, so the real Platform.isIOS reads false
      // inside resolveTransport and it takes the same "Android" branch
      // exercised directly in connection_controller_test.dart — classic
      // wins for a dual-mode device.
      await printly.print(dualModeDevice, printly.newJob());

      expect(platform.writeCalls, 1);
      expect(platform.lastWriteTransport, ConnectionType.classic);
      expect(platform.connectCalls, 0); // print() never connects first.
    });

    test(
      'iOS classic-only device: PrintlyUnsupportedException(classicRequiresMfi) '
      'is the error print() would surface as a Future rejection',
      () {
        // Printly.print() resolves the transport with
        // ConnectionController.resolveTransport(device, isIOS: Platform.isIOS)
        // — the real dart:io Platform.isIOS, not an injectable seam
        // (verified: IOOverrides only covers File/Directory/Socket, not
        // Platform). A host-run unit test can therefore never drive print()
        // itself down the iOS branch to observe the wrapping
        // `Future<void>.error(error, stackTrace)` in printly_base.dart's
        // catch clause. What's independently testable — and is tested here
        // — is that resolveTransport (the function print() delegates to)
        // throws exactly PrintlyUnsupportedException(classicRequiresMfi) for
        // a classic-only device under the iOS rule, which is the value that
        // catch clause would forward. See also the "resolveTransport (pure)"
        // group in connection_controller_test.dart for the same contract
        // exercised directly against resolveTransport.
        expect(
          () => ConnectionController.resolveTransport(device, isIOS: true),
          throwsA(
            isA<PrintlyUnsupportedException>().having(
              (PrintlyUnsupportedException e) => e.code,
              'code',
              PrintlyErrorCode.classicRequiresMfi,
            ),
          ),
        );
      },
    );
  });

  group('network transport', () {
    late ServerSocket server;
    late List<int> received;
    late StreamSubscription<Socket> accepts;

    setUp(() async {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      received = <int>[];
      accepts = server.listen((Socket s) {
        s.listen((List<int> data) => received.addAll(data));
      });
    });

    tearDown(() async {
      await accepts.cancel();
      await server.close();
    });

    test('connect -> print -> disconnect over TCP loopback', () async {
      // The facade builds its NetworkRoutingPlatform around
      // PrintlyPlatform.instance at construction. The _FakePlatform set in
      // the outer setUp is the inner (Bluetooth) side; the network side is a
      // real Dart socket regardless, so this test does not touch the fake.
      final Printly printly = Printly.forTesting();
      final PrintlyDevice net = PrintlyDevice.network(
        host: '127.0.0.1',
        port: server.port,
      );

      await printly.connect(net);
      expect(printly.activeDevice?.address, net.address);
      expect(printly.transportOf(net), ConnectionType.network);

      final PrintJob job = printly.newJob();
      job.text('hi');
      await printly.print(net, job);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(received, isNotEmpty);
      expect(platform.writeCalls, 0); // never reached the Bluetooth platform.

      await printly.disconnect(device: net);
      expect(printly.activeDevice, isNull);
    });

    test('connect to a network device no longer throws '
        'PrintlyUnsupportedException', () async {
      final Printly printly = Printly.forTesting();
      final PrintlyDevice net = PrintlyDevice.network(
        host: '127.0.0.1',
        port: server.port,
      );
      // Must not throw networkNotSupported.
      await printly.connect(net);
      await printly.disconnect(device: net);
    });

    test(
      'discoverNetworkPrinters finds a loopback listener and preserves an '
      'already-connected single-socket printer without re-dialing it',
      () async {
        int acceptCount = 0;
        final ServerSocket singleSocketPrinter = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        final StreamSubscription<Socket> sub = singleSocketPrinter.listen((
          Socket s,
        ) {
          acceptCount++;
        });
        addTearDown(() async {
          await sub.cancel();
          await singleSocketPrinter.close();
        });

        final Printly printly = Printly.forTesting();

        // 1. Unconnected discovery probes the port once and finds the printer.
        final List<PrintlyDevice> beforeConnect = await printly
            .discoverNetworkPrinters(
              hosts: <String>['127.0.0.1'],
              port: singleSocketPrinter.port,
            );
        expect(beforeConnect.length, 1);
        expect(
          beforeConnect.single.address,
          '127.0.0.1:${singleSocketPrinter.port}',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(acceptCount, 1);

        // 2. Connect to the discovered printer (acceptCount becomes 2).
        await printly.connect(beforeConnect.single);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(acceptCount, 2);

        // 3. Running discoverNetworkPrinters while connected must still include
        //    the active printer WITHOUT opening a third TCP connection.
        final List<PrintlyDevice> whileConnected = await printly
            .discoverNetworkPrinters(
              hosts: <String>['127.0.0.1'],
              port: singleSocketPrinter.port,
            );
        expect(whileConnected.length, 1);
        expect(whileConnected.single.address, beforeConnect.single.address);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(acceptCount, 2);

        await printly.disconnect(device: beforeConnect.single);
      },
    );
  });
}
