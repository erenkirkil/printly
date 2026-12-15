## 1.0.0 — 2026-12-15

### Breaking Changes

- **`Printly.instance.newJob()` and `PrintJob.create()` are now synchronous.**
  Both return `PrintJob` directly instead of `Future<PrintJob>`. ESC/POS
  command framing now runs through printly's built-in pure-Dart encoder with no
  bundled `capabilities.json` asset read at runtime; remove `await` at all
  call sites.
- **Removed the deprecated last-device persistence and auto-reconnect APIs.**
  `loadLastConnectedDevice()`, `lastConnectedDevice`,
  `forgetLastConnectedDevice()`, `reconnectLastDevice()`,
  `enableAutoReconnect()`, and `isAutoReconnectEnabled` (deprecated since
  `0.3.0`) have been removed from `Printly`. Persist printer records in
  application-owned storage via `PrintlyDevice.toJson()` and
  `PrintlyDevice.fromJson()`, and listen to `adapterState` for opt-in
  reconnect on `BluetoothAdapterState.poweredOn`.
- **Canonical ESC/POS wire-format simplifications.** `PrintJob` now emits:
  1. `FS .` (`0x1C 0x2E`, cancel Kanji mode) **once per job** in the reset
     header (`0x1B 0x40 0x1C 0x2E`) rather than on every style transition,
     keeping single-byte Turkish glyph protection on GBK-capable firmware at a
     constant 2-byte cost.
  2. **No `ESC $ 0 0` (`0x1B 0x24 0x00 0x00`) prefix** before `text()` lines.
     Callers mixing `PrintJob.raw()` with `PrintJob.text()` must end inline raw
     printable bytes with `LF` (`0x0A`) so the print head starts at column 0.
  3. **Cached `ESC t n` (`0x1B 0x74 n`) code-page selection.** The active code
     page is tracked per job (`null` after `ESC @`) and emitted only when a
     non-null charset page changes (for example, `13 → 0 → 13` across
     `divider()`, zero extra `ESC t` bytes across consecutive lines sharing a
     charset, and untouched cache state across `PrintlyCharset.utf8` lines).
- **Removed `PrintlyPlatform.getAndroidSdkInt()` and unreachable
  `PrintlyPermissionStatus.limited` / `.provisional` enum values.** With
  `permission_handler` gone, the API-level permission split lives natively on
  Android (`getAndroidSdkInt()` had zero callers in `printly` or `example`) and
  neither Android nor CoreBluetooth ever produces `limited` or `provisional`
  statuses. Any `switch` over `PrintlyPermissionStatus` should remove those two
  cases.

### Changed

- **Pure-Dart ESC/POS encoder (`EscPosEncoder`).** `PrintJob` now frames reset,
  modal style diffs (`ESC a`, `ESC E`, `ESC -`, `GS !`), cached `ESC t`
  selection, line feeds (`ESC d`), full/partial cuts (`GS V`), all 7 1-D
  barcode symbologies (`GS k` Functions A and B with strict CODABAR framing and
  CODE128 selector validation), and `GS ( k` QR symbols directly in pure Dart.
  Fixes two-byte little-endian QR store lengths (`pL`, `pH`) for payloads above
  252 bytes (up to the 2,953-byte QR byte-mode ceiling) and enforces
  release-build `RangeError` operand checks.
- **Native Bluetooth permissions & pure-Dart reactive streams.**
  `checkPermissions()`, `requestPermissions()`, and `openAppSettings()` now run
  natively on Android (`ActivityCompat` + API 31 split + config-change-safe
  request coalescing and first-install vs permanent-denial tracking) and iOS
  (`CBCentralManager.authorization` + shared `CentralController` prompt +
  `UIApplication.openSettingsURLString`). iOS consumers no longer need the
  `PERMISSION_BLUETOOTH=1` `Podfile` macro, `printly` now builds with 100%
  Swift Package Manager dependencies on iOS, and `PrintlyPlatform` exposes
  `checkPermissions()`, `requestPermissions()`, and `openAppSettings()` for
  consumer test fakes. Internal Bluetooth stream subjects now use pure
  `dart:async`.

### Removed

- **All third-party runtime dependencies (`esc_pos_utils_plus`,
  `shared_preferences`, `permission_handler`, and `rxdart`).** Eliminates 31
  direct and transitive packages (including `image`, `archive`, `html`,
  `csslib`, `petitparser`, `xml`, `posix`, `shared_preferences_*`, and
  `permission_handler_*`) along with the unused 66 KB bundled
  `capabilities.json` asset, leaving only `flutter` and Flutter's official
  `plugin_platform_interface`.

## 0.5.0 — 2026-12-14

### Added

- **Network (Ethernet/Wi-Fi) printing over TCP.** `PrintlyDevice.network(host:,
  port:)` devices now connect, print and disconnect over a plain Dart socket
  (raw ESC/POS, default port 9100) — no native code, no wire-protocol change.
  Connect/print/disconnect and the per-device `ConnectionState`,
  `activeDeviceStream` and `transportOf` streams behave the same as Bluetooth.
  "Connected" means the socket is open (TCP has no readiness signal the way
  BLE service discovery does). `ConnectionType.network` no longer rejects with
  `network_not_supported`; that code remains in the vocabulary for backward
  compatibility but is never thrown. Android apps must declare
  `android.permission.INTERNET` themselves — the plugin does not declare it,
  so Bluetooth-only apps do not inherit it — and iOS apps should add
  `NSLocalNetworkUsageDescription`. Verified end to end through `printly` on a
  Custom TK180 over Ethernet (Android connect, LAN discovery, Turkish raster
  and notched-ticket printing; iOS connect, LAN discovery, and Local Network
  permission denial handling).

