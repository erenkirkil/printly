import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printly/printly.dart';
import 'package:printly_example/viewmodel/action_log_view_model.dart';
import 'package:printly_example/viewmodel/scan_view_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel methodChannel = MethodChannel('printly');
  const MethodChannel connectionEventsChannel = MethodChannel(
    'printly/connection_events',
  );
  const MethodCodec codec = StandardMethodCodec();

  late ActionLogViewModel log;
  late Printly sdk;
  late ScanViewModel vm;

  setUp(() {
    log = ActionLogViewModel();
    sdk = Printly.forTesting();
    vm = ScanViewModel(log: log, printly: sdk);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(connectionEventsChannel, null);
    vm.dispose();
    log.dispose();
  });

  test(
    'toggleScan ignores a double tap while checkPermissions is in flight',
    () async {
      final Completer<int> permissionsGate = Completer<int>();
      int checkCalls = 0;
      int startScanCalls = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            switch (call.method) {
              case 'checkPermissions':
                checkCalls++;
                return permissionsGate.future;
              case 'isLocationServiceEnabled':
                return true;
              case 'startScan':
                startScanCalls++;
                return null;
              case 'stopScan':
                return null;
              default:
                return null;
            }
          });

      vm.start();
      final Future<void> firstTap = vm.toggleScan();
      final Future<void> secondTap = vm.toggleScan();

      expect(checkCalls, 1);
      expect(startScanCalls, 0);

      permissionsGate.complete(PrintlyPermissionStatus.granted.wireCode);
      await Future.wait(<Future<void>>[firstTap, secondTap]);

      expect(checkCalls, 1);
      expect(startScanCalls, 1);
    },
  );

  test(
    'forwards per-device connection state streams and snapshots from Printly',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(connectionEventsChannel, (
            MethodCall call,
          ) async {
            return null;
          });

      final PrintlyDevice device = PrintlyDevice(
        name: 'PTP-II',
        address: 'AA:BB:CC:DD:EE:FF',
        availableTransports: const <ConnectionType>{ConnectionType.ble},
      );

      expect(
        vm.connectionStateSnapshotOf(device),
        ConnectionState.disconnected,
      );

      final List<ConnectionState> states = <ConnectionState>[];
      final StreamSubscription<ConnectionState> sub = vm
          .connectionStateOf(device)
          .listen(states.add);
      addTearDown(sub.cancel);
      await Future<void>.delayed(Duration.zero);

      final ByteData envelope = codec.encodeSuccessEnvelope(<String, Object?>{
        'device': <String, Object?>{
          'address': 'AA:BB:CC:DD:EE:FF',
          'type': ConnectionType.ble.wireCode,
          'name': 'PTP-II',
        },
        'state': ConnectionState.connected.wireCode,
      });
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            connectionEventsChannel.name,
            envelope,
            (_) {},
          );
      await Future<void>.delayed(Duration.zero);

      expect(vm.connectionStateSnapshotOf(device), ConnectionState.connected);
      expect(states, contains(ConnectionState.connected));
    },
  );

  test(
    'dispose while toggleScan is awaiting permissions completes cleanly',
    () async {
      final Completer<int> permissionsGate = Completer<int>();
      int startScanCalls = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            switch (call.method) {
              case 'checkPermissions':
                return permissionsGate.future;
              case 'startScan':
                startScanCalls++;
                return null;
              default:
                return null;
            }
          });

      final ScanViewModel localVm = ScanViewModel(log: log, printly: sdk);
      final Future<void> pending = localVm.toggleScan();
      localVm.dispose();

      permissionsGate.complete(PrintlyPermissionStatus.granted.wireCode);
      await pending;

      expect(startScanCalls, 0);
    },
  );
}
