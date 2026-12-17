import 'dart:async';

import '../platform/printly_platform_interface.dart';
import 'bluetooth_adapter_state.dart';
import 'value_stream_subject.dart';

/// Internal manager that wraps the platform [PrintlyPlatform.adapterState]
/// stream and caches the latest emitted value so that synchronous getters
/// such as `Printly.instance.isBluetoothAvailable` can be served without a
/// round-trip to the platform channel.
///
/// The cache is only populated while at least one subscriber has attached to
/// [stream]; before that the cached state stays at
/// [BluetoothAdapterState.unknown].
class BluetoothManager {
  /// Creates a manager bound to the given [platform] instance. Defaults to
  /// the registered [PrintlyPlatform.instance] when omitted.
  BluetoothManager({PrintlyPlatform? platform})
    : _platform = platform ?? PrintlyPlatform.instance;

  final PrintlyPlatform _platform;

  /// Unseeded on purpose: before the native observer emits its first real
  /// radio state, early subscribers must not receive a synthetic `unknown`,
  /// while any late subscriber joining *after* an event has arrived gets the
  /// latest observed state replayed immediately. `onListen` defers touching
  /// the native event channel (which triggers the iOS Bluetooth permission
  /// prompt) until a listener actually subscribes.
  late final ValueStreamSubject<BluetoothAdapterState> _subject =
      ValueStreamSubject<BluetoothAdapterState>(onListen: _ensureStarted);

  StreamSubscription<BluetoothAdapterState>? _subscription;

  BluetoothAdapterState _currentState = BluetoothAdapterState.unknown;

  /// Most recently observed adapter state.
  ///
  /// Defaults to [BluetoothAdapterState.unknown] until the first event is
  /// received from the platform.
  BluetoothAdapterState get currentState => _currentState;

  /// Broadcast stream of adapter state changes.
  ///
  /// The underlying native observer is started on first subscription and
  /// stays alive for the lifetime of the application. Late subscribers
  /// receive the most recently observed state immediately once the native
  /// observer has emitted at least once.
  Stream<BluetoothAdapterState> get stream => _subject.stream;

  /// Convenience flag mirroring
  /// `currentState == BluetoothAdapterState.poweredOn`. Returns `false`
  /// before the first state event arrives.
  bool get isBluetoothAvailable =>
      _currentState == BluetoothAdapterState.poweredOn;

  void _ensureStarted() {
    if (_subscription != null) {
      return;
    }
    _subscription = _platform.adapterState.listen(
      (BluetoothAdapterState state) {
        _currentState = state;
        if (!_subject.isClosed) {
          _subject.add(state);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!_subject.isClosed) {
          _subject.addError(error, stackTrace);
        }
      },
    );
  }

  /// Cancels the native subscription. Intended for tests; the SDK does not
  /// dispose managers at runtime.
  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    await _subject.close();
  }
}