- **LAN thermal printer discovery (`discoverNetworkPrinters`).** Sweeps the
  local RFC 1918 IPv4 `/24` subnet (or a caller-supplied `subnet` / `hosts`
  list) on TCP port 9100 (`kDefaultNetworkPort`) with a bounded concurrent
  worker pool (`kDefaultNetworkDiscoveryConcurrency = 48`,
  `kDefaultNetworkProbeTimeout = 200 ms`, ~1.2 s for a full 254-host `/24`).
  Probes use a **zero-write TCP handshake** (`Socket.connect` followed
  immediately by `Socket.destroy()`) so non-ESC/POS office printers on port
  9100 never print probe bytes as garbage pages and printers that reject
  unknown commands never print `COMMAND ERROR`. Already-connected network
  printers held by the same `Printly` instance are included without opening a
  second TCP connection, protecting single-socket embedded Ethernet stacks
  (`lwIP` / W5500). A sweep the OS refuses to run (`EACCES` / `EPERM`, e.g. a
  missing Android `INTERNET` permission, or nearly every probe failing with
  `EHOSTUNREACH`, which is how iOS reports denied Local Network access) throws
  `PrintlyScanException` with `PrintlyErrorCode.permissionDenied` rather than
  reporting "no printers". Network connect failures now carry the OS error
  message and errno.

### Fixed

- **`PrintlyScanSession` stop and failed-start state hygiene.** Calling
  `session.stop()` while a second session kept the shared native scan running
  left the stopped session's `isScanning` snapshot stuck at `true`; it now
  resets to `false` on release. A `session.start()` that fails at the platform
  layer (adapter off, permission denied) now rolls back its subscription and
  registry entry so surviving sessions still auto-stop the native scan when
  they finish.
- **`ScanController` `stopScan()` race during initial `startScan()`.** Stopping
  a scan while its initial platform `startScan` call was still in flight could
  leave an orphaned native scan and timeout timer running; the post-start guard
  now stops the native scan immediately, matching the `classicFirst` fallback
  path.
- **`BluetoothManager.stream` late-subscriber replay and lazy initialisation.**
  Reading `adapterState` without listening no longer activates the native event
  channel (preventing premature iOS Bluetooth permission prompts), while late
  subscribers now receive the most recently observed `BluetoothAdapterState`
  immediately.
- **Typed exception mapping parity across Bluetooth `connect()` and helper
  channels.** `ConnectionController` now resolves `permission_denied` and
  unsupported-transport connection events to `PrintlyPermissionException` and
  `PrintlyUnsupportedException` (matching the documented `try / on` contract in
  the README and `MethodChannelPrintly`), and Android's missing
  `BLUETOOTH_CONNECT` check now emits `permission_denied` instead of an
  unmapped string. `getPlatformVersion()`, `getAndroidSdkInt()`, and
  `openBluetoothSettings()` now wrap `PlatformException`s in
  `PrintlyException`, and Android mid-scan BLE errors emit `start_scan_failed`
  (`PrintlyErrorCode.scanFailed`).
- **Android Classic RFCOMM concurrent write guard.** Overlapping writes on the
  same Classic session now reject immediately with `PrintlyErrorCode.writeBusy`
  (without tearing down the active RFCOMM link) instead of queueing behind an
  in-flight job with a premature 10-second watchdog.
- **iOS CoreBluetooth adapter-off / reset reconciliation.** Toggling Bluetooth
  off or resetting the radio mid-scan or while connected on iOS now clears the
  native scan flag, surfaces `bluetooth_not_powered_on` on `scanErrorsStream`,
  and transitions open BLE entries to `disconnected` (matching Android).
- **Network validation & Android hint precision.** `discoverNetworkPrinters`
  now validates a malformed `subnet` synchronously (`FormatException`), and
  Android TCP connect failures only append the
  `declare android.permission.INTERNET` hint on `EACCES`/`EPERM` (or missing
  `OSError`), not on ordinary `ECONNREFUSED` / `EHOSTUNREACH` network errors.
- **Flutter 3.50 compatibility.** Removed `package:flutter/material.dart` from
  package widget tests, suppressed the Flutter 3.50 `material.dart` deprecation
  notice in the example app while maintaining the Flutter 3.44.0 package floor,
  and bumped the example Android build to Gradle 9.5.0 / AGP 9.3.1 / Kotlin
  2.4.20.

## 0.4.0 — 2026-10-11

### Added

- `isLocationRequired()` reports whether Bluetooth scanning on this device
  needs the location *permission* — `true` on Android below API 31, `false`
  from API 31 up and on iOS. The native side already knew this (it is the
  same `SDK_INT < S` check that decides which permissions printly requests)
  but never exposed it, so an application that had to show a permission
  rationale before asking for `ACCESS_FINE_LOCATION` re-derived the API-level
  threshold itself, usually by adding a device-info dependency. That put the
  same truth in two places, free to drift the moment printly moved its own
  threshold. The threshold now stays inside the package.

  It answers a different question from `isLocationServiceEnabled()`, which
  reports whether the location *service* is currently blocking a scan: on a
  pre-31 device with the permission granted and the service switched off,
  `isLocationRequired()` is `true` and `isLocationServiceEnabled()` is
  `false`. Custom platform implementations get a default that throws
  `UnimplementedError`, so nothing breaks until they choose to override it.

