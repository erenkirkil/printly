import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:printly/printly.dart';
import 'package:printly/src/platform/network_routing_platform.dart';
import 'package:printly/src/platform/printly_method_channel.dart';

class _FakePermissionPlatform extends PrintlyPlatform
    with MockPlatformInterfaceMixin {
  PrintlyPermissionStatus checkResult = PrintlyPermissionStatus.granted;
  PrintlyPermissionStatus requestResult = PrintlyPermissionStatus.granted;
  bool openSettingsResult = true;

  int checkCalls = 0;
  int requestCalls = 0;
  int openSettingsCalls = 0;

  @override
  Stream<PrintlyConnectionEvent> get connectionEvents =>
      const Stream<PrintlyConnectionEvent>.empty();

  @override
  Stream<PrintlyDevice> get scanResults => const Stream<PrintlyDevice>.empty();

  @override
  Future<PrintlyPermissionStatus> checkPermissions() async {
    checkCalls++;
    return checkResult;
  }

  @override
  Future<PrintlyPermissionStatus> requestPermissions() async {
    requestCalls++;
    return requestResult;
  }

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls++;
    return openSettingsResult;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PrintlyPermissionStatus wire encoding', () {
    test('wireCode is stable 0..3 for every enum value', () {
      expect(PrintlyPermissionStatus.granted.wireCode, 0);
      expect(PrintlyPermissionStatus.denied.wireCode, 1);
      expect(PrintlyPermissionStatus.permanentlyDenied.wireCode, 2);
      expect(PrintlyPermissionStatus.restricted.wireCode, 3);
    });

    test(
      'fromWireCode round-trips every known status and falls back to denied',
      () {
        for (final PrintlyPermissionStatus status
            in PrintlyPermissionStatus.values) {
          expect(PrintlyPermissionStatus.fromWireCode(status.wireCode), status);
        }
        expect(
          PrintlyPermissionStatus.fromWireCode(-1),
          PrintlyPermissionStatus.denied,
        );
        expect(
          PrintlyPermissionStatus.fromWireCode(4),
          PrintlyPermissionStatus.denied,
        );
        expect(
          PrintlyPermissionStatus.fromWireCode(5),
          PrintlyPermissionStatus.denied,
        );
        expect(
          PrintlyPermissionStatus.fromWireCode(99),
          PrintlyPermissionStatus.denied,
        );
      },
    );
  });

  group('MethodChannelPrintly permission methods', () {
    final MethodChannelPrintly platform = MethodChannelPrintly();
    const MethodChannel channel = MethodChannel(kPrintlyMethodChannelName);
    late List<String> calls;
    Object? nextResponse;
    PlatformException? nextError;

    setUp(() {
      calls = <String>[];
      nextResponse = null;
      nextError = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call.method);
            if (nextError != null) throw nextError!;
            return nextResponse;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'checkPermissions reads status over printly channel without requesting',
      () async {
        nextResponse = PrintlyPermissionStatus.granted.wireCode;
        expect(
          await platform.checkPermissions(),
          PrintlyPermissionStatus.granted,
        );
        expect(calls, <String>['checkPermissions']);
      },
    );

    test(
      'checkPermissions decodes permanentlyDenied and falls back to denied on null',
      () async {
        nextResponse = PrintlyPermissionStatus.permanentlyDenied.wireCode;
        expect(
          await platform.checkPermissions(),
          PrintlyPermissionStatus.permanentlyDenied,
        );

        nextResponse = null;
        expect(
          await platform.checkPermissions(),
          PrintlyPermissionStatus.denied,
        );
      },
    );

    test(
      'requestPermissions invokes requestPermissions and decodes status',
      () async {
        nextResponse = PrintlyPermissionStatus.restricted.wireCode;
        expect(
          await platform.requestPermissions(),
          PrintlyPermissionStatus.restricted,
        );
        expect(calls, <String>['requestPermissions']);
      },
    );

    test('requestPermissions maps PlatformException(permission_denied) to '
        'PrintlyPermissionException', () async {
      nextError = PlatformException(
        code: 'permission_denied',
        message: 'Missing NSBluetoothAlwaysUsageDescription in Info.plist',
      );
      await expectLater(
        platform.requestPermissions(),
        throwsA(isA<PrintlyPermissionException>()),
      );
    });

    test('openAppSettings invokes openAppSettings and unwraps bool', () async {
      nextResponse = true;
      expect(await platform.openAppSettings(), isTrue);
      expect(calls, <String>['openAppSettings']);

      nextResponse = null;
      expect(await platform.openAppSettings(), isFalse);
    });
  });

  group('Printly facade & NetworkRoutingPlatform permission delegation', () {
    late _FakePermissionPlatform fake;

    setUp(() {
      fake = _FakePermissionPlatform();
      PrintlyPlatform.instance = fake;
    });

    test('facade delegates checkPermissions, requestPermissions, and '
        'openAppSettings through PrintlyPlatform', () async {
      final Printly printly = Printly.forTesting();
      fake
        ..checkResult = PrintlyPermissionStatus.denied
        ..requestResult = PrintlyPermissionStatus.granted
        ..openSettingsResult = true;

      expect(await printly.checkPermissions(), PrintlyPermissionStatus.denied);
      expect(
        await printly.requestPermissions(),
        PrintlyPermissionStatus.granted,
      );
      expect(await printly.openAppSettings(), isTrue);

      expect(fake.checkCalls, 1);
      expect(fake.requestCalls, 1);
      expect(fake.openSettingsCalls, 1);
    });

    test(
      'NetworkRoutingPlatform forwards permission calls to inner platform',
      () async {
        final NetworkRoutingPlatform routing = NetworkRoutingPlatform(
          inner: fake,
        );
        addTearDown(routing.dispose);

        fake
          ..checkResult = PrintlyPermissionStatus.permanentlyDenied
          ..requestResult = PrintlyPermissionStatus.permanentlyDenied
          ..openSettingsResult = false;

        expect(
          await routing.checkPermissions(),
          PrintlyPermissionStatus.permanentlyDenied,
        );
        expect(
          await routing.requestPermissions(),
          PrintlyPermissionStatus.permanentlyDenied,
        );
        expect(await routing.openAppSettings(), isFalse);
      },
    );
  });
}
