## 1.0.0

- **Breaking:** `Printly.instance.newJob()` and `PrintJob.create()` are now synchronous, returning `PrintJob` directly instead of `Future<PrintJob>`.
- **Breaking:** Removed deprecated last-device persistence and auto-reconnect APIs (`loadLastConnectedDevice()`, `lastConnectedDevice`, `forgetLastConnectedDevice()`, `reconnectLastDevice()`, `enableAutoReconnect()`, `isAutoReconnectEnabled`); persist printer records in app storage via `PrintlyDevice.toJson()` / `PrintlyDevice.fromJson()`.
- **Breaking:** Simplified canonical ESC/POS framing: `FS .` is emitted once per job in the reset header, `ESC $ 0 0` is no longer prefixed before `text()`, and `ESC t n` code-page selection is cached per job.
- **Breaking:** Removed `PrintlyPlatform.getAndroidSdkInt()` and unreachable `PrintlyPermissionStatus.limited` / `.provisional` enum values.
- Replaced `esc_pos_utils_plus` with a built-in pure-Dart `EscPosEncoder` (fixes two-byte QR payload lengths above 252 bytes and adds release-build operand checks).
- Moved Bluetooth permission handling (`checkPermissions()`, `requestPermissions()`, `openAppSettings()`) to native Android/iOS and exposed them on `PrintlyPlatform`; iOS apps no longer need the `PERMISSION_BLUETOOTH=1` Podfile macro and build with 100% Swift Package Manager dependencies.
- Removed all third-party runtime dependencies (`esc_pos_utils_plus`, `shared_preferences`, `permission_handler`, `rxdart`), eliminating 31 direct and transitive packages and the 66 KB `capabilities.json` asset.
- Fixed Android 14+ (API 34+) Bluetooth Classic discovery where package-targeted `ACTION_FOUND` broadcasts from `com.android.bluetooth` were dropped when the receiver was registered as `RECEIVER_NOT_EXPORTED`.

## 0.5.0

- Added TCP/9100 network (Ethernet/Wi-Fi) printing for `PrintlyDevice.network(host:, port:)` over pure Dart sockets (Android apps must declare `android.permission.INTERNET`; iOS apps should add `NSLocalNetworkUsageDescription`).
- Added `discoverNetworkPrinters()` for zero-write TCP/9100 LAN `/24` subnet discovery, reusing already-open sockets and surfacing OS permission denial (`EACCES`/`EPERM` or iOS Local Network `EHOSTUNREACH`) as `PrintlyScanException(permissionDenied)`.
- Fixed `PrintlyScanSession` `isScanning` state reset on `stop()` and subscription rollback when `start()` fails at the platform layer.
- Fixed a `ScanController` race where `stopScan()` during an in-flight `startScan()` could leave an orphaned native scan running.
- Fixed `BluetoothManager.stream` lazy initialization and late-subscriber replay, typed exception mapping across `connect()` and helper channels, Android Classic RFCOMM concurrent write guarding (`writeBusy`), and iOS CoreBluetooth adapter-off/reset reconciliation.
- Improved Flutter 3.50 compatibility while keeping the Flutter 3.44.0 package floor.

## 0.4.0

- Added `isLocationRequired()` to report whether Bluetooth scanning requires location permission on the current OS/API level (separate from `isLocationServiceEnabled()`).
- Exported `PrintlyPlatform` from `package:printly/printly.dart` so consumers can write unit-test fakes without importing internals or stubbing raw method channels.
- Raised minimum Flutter to `3.44.0` (Dart `3.12.0`), minimum iOS to `15.0`, and Android JVM target to Java 17; migrated the Android module to AGP built-in Kotlin.
- Fixed `ios/printly.podspec` version parity with `pubspec.yaml`.

## 0.3.0

- **Breaking:** `startScan()` now excludes unnamed BLE advertisements by default (pass `includeUnnamed: true` to include them); `PrintlyPlatform.startScan()` gains a `bool includeUnnamed` parameter.
- Deprecated the last-device persistence and auto-reconnect APIs (removed in `1.0.0`).
- Documented connecting directly to a known address via `PrintlyDevice` without scanning.
- Stopped `devicesStream` from re-emitting the full list on RSSI-only updates (`ScanController.currentDevices` continues to expose live RSSI).
- Fixed `devicesStream` emitting buffered Android BLE results after `stopScan()` had already completed.

## 0.2.0

- **Breaking:** Unified Classic and BLE sightings of the same printer into one `PrintlyDevice` (`availableTransports` replaces `type`, address-only equality, non-`const` constructor).
- **Breaking:** Moved transport selection to `connect(transport:)` (Android prefers Classic, iOS uses BLE); `PrintlyPlatform.connect()` / `disconnect()` / `write()` now require `ConnectionType transport`.
- **Breaking:** Lowered `kDefaultScanTimeout` from 30 s to 10 s, made default scan transports platform-aware, and stopped Android `adapterState` from freezing on `unauthorized` (use `checkPermissions()`).
- Added `Printly.newScanSession()` / `PrintlyScanSession`, `ScanStrategy.classicFirst`, `Printly.defaultScanTimeout`, `startScan(includeBonded:)`, `Printly.transportOf()`, `checkPermissions()`, `requestEnableBluetooth()`, `isLocationServiceEnabled()`, and `openLocationSettings()`.
- Added `TurkishCodePage.toLatin1()`, `PrintlyUnmappable` sanitization options on `PrintJob.qr()` and `PrintJob.barcode()`, and `PrintlyDevice.seenInScan` / `hasName` / `mergeWith()` / `fromWireMap()`.
- Fixed an Android BLE `requestMtu()` / `discoverServices()` GATT queue race, Android pre-API-31 location-service-off scan rejection, blank-name merge clobbering, and `CODE128` invalid-character validation.

## 0.1.0

- Initial release: Flutter Bluetooth thermal printing SDK (Android Classic + BLE, iOS BLE) with Kotlin, Swift, and Dart layers.
- Added fluent `PrintJob` builder (text, feed, cut, divider, raw bytes, 7 barcode symbologies, and auto-sized QR) with Turkish code-page encoding (CP857, Windows-1254, ISO-8859-9).
- Added `PrintlyRaster` (`text()`, `image()`, `widgetKey()`) and immutable `PrintlyBitmap` with Floyd-Steinberg / threshold dithering for Turkish text on printers that ignore `ESC t`.
- Added sealed `PrintlyException` hierarchy with cross-platform `PrintlyErrorCode`, `BluetoothAdapterState` stream, per-device `ConnectionState` streams, and SwiftPM + CocoaPods support.