- `PrintlyPlatform` is now exported from `package:printly/printly.dart`. It
  was always designed to be faked — it extends `PlatformInterface` with the
  usual token guard, and printly's own tests install fakes through it — but
  it was never reachable from the barrel, so an app could not test its own
  logic against a fake printer. The two workarounds left in the field were
  both bad: importing `package:printly/src/…` trips the
  `implementation_imports` lint and couples the app to internals, while
  stubbing the raw `MethodChannel('printly')` hard-codes channel names and
  wire codes into the app's tests — and those stubs do not break when the
  wire changes, they silently start measuring the wrong thing.
  Extend `PrintlyPlatform` (do not implement it) so future additions stay
  non-breaking, as the class doc says.

### Changed

- **Minimum Flutter is now 3.44.0 (Dart 3.12.0); was 3.35.3.** The Android
  module migrated to built-in Kotlin: it no longer applies the Kotlin Gradle
  Plugin (`kotlin-android`) and leaves compiling Kotlin to the Android Gradle
  Plugin. Flutter 3.47 warns about every plugin that still applies KGP —
  printly was on that list — and a future Flutter will fail the build
  outright; a plugin that applies KGP also blocks its host app from turning
  on `android.builtInKotlin=true`. Flutter 3.44 is the first release that
  builds such a plugin, so the floor moves with it; projects on an older
  Flutter keep resolving 0.3.0. No change is needed in the host app: the
  plugin was built and verified in an app on AGP 9 with
  `android.builtInKotlin=true`, an AGP 9 app that still applies KGP itself
  with `builtInKotlin=false`, and an AGP 8 app.

- **Minimum iOS is now 15.0; was 13.0** (`printly.podspec` and
  `Package.swift`). Current Xcode no longer accepts a deployment target
  below 15.0, so an app built with it already targets 15.0 or higher and
  nothing changes in practice; an app still targeting iOS 13 or 14 must
  raise its own deployment target to resolve this version.

- The Android module now compiles against Java 17 and Kotlin `jvmTarget`
  17 (was 11). Building the plugin therefore needs a JDK 17 or newer
  toolchain. Every Flutter release this package supports already requires
  JDK 17 for Android builds, so in practice nothing changes, but a project
  pinned to an older JDK will see a Gradle toolchain error rather than
  anything printly-specific, so it is called out here. `compileSdk` (36) and
  `minSdk` (24) are unchanged. The example app moved to AGP 9.1 / Gradle 9.3
  and drops the `android.enableJetifier` flag: nothing in the dependency
  graph pulls a pre-AndroidX support-library artifact any more, so the
  rewrite step was doing nothing but slowing builds down.

### Fixed

- `ios/printly.podspec` now carries the same version as `pubspec.yaml`. It
  was left at `0.2.0` when 0.3.0 shipped, so CocoaPods reported the wrong
  version to consumers and — more importantly — had no signal that the
  plugin had changed at all: a `Podfile.lock` `SPEC CHECKSUMS` entry hashes
  the podspec file, not the sources it points at. 0.3.0 still compiled
  correctly on iOS only because the Swift file *set* happened to be
  unchanged; a release that adds or removes a source file would have left
  consumers building a stale file list with no error. A test
  (`test/packaging_version_test.dart`) now compares the two manifests, and
  the release checklist bumps the podspec alongside the pubspec.

## 0.3.0 — 2026-08-07

### Breaking

- `startScan()` now excludes nameless BLE advertisements by default.
  Measured in the field, 135 of 141 records in one office scan were
  nameless privacy-rotated phones, wearables and beacons that no consumer
  can present as a printer choice; they are now filtered natively, before
  ever crossing the platform channel. Pass `includeUnnamed: true`
  (available on `startScan()` and `PrintlyScanSession.start()`) to see
  everything, e.g. in diagnostic UIs. Nameless **Classic** sightings are
  never filtered (Android inquiry can deliver the name in a later
  follow-up broadcast), and neither are nameless re-sightings of devices
  already on the list (RSSI refreshes from frames that omit the local
  name). `PrintlyPlatform.startScan()` gains a `bool includeUnnamed`
  parameter — custom platform implementations must add it to their
  override.

### Added

- Connecting by a known address without any scan is now documented in the
  README — the public `PrintlyDevice` constructor has always allowed it
  (Android; on iOS the address is a per-phone CoreBluetooth UUID that must
  come from a previous scan).

### Deprecated

- The last-device persistence cluster — `loadLastConnectedDevice()`,
  `lastConnectedDevice`, `forgetLastConnectedDevice()`,
  `reconnectLastDevice()`, `enableAutoReconnect()`,
  `isAutoReconnectEnabled` — is deprecated and will be removed in v1.0.0
  together with the `shared_preferences` dependency. Persisting the printer
  is an app concern: store the address and transport with your own storage
  and reconstruct the device via the public `PrintlyDevice` constructor —
  see the README section "Connecting without scanning (known address)".

### Changed

- `devicesStream` no longer re-emits the full list when only RSSI values
  moved. In a 140-device environment every re-advertisement re-emitted
  4×/second and consumers ended up diffing the list themselves just to
  silence state churn. Identity, name, bonding, `seenInScan` and transport
  changes still emit; `ScanController.currentDevices` now reads the live
  dedup map, so the freshest RSSI is always available synchronously.

### Fixed

