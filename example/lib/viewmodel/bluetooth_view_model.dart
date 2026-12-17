import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:printly/printly.dart';

import 'action_log_view_model.dart';

/// Adapter state, runtime permissions and the OS settings shortcuts.
class BluetoothViewModel extends ChangeNotifier {
  BluetoothViewModel({required this._log, this._printly});

  final ActionLogViewModel _log;
  final Printly? _printly;

  Printly get _sdk => _printly ?? Printly.instance;

  BluetoothAdapterState _adapterState = BluetoothAdapterState.unknown;
  PrintlyPermissionStatus? _lastPermissionStatus;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  bool _disposed = false;

  BluetoothAdapterState get adapterState => _adapterState;
  PrintlyPermissionStatus? get lastPermissionStatus => _lastPermissionStatus;
  bool get isPoweredOn => _adapterState == BluetoothAdapterState.poweredOn;

  void _notifyIfAlive() {
    if (!_disposed) notifyListeners();
  }

  /// Subscribes to the adapter stream. On iOS the first subscriber is also what
  /// triggers the system Bluetooth prompt, so this runs from the widget's
  /// `initState` rather than at construction.
  void start() {
    _adapterSub = _sdk.adapterState.listen((BluetoothAdapterState state) {
      if (_disposed) return;
      _adapterState = state;
      _notifyIfAlive();
    });
  }

  Future<void> requestPermissions() async {
    try {
      final PrintlyPermissionStatus status = await _sdk.requestPermissions();
      if (_disposed) return;
      _lastPermissionStatus = status;
      _log.success('requestPermissions → ${status.name}');
      _notifyIfAlive();
    } catch (error) {
      if (!_disposed) {
        _log.failure('requestPermissions error → $error');
      }
    }
  }

  Future<void> requestEnableBluetooth() async {
    try {
      final bool shown = await _sdk.requestEnableBluetooth();
      if (_disposed) return;
      _log.success(
        'requestEnableBluetooth → '
        '${shown ? 'request shown' : 'no-op (already on / unavailable)'}',
      );
    } on PrintlyPermissionException catch (error) {
      // Android 12+ gates the enable dialog itself behind BLUETOOTH_CONNECT,
      // so printly refuses rather than firing an intent the OS would drop.
      // Surface the remedy instead of the raw error.
      if (!_disposed) {
        _log.failure(
          'requestEnableBluetooth → grant Bluetooth permissions first '
          '(Request Bluetooth permissions above) · $error',
        );
      }
    } catch (error) {
      if (!_disposed) {
        _log.failure('requestEnableBluetooth error → $error');
      }
    }
  }

  Future<void> openBluetoothSettings() async {
    try {
      final bool opened = await _sdk.openBluetoothSettings();
      if (_disposed) return;
      _log.success('openBluetoothSettings → ${opened ? 'ok' : 'failed'}');
    } catch (error) {
      if (!_disposed) {
        _log.failure('openBluetoothSettings error → $error');
      }
    }
  }

  Future<void> openAppSettings() async {
    try {
      final bool opened = await _sdk.openAppSettings();
      if (_disposed) return;
      _log.success('openAppSettings → ${opened ? 'ok' : 'failed'}');
    } catch (error) {
      if (!_disposed) {
        _log.failure('openAppSettings error → $error');
      }
    }
  }

  Future<void> openLocationSettings() async {
    try {
      final bool opened = await _sdk.openLocationSettings();
      if (_disposed) return;
      _log.success(
        'openLocationSettings → '
        '${opened ? 'ok' : 'not applicable on this platform'}',
      );
    } catch (error) {
      // A MissingPluginException here means the running app still carries the
      // previous native build — a hot restart reloads Dart but not Kotlin.
      if (!_disposed) {
        _log.failure('openLocationSettings error → $error');
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_adapterSub?.cancel());
    super.dispose();
  }
}
