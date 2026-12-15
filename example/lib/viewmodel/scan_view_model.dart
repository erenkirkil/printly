import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:printly/printly.dart';

import 'action_log_view_model.dart';

/// Discovery and connection lifecycle: the device list, the scan toggle and
/// connect/disconnect.
class ScanViewModel extends ChangeNotifier {
  ScanViewModel({required this._log, this._printly});

  final ActionLogViewModel _log;
  final Printly? _printly;

  Printly get _sdk => _printly ?? Printly.instance;

  List<PrintlyDevice> _devices = const <PrintlyDevice>[];
  bool _scanning = false;
  bool _namedOnly = true;
  bool _toggleBusy = false;
  bool _disposed = false;
  PrintlyDevice? _activeDevice;

  StreamSubscription<List<PrintlyDevice>>? _devicesSub;
  StreamSubscription<bool>? _scanningSub;
  StreamSubscription<PrintlyDevice?>? _activeDeviceSub;

  bool get scanning => _scanning;
  bool get namedOnly => _namedOnly;
  PrintlyDevice? get activeDevice => _activeDevice;

  /// Per-device connection state stream forwarded from the SDK so Views never
  /// reach for `Printly.instance` directly.
  Stream<ConnectionState> connectionStateOf(PrintlyDevice device) =>
      _sdk.connectionStateOf(device);

  /// Synchronous snapshot of [connectionStateOf] for [device].
  ConnectionState connectionStateSnapshotOf(PrintlyDevice device) =>
      _sdk.connectionStateSnapshotOf(device);

  void _notifyIfAlive() {
    if (!_disposed) notifyListeners();
  }

  /// Every discovered device, unfiltered.
  List<PrintlyDevice> get devices => _devices;

  /// Since 0.3.0 the heavy lifting happens in the SDK: [toggleScan] passes
  /// `includeUnnamed: !namedOnly` to `startScan()`, so in named-only mode
  /// nameless BLE advertisements are dropped natively and never even cross
  /// the platform channel. The residual UI filter below only hides nameless
  /// *Classic* sightings (which the SDK deliberately lets through — their
  /// name can arrive in a later inquiry broadcast) and anything discovered
  /// before the toggle was flipped.
  List<PrintlyDevice> get visibleDevices => _namedOnly
      ? _devices
            .where((PrintlyDevice d) => (d.name ?? '').isNotEmpty)
            .toList(growable: false)
      : _devices;

  set namedOnly(bool value) {
    if (_namedOnly == value) return;
    _namedOnly = value;
    if (_scanning) {
      // The native filter is fixed per scan; the wire value is only sent on
      // startScan. Say so instead of letting the toggle look broken.
      _log.success(
        'named-only → ${value ? 'on' : 'off'} (native filter '
        'applies from the next scan)',
      );
    }
    notifyListeners();
  }

  void start() {
    _devicesSub = _sdk.devicesStream.listen((List<PrintlyDevice> devices) {
      if (_disposed) return;
      _devices = devices;
      _notifyIfAlive();
    });
    _scanningSub = _sdk.isScanningStream.listen((bool scanning) {
      if (_disposed) return;
      _scanning = scanning;
      _notifyIfAlive();
    });
    _activeDeviceSub = _sdk.activeDeviceStream.listen((PrintlyDevice? device) {
      if (_disposed) return;
      _activeDevice = device;
      _notifyIfAlive();
    });
  }

  Future<void> toggleScan() async {
    if (_toggleBusy || _disposed) return;
    _toggleBusy = true;
    try {
      if (_scanning) {
        await _sdk.stopScan();
        if (!_disposed) _log.success('stopScan → ok');
      } else {
        final PrintlyPermissionStatus current = await _sdk.checkPermissions();
        if (_disposed) return;
        _log.success('checkPermissions → ${current.name}');
        if (current != PrintlyPermissionStatus.granted) {
          final PrintlyPermissionStatus asked = await _sdk.requestPermissions();
          if (_disposed) return;
          _log.success('requestPermissions → ${asked.name}');
          if (asked != PrintlyPermissionStatus.granted) {
            _log.failure('scan aborted → permissions ${asked.name}');
            return;
          }
        }
        if (!await _sdk.isLocationServiceEnabled()) {
          // Android below API 31 finds nothing at all with the service off, and
          // the platform reports no error — say so instead of showing an empty
          // list the user cannot explain.
          if (!_disposed) {
            _log.failure(
              'scan aborted → location service off (Android <12 needs it; '
              'Settings → Open location settings)',
            );
          }
          return;
        }
        if (_disposed) return;
        _sdk.clearDevices();
        await _sdk.startScan(includeUnnamed: !_namedOnly);
        if (!_disposed) {
          _log.success('startScan → ok (includeUnnamed=${!_namedOnly})');
        }
      }
    } catch (error) {
      if (!_disposed) _log.failure('scan error → $error');
    } finally {
      _toggleBusy = false;
    }
  }

  Future<void> connect(PrintlyDevice device) async {
    try {
      // Stop scanning first. Once the printer has been found the scan is pure
      // cost — battery, and on Android a radio busy scanning while a GATT link
      // is being set up is a well-known source of connection failures. printly
      // does not do this for you: silently cancelling a scan the app started
      // would be a surprising side effect, and an app juggling several
      // printers may genuinely want to keep looking.
      await stopScanIfRunning();
      if (_disposed) return;
      _log.success(
        'connect attempt → ${device.address} '
        'transports=${device.availableTransports.map((ConnectionType t) => t.name).join('+')} '
        'seenInScan=${device.seenInScan} bonded=${device.isBonded}'
        '${device.rssi != null ? ' rssi=${device.rssi}' : ''}',
      );
      await _sdk.connect(device);
      if (!_disposed) {
        _log.success(
          'connect → ${device.address} '
          'via ${_sdk.transportOf(device)?.name}',
        );
      }
    } catch (error) {
      if (!_disposed) {
        _log.failure(
          'connect error → '
          'via ${_sdk.transportOf(device)?.name ?? 'unresolved'} · $error',
        );
      }
    }
  }

  /// Stops an in-flight scan; a no-op when nothing is running.
  ///
  /// Also called when the Scan tab goes off screen — a scan nobody is looking
  /// at is just radio time.
  Future<void> stopScanIfRunning() async {
    if (!_scanning) return;
    try {
      await _sdk.stopScan();
    } catch (error) {
      if (!_disposed) _log.failure('stopScan error → $error');
    }
  }

  Future<void> disconnect(PrintlyDevice device) async {
    try {
      await _sdk.disconnect(device: device);
      if (!_disposed) _log.success('disconnect → ${device.address}');
    } catch (error) {
      if (!_disposed) _log.failure('disconnect error → $error');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_devicesSub?.cancel());
    unawaited(_scanningSub?.cancel());
    unawaited(_activeDeviceSub?.cancel());
    super.dispose();
  }
}