- `devicesStream` no longer keeps emitting after `stopScan()` has completed.
  Android's `BluetoothLeScanner.stopScan()` is asynchronous, so results
  buffered on the event channel kept landing after `isScanning` had already
  reported `false` — silently growing the "final" list a consumer had just
  rendered (measured in the field: 115 → 141 entries after "scan finished").
  Results arriving while the stop is still in flight, and during the
  `classicFirst` round transition, are still accepted; only results after
  the scan has genuinely ended are dropped.

## 0.2.0 — 2026-08-06

Merges Classic/BLE sightings of one printer into a single `PrintlyDevice`
with transport selection moved to `connect()`, adds QR/barcode Unicode
sanitization and the `TurkishCodePage.toLatin1()` helper, splits adapter
state from permission state, and fixes an Android BLE GATT discovery race.

### Breaking

- **Android:** `adapterState` no longer reports `unauthorized` when runtime
  permissions are missing — it reports the actual radio state (or `unknown`
  where the OS refuses to reveal it). The old behaviour froze the stream at
  `unauthorized` until process restart because Android never re-broadcasts
  on permission changes. Migration: gate UI on
  `Printly.instance.checkPermissions()` for permission state;
  `BluetoothAdapterState.unauthorized` still occurs on iOS.
- `PrintlyDevice` now models one physical radio per record: the `type`
  field is replaced by `availableTransports` (a dual-mode printer that
  advertises both Classic and BLE appears **once**), `dedupKey` is the bare
  address, and equality is address-only. Transport selection moved to
  `connect()`. Persisted last-device entries from 0.1.x are migrated
  automatically. Migration: replace `device.type` reads with
  `device.availableTransports`. `availableTransports` is validated with a
  runtime assert (non-empty), which `const` evaluation cannot satisfy — any
  0.1.x `const PrintlyDevice(...)` call site no longer compiles and must
  drop the `const`.
- `kDefaultScanTimeout` drops from 30 s to 10 s, and `startScan()`'s default
  transport set is now platform-aware instead of always `{classic, ble}` —
  iOS defaults to `{ble}` (it has no public Classic API). Pass an explicit
  `timeout`/`types` (or set `Printly.instance.defaultScanTimeout`) to keep
  the previous behaviour.
- `connect()` now selects the transport (explicit `transport:` parameter to
  override) instead of the interim `device.availableTransports.first`. The
  default preference is platform-specific: Android prefers Classic for a
  dual-mode radio (the field-proven RFCOMM path), iOS always uses BLE
  (Classic requires MFi certification, out of scope — a Classic-only device
  now rejects with `PrintlyUnsupportedException(classicRequiresMfi)` instead
  of attempting a doomed connect). Switching an already-connected device to a
  different transport on the same address requires passing an explicit,
  different `transport:` — `connect()` with no transport, or the same one,
  while already connected remains a no-op. `PrintlyPlatform.connect()` /
  `disconnect()` / `write()` (the interface custom platform implementations
  extend) gain a `required ConnectionType transport` parameter; the native
  side keys sessions by `type:address`, so the three calls for one session
  must always pass the same value — `ConnectionController.transportOf()`
  is the retained per-device source of truth.

### Added

- `Printly.instance.isLocationServiceEnabled()` — whether the OS location
  service currently gates Bluetooth scanning on this device. Always `true`
  on iOS and on Android API 31+ (printly declares `BLUETOOTH_SCAN` with
  `neverForLocation`, which removes the dependency).
- `Printly.instance.openLocationSettings()` — opens the system location
  settings page (Android only; a no-op returning `false` on iOS).
- `TurkishCodePage.toLatin1()` — public sanitization helper that makes any
  string Latin-1 safe, transliterating Turkish letters and typographic
  punctuation to readable ASCII.
- `PrintJob.qr()` now accepts `unmappable: PrintlyUnmappable` (default
  `throwError`, unchanged) and `replacement`, so field input containing
  `₺`, smart quotes or em dashes can print a sanitized QR instead of
  throwing.
- `PrintJob.barcode()` gains the same `unmappable` policy for CODE128 and
  CODE39 (symbology-aware: numeric symbologies still validate strictly,
  CODE39 folds lowercase and defaults its replacement to `-`).
- `Printly.checkPermissions()` — reads the current permission status
  without ever prompting, evaluating exactly the same permission set as
  `requestPermissions()` so consumers no longer duplicate the API-level
  mapping.
- `PrintlyDevice.seenInScan` — distinguishes a bonded seed from an actual
  scan sighting (`false` may not currently be in range).
- `PrintlyDevice.hasName` — whether `name` is present and non-blank.
- `Printly.startScan()`/`ScanController.startScan()` gain `includeBonded`
  (default `true`) — set `false` to exclude Classic bonded-cache seeds from
  `devicesStream` until they are actually confirmed by an inquiry result.
- `Printly.defaultScanTimeout` — mutable app-wide default applied to
  `startScan()` calls that pass no explicit `timeout`, instead of every call
  site repeating a custom `Duration`.
- `startScan()` now picks a platform-appropriate default transport set when
  `types` is omitted (`{classic, ble}` on Android, `{ble}` on iOS) instead
  of always requesting Classic — see `ScanController.defaultScanTypesForPlatform`.
- `Printly.transportOf()` / `ConnectionController.transportOf()` — the
  `ConnectionType` `connect()` chose (or was explicitly told to use) for a
  device: the active link's transport, or the last one used once
  disconnected, or `null` if the device has never been attempted this
  session.
- `Printly.newScanSession()` / `PrintlyScanSession` — a screen-scoped scan
  handle whose `devices`/`isScanning` streams are seeded empty/`false` and
  never replay a previous screen's state, unlike the process-lifetime
  `devicesStream`/`isScanningStream`. Encodes three field bugs traced to
  that replay landing in a fresh screen: a stale `isScanning: false`
  clobbering optimistic "scanning…" UI, a replay misread as "scan finished,
  nothing found" triggering a phantom BLE fallback, and a two-minute-old
  42-device list rendering before the new scan started (a tap on it ended in
  a connect timeout). `stop()` is ref-counted across concurrently active
  sessions — the native scan only stops once the last one lets go.
- `ScanStrategy` / `Printly.startScan()`'s new `strategy` parameter (default
  `ScanStrategy.parallel`, current behaviour unchanged) — pass
  `ScanStrategy.classicFirst` to scan Bluetooth Classic first on Android and
  fall back to a single BLE round only when nothing named answered, instead
  of requesting both transports at once. Encodes a field-observed pattern: a
  Classic inquiry saturates the radio, so scanning it alone first (then BLE
  only if needed) surfaces printers a parallel scan can miss under
  contention. No-op two-round loop — there is never a third round. On iOS it
  degrades silently to a single BLE round.
- `Printly.requestEnableBluetooth()` — asks the user to turn Bluetooth on
  without leaving the app. On Android this shows the system
  `ACTION_REQUEST_ENABLE` dialog over the current activity (rejects with
  `PrintlyPermissionException` on API 31+ when `BLUETOOTH_CONNECT` has not
  been granted). On iOS there is no programmatic toggle, so it creates a
  short-lived `CBCentralManager` with `CBCentralManagerOptionShowPowerAlertKey`
  — Apple's only sanctioned "turn it on" prompt, whose own "Settings" button
  legitimately deep-links to the system Bluetooth pane (something
  `openBluetoothSettings()` cannot do). Returns whether the request was
  **shown**, not whether the radio ended up on — watch `adapterState` for
  the actual outcome.
- `PrintlyDevice.mergeWith` and `PrintlyDevice.fromWireMap` — public merge/decode
  helpers backing the unified device model.

### Fixed

- **Android below API 31:** starting a scan while the location *service* is
  off — even with the location *permission* granted — used to return no
  results and no error, so the scan looked like an empty room. `startScan()`
  now rejects immediately with
  `PrintlyScanException(PrintlyErrorCode.locationServicesDisabled)`.
- **A disconnect that lands mid-connect now explains itself** — the bare wire
  reason (`disconnected`) was accurate but actionless for a genuinely
  ambiguous failure: the radio links up and the peer closes it cleanly.
  `PrintlyErrorCode.disconnected` now names the plausible causes (printer
  already connected elsewhere, out of range, or refusing that transport) and
  points at `connect(transport:)`.
- **Blank advertised names no longer clobber a known name during merge** — a
  whitespace-only BLE advertisement (real hardware behavior) must not flip
  `hasName` to `false` and trigger UI fallback to "(unnamed)" or a spurious
  classicFirst BLE fallback round.

- **Android BLE:** `requestMtu()` and `discoverServices()` were issued
  back-to-back, racing on the single-operation GATT queue; on some stacks
  (observed on Android 11) discovery was silently dropped and every BLE
  connect died on the 10 s timeout. Discovery is now chained after the MTU
  exchange settles, with a 1.5 s fallback so a missing `onMtuChanged` can
  never wedge the connect. Callers passing very short custom connect
  timeouts should note the MTU exchange may now occupy up to the first
  1.5 s of the budget.
- `PrintJob.barcode()` now throws `ArgumentError` for CODE128 payloads
  containing non-encodable characters, as its documentation always
  promised — previously such payloads silently printed a corrupt symbol.

## 0.1.0 — 2026-07-31

First release. Bluetooth thermal printing for Flutter, written from scratch in
Kotlin, Swift and Dart, with Turkish text that works even on printers that
cannot be told about code pages.

### Bluetooth

- Classic (SPP) and BLE in one plugin — Classic on Android, BLE on both
  platforms. Network transport is not implemented and is not advertised.
- `BluetoothAdapterState` as a six-value enum stream, not a bool.
- Scanning with de-duplication by transport + address, 250 ms emission
  coalescing, timeouts, and a separate error stream for mid-scan failures.
- Per-device `ConnectionState` streams plus `activeDeviceStream`. `connected`
  means *ready to print* — services discovered and a writable characteristic
  resolved — not merely linked.
- Runtime permissions (Android 12+ and legacy, iOS) behind
  `PrintlyPermissionStatus`, with no third-party permission type in the API.
- Last-device persistence and opt-in auto-reconnect.

### Printing

- Fluent `PrintJob` builder: text, feed, cut, divider, raw bytes, seven barcode
  symbologies, and QR with automatic module sizing from payload length, error
  level and paper width.
- Turkish through code pages: CP857 primary, Windows-1254 and ISO-8859-9
  fallbacks, byte tables derived from the Unicode Consortium mappings and
  cross-checked against CPython and libiconv.
- 58 mm and 80 mm paper, with characters-per-line and dot width derived from
  the setting rather than hardcoded at call sites.

### Raster — Turkish on any printer

- `PrintlyRaster.text()` draws glyphs with the platform's own text engine and
  sends dots, so the printer's character set stops mattering. Some printers
  ignore `ESC t` outright; on those this is the only way to print `ğ` or `İ`.
- `PrintlyRaster.image()` decodes PNG/JPEG/WebP and fits it to the paper.
- `PrintlyRaster.widgetKey()` captures a mounted `RepaintBoundary`.
- `PrintlyBitmap` is immutable, so a logo rendered once is free to reuse; it
  also keeps `PrintJob.bitmap()` synchronous and chainable.
- Floyd-Steinberg or plain threshold dithering, emitted as `GS v 0` bands.

### Errors

- Sealed `PrintlyException` hierarchy over a `PrintlyErrorCode` vocabulary
  shared byte-for-byte between Dart, Kotlin and Swift. A raw `PlatformException`
  never reaches your code and there is nothing to string-match.

### Platform

- Android: minSdk 24, 16 KB page-size compatible (pure Kotlin, no `.so`).
- iOS: 13.0+, shipped for both CocoaPods and Swift Package Manager.
- Flutter `>=3.35.3` — the first release bundling the Dart 3.9.2 this package
  requires. 3.35.0 through 3.35.2 ship Dart 3.9.0 and were previously claimed
  in error, which would have met anyone on them with a resolution failure
  rather than a clear "unsupported". CI now builds against both this floor and
  current stable, which is how the mismatch surfaced.

### Known limits

- Verified on one printer (Cashino PTP-II). Broader support is the goal, not a
  claim.
- Ink coverage is a hardware limit: a broad solid-black area can draw more
  current than a cheap 5 V head sustains and the printer may cut out with no
  catchable error. printly reports size and coverage but does not block.
- Bluetooth Classic gives a whole job a single 10-second write budget on
  Android; a very long raster receipt can exceed it.

---

## Development log

The sections below record how the package was built, sprint by sprint. They
are kept for provenance — every entry above is already covered by one of them.

### Sprint 6 — Raster pipeline (2026-07-31)

Turkish text no longer depends on the printer's character set.

#### Added

- **`PrintlyRaster`** — renders to printable dots:
  - `text()` shapes a string with the platform text engine (wrapping,
    alignment, weight) — the path that makes Turkish work on printers that
    ignore `ESC t`.
  - `image()` decodes PNG/JPEG/WebP and fits it to the paper. `width` is a
    ceiling, not a stretch: a narrow image keeps its size and the printer
    centres it rather than being upscaled into a blur.
  - `repaintBoundary()` / `widgetKey()` capture a mounted, painted
    `RepaintBoundary`. A widget is not accepted directly because Flutter
    offers no supported way to render a detached tree — an API that took one
    would be promising what it cannot do. `Offstage` and zero-opacity
    subtrees are rejected with an explanation instead of an engine assert.
- **`PrintlyBitmap`** — an immutable one-bit image, and the seam between the
  asynchronous rendering half and the synchronous command half. Rendering a
  logo once and stamping it onto every receipt costs nothing after the first.
  `toRgba()` expands it back to pixels so a preview can show exactly what the
  head will burn.
- **`PrintlyDithering`** — Floyd-Steinberg (a two-row error buffer rather than
  a full plane: 1.5 KB instead of 1.5 MB for a receipt) or a plain threshold.
  Two values, not three: a `none` mode would be byte-identical to `threshold`.
- **`PrintJob.bitmap()`** appends a rendered bitmap synchronously, so it still
  chains. Alignment goes through the generator's style cache — emitted as raw
  bytes it would leave the cache stale and the next `text()` would print
  misaligned. `textRaster()`, `image()` and `widget()` are awaitable sugar over
  it, typed so a mistaken cascade is a compile error rather than a scrambled
  receipt.
- **`PrintConfig.rasterBandHeight`** (default 64 rows). Tall images are split
  into `GS v 0` bands, each about 3 KB at 58 mm, staying under 256 rows so the
  command's high height byte is always zero — firmware that ignores that byte
  is a known hazard.

#### Notes

- The wrapped library's own raster path is not used. For any width that is not
  already a multiple of 8 it replaces the pixel data with a zero-filled
  fixed-length list and then calls `insertAll` on it, so it throws before it
  can print — and derives its header from the unaligned width regardless.
  printly emits `GS v 0` itself and rounds widths **down** to a multiple of 8,
  because rounding up would overflow the head and make the printer wrap.
- Transparent pixels composite to white, not black. `dart:ui` returns
  premultiplied alpha, so reading the colour channels of a transparent canvas
  naively yields black — and a receipt-sized black bitmap would burn a roll.
- Text uses a lighter cutoff (176) than images (128). A font rasteriser
  antialiases, and at the neutral cutoff only the one-dot core of each stroke
  burns; thermal heads render isolated dots weakly, so ordinary weights came
  out washed out while bold looked fine. Measured on paper.
- Verified end to end on a Cashino PTP-II — the printer that ignores `ESC t`
  and so could not print Turkish at all before this.

### Sprint 5 — iOS Bluetooth print & platform readiness (2026-07-02)

#### Added

- **iOS ESC/POS printing over BLE.** `print()`/`write()` now works on iOS:
  after the link comes up, printly discovers services, resolves the write
  characteristic (same preference order as Android: `FF02`,
  `49535343-8841-…`, `FFE1`, then any writable), and streams the job in
  single-ATT-packet chunks bounded by a 5 s per-chunk watchdog. The
  `connected` state now means *ready-to-print* on iOS exactly as it does on
  Android — it is emitted only after the write characteristic is resolved,
  and the connect timeout covers service discovery too. Error vocabulary is
  byte-identical with Android (`not_connected`, `not_ready`, `write_busy`,
  `write_timeout`, `write_failed`).
- **Swift Package Manager support.** iOS sources moved to the SPM layout
  (`ios/printly/Sources/printly/`) with a `Package.swift`; Flutter 3.44+
  resolves the plugin via SPM automatically. The `.podspec` still points at
  the same sources, so CocoaPods apps are unaffected.
- **Android 16 KB page-size compatibility** documented: the Android side is
  pure Kotlin with no bundled native binaries, so the plugin is 16 KB
  compatible as-is; README explains what consumers need to check.

#### Changed

- Network (Ethernet/WiFi) printing moved out of the `v0.1.0` scope to a
  post-v1 release; the raster pipeline moved to Sprint 6 (still pre-v1).
  `PrintlyDevice.network(...)` and `ConnectionType.network` remain in the
  API and keep rejecting with `network_not_supported`.

### Hardening & deep-review fixes (2026-07-02)

A six-dimension adversarially-verified code review (69 findings) was applied
across all three layers, verified end-to-end (`flutter analyze` clean,
151 tests, Android APK + iOS build green).

#### Fixed

- **Persistence:** the last-connected device is now persisted on every
  successful `connect()` (previously only after a store-touching API call),
  and a persisted auto-reconnect flag re-arms its adapter listener on the
  next launch — both "remember my printer" features actually work now.
- **Dart races:** `stopScan(); startScan();` (the natural rescan gesture) is
  queued instead of silently swallowed; a stale `disconnected` event from a
  torn-down link no longer rejects a fresh `connect()` to the same device.
- **QR:** payloads over 252 bytes emitted a corrupt `GS ( k` store command
  (the wrapped library hardcodes `pH=0`); printly now emits the QR function
  sequence itself with correct two-byte length math. Payloads beyond the QR
  byte-mode maximum (2953) throw `ArgumentError`.
- **Barcodes:** literal `{` in CODE128 payloads is escaped (`{{`) and
  caller-supplied `{A`/`{B`/`{C` selectors are honoured; module width is
  clamped to the spec range 2–6 and emitted on every barcode so one
  barcode's width never leaks into the next.
- **Failed-future caching:** a failed `CapabilityProfile.load()` or
  `LastDeviceStore.open()` no longer bricks `newJob()`/persistence for the
  rest of the session — failures are evicted and retried.
- **Android:** scanning with Bluetooth off now rejects with
  `bluetooth_not_powered_on` (was a silent, empty 30 s scan); GATT callbacks
  are main-thread-confined (removes watchdog/retry data races); a
  `connectGatt` early-failure race that could leak a GATT client slot is
  closed and a `null` return fails fast; user-initiated disconnects no
  longer terminate in `error`; `connect()` during teardown rejects with
  `disconnect_in_progress` instead of re-emitting a false `connected`;
  Classic `write()` is gated on connection state (its watchdog could kill
  an in-flight connect); Classic connect-timeout reason aligned to
  `connect_timeout`; `write_timeout`/`disconnected` now reach Dart as their
  own error codes.
- **iOS:** the first `startScan()`/`connect()` after launch no longer fails
  deterministically (`CBCentralManager` operations queue until the first
  `didUpdateState`); connect-timeout work items are cancelled on terminal
  states (a stale timeout could abort a later attempt to the same
  peripheral); duplicate `connect()` re-emits the effective state so a
  hot-restarted Dart side rehydrates (Android parity); `disconnect()`
  during a pending connect reaps synchronously and established links get a
  4 s fallback reaper; `detachFromEngine` implemented (native resources no
  longer outlive the engine); the private `App-Prefs:` URL scheme removed
  (App Store 2.5.1 risk — app settings page is opened instead);
  `.unauthorized` surfaces as `permission_denied` (was a misleading
  `bluetooth_not_powered_on`).

#### Added

- **Typed error model:** sealed `PrintlyException` hierarchy
  (`PrintlyScanException`, `PrintlyConnectionException` with a
  `TimeoutException`-compatible timeout subtype, `PrintlyWriteException`,
  `PrintlyPermissionException`, `PrintlyUnsupportedException`) carrying a
  cross-platform `PrintlyErrorCode`; `PlatformException`s are mapped at the
  method channel, so consumers switch on codes instead of parsing strings.
- `PrintlyPermissionStatus` — printly's own enum; `permission_handler`'s
  `PermissionStatus` no longer leaks into (or is re-exported from) the
  public API.
- `Printly.scanErrorsStream` — mid-scan native failures (Bluetooth toggled
  off, scan-failed callbacks) are surfaced instead of looking like a normal
  timeout stop.
- **CP437 table** for `PrintlyCharset.latin`: é ü ç ö £ ° and the rest of
  the CP437 repertoire now print instead of `?` (only ğ Ğ ı İ ş Ş remain
  unrepresentable on that page).
- **Android BLE MTU negotiation** (`requestMtu(517)`, chunking at MTU−3,
  `WRITE_TYPE_NO_RESPONSE` preferred when supported) — the throughput
  prerequisite for the upcoming raster sprint.
- Wire-protocol strings single-sourced per platform (`WireProtocol` in
  Dart, `WireCodes` in Kotlin and Swift) — channel/method/key/error strings
  can no longer drift silently at individual call sites.
- iOS `PERMISSION_BLUETOOTH=1` Podfile requirement documented in the README
  and applied to the example app (without it `requestPermissions()` always
  reported `permanentlyDenied` on iOS).
- Exhaustive code-page table tests (every defined byte of CP437/CP857/
  Windows-1254/ISO-8859-9 round-trips), a golden receipt byte-stream test
  pinning the wire format against dependency upgrades, GS `!` size-operand
  and style-reset tests, facade persistence/auto-reconnect regression
  tests, and typed-error mapping tests. 151 tests total.

#### Changed

- `Printly.connect()` fails fast with `PrintlyUnsupportedException` for
  `ConnectionType.network` devices until the network transport lands.
- `requestPermissions()` returns `PrintlyPermissionStatus`.
- The speculative `wireCode`/`fromWireCode` API was removed from the nine
  print-layer enums (nothing crosses the wire there; the connection/adapter
  enums keep theirs).
- Unused `image`, `mockito`, and `build_runner` dependencies removed; the
  Flutter lower bound corrected to `>=3.35.0` to match `sdk: ^3.9.2`.
- LICENSE set to MIT. CI now compiles both native layers (example APK +
  iOS build), runs the example tests, and the publish dry-run gate is no
  longer advisory (`continue-on-error` removed).
- `QrSizing` exported alongside `TurkishCodePage` as stable utilities.
- Docs honesty pass: pubspec/podspec/README no longer advertise
  unimplemented Ethernet/WiFi; `ConnectionState.reconnecting` documented as
  reserved (never emitted today); barcode GS k function A/B docs corrected;
  `raw()` documents its style-cache caveat.

### Sprint 4 — ESC/POS core & Turkish charset

- Print-layer enums (all `Printly`-prefixed to avoid clashes with `dart:ui`/Material): `PrintlyPaperWidth` (58 mm = 384 dots, 80 mm = 576 dots), `PrintlyTextAlign`, `PrintlyTextStyle`, `PrintlyTextSize`, `PrintlyCutMode`, `PrintlyBarcodeType`, `PrintlyCharset`, `PrintlyQrErrorLevel`, `PrintlyHriPosition`.
- `TurkishCodePage.encode()` — a dedicated CP857 (primary) / Windows-1254 / ISO-8859-9 encoder. The byte tables were derived from the Unicode Consortium mappings and cross-checked against the CPython `cp857`/`cp1254` codecs and libiconv; they correct the inaccurate example table in the roadmap (e.g. `ğ`→`0xA7`, `ş`→`0x9F`, `Ş`→`0x9E`). `ESC t` selectors corrected to CP857 = 13 and WPC1254 = 48.
- `PrintConfig` and the fluent `PrintJob` builder (`text`, `feed`, `cut`, `divider`, `raw`, `barcode`, `qr`), layered on `esc_pos_utils_plus` for command framing while overriding only the Turkish text encoding via `textEncoded`.
- 1-D barcodes for 7 symbologies (EAN-13/8, UPC-A, CODE39, CODE128, ITF, CODABAR) with automatic CODE128 `{B` code-set prefixing and HRI controls.
- Smart QR sizing (`QrSizing`): estimates the symbol version from payload length + error level and picks the largest module dot size that fits the paper, with an optional `maxModuleSize` cap.
- `Printly.instance.newJob(...)` and `print(device, job)`, plus a new `write({device, bytes})` platform method.
- Android native write path: RFCOMM `OutputStream` writes for Classic, and GATT service discovery + ack-gated chunked characteristic writes (API 33+ and legacy paths) for BLE. iOS `write` rejects with `unsupported_platform` pending Sprint 6.
- Example app: 58/80 mm paper-width selector and a Turkish test-receipt button (text + QR + barcode).

### Sprint 3 — Device discovery & connection

- Core models: `ConnectionType`, `ConnectionState`, `PrintlyDevice`, and `PrintlyConnectionEvent` with stable integer wire codes shared across Dart/Kotlin/Swift.
- `ScanController` with re-entrancy guards (concurrent `startScan` calls share one native scan), dedup/merge by transport + address, and automatic timeout.
- `ConnectionController` with per-device state streams, `activeDeviceStream`, serialised device switching (disconnect previous → connect new), and failure-reason tracking.
- Persistence via `LastDeviceStore` (SharedPreferences) for the last-connected device and an opt-in auto-reconnect flag.
- Public API on `Printly.instance`: `startScan`, `stopScan`, `devicesStream`, `connect`, `disconnect`, `connectionStateOf`, `activeDeviceStream`, `loadLastConnectedDevice`, `reconnectLastDevice`, `enableAutoReconnect`.
- Android native split into layered files (adapter/scan/connection/util) with modern, non-deprecated APIs: `BluetoothLeScanner`, `BluetoothDevice.TRANSPORT_LE`, API 33+ `getParcelableExtra` overloads. Classic RFCOMM connects run on a dedicated IO thread with socket-close based timeout.
- iOS native split around a shared `CentralController` that owns a single `CBCentralManager`, so the Bluetooth permission prompt only appears once. BLE scan + connect implemented; Classic rejects with `classic_requires_mfi`; network deferred.
- Example app extended with start/stop scan, discovered devices list with per-device connect/disconnect buttons, and active-device banner.

### Sprint 2 — Bluetooth state & permissions

- `BluetoothAdapterState` enum with 6 values and stable integer wire codes.
- Live adapter state stream (`Printly.instance.adapterState`) backed by a broadcast receiver on Android and a lazily instantiated `CBCentralManager` on iOS.
- Cached `currentAdapterState` and synchronous `isBluetoothAvailable` getter via `BluetoothManager`.
- `requestPermissions()` with platform-specific flows (Android 12+ vs 11-, iOS) and aggregated `PermissionStatus` result.
- `openBluetoothSettings()` and `openAppSettings()` helpers.
- Example app rewritten around a Bluetooth playground page.

### Sprint 1 — Foundation & scaffold

- Package scaffold, CI (analyze + test + publish dry-run), and strict lint baseline.
