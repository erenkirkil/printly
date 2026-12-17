# printly

[![pub package](https://img.shields.io/pub/v/printly.svg)](https://pub.dev/packages/printly)
[![CI](https://github.com/erenkirkil/printly/actions/workflows/ci.yml/badge.svg)](https://github.com/erenkirkil/printly/actions/workflows/ci.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Thermal printer SDK for Flutter. Bluetooth Classic + BLE + Ethernet/Wi-Fi,
ESC/POS receipts (text, barcode, QR), Turkish that prints on any printer,
typed errors, and a built-in permission flow — in one self-contained plugin
with no opaque vendor SDKs.

> Verified end to end on real hardware — see
> [Tested hardware](#tested-hardware). Network (Ethernet/Wi-Fi) printing over
> TCP port 9100 is supported as of 0.5.0.

## Why another printer package?

Existing pub.dev options tend to wrap unclear vendor SDKs, go unmaintained,
or leave Bluetooth control to yet another package. printly is written from
scratch (Kotlin + Swift + Dart), owns the whole path from adapter state to
ESC/POS bytes, and treats cross-platform behavioural parity — same errors,
same states, same codes on Android and iOS — as a feature.

## Features

- Bluetooth **Classic (SPP)** and **BLE** scan/connect in a single plugin
- **Network printers** over TCP (raw ESC/POS, typically port 9100) via
  `PrintlyDevice.network(host:, port:)` — pure Dart, no native code
- One `PrintlyDevice` per physical radio — `availableTransports` lists every
  transport it was seen on, and `connect(transport:)` picks which one to use
- Enum-based `BluetoothAdapterState` stream (not a bool), independent from
  runtime permission state (`checkPermissions()`/`requestPermissions()`)
- Per-device `ConnectionState` streams + `activeDeviceStream`
- Typed error model: sealed `PrintlyException` hierarchy with a
  cross-platform `PrintlyErrorCode` vocabulary — no string parsing
- Built-in permission flow (Android 12+ runtime permissions, iOS) plus
  `requestEnableBluetooth()` to prompt the user to turn the radio on
- Fluent, pure-Dart ESC/POS `PrintJob` builder (synchronous `newJob()`, no
  bundled capability-profile JSON): text, feed, cut, divider, 7 barcode
  symbologies, QR with smart module sizing (up to 2,953 bytes), and an opt-in
  `unmappable` policy for sanitizing payloads a QR/barcode symbology can't
  encode
- Turkish character support (CP857 primary, Windows-1254/ISO-8859-9
  fallbacks) with byte tables verified against the Unicode mappings, plus a
  standalone `TurkishCodePage.toLatin1()` sanitizer
- **Raster pipeline** — render text, images or a Flutter widget to dots and
  print them, so Turkish works even on printers that ignore code pages
- Screen-scoped `newScanSession()` handles and a `classicFirst` scan
  strategy alongside the process-lifetime `devicesStream`

## Turkish on any printer

The usual way to print Turkish is to select a code page with `ESC t` and send
one byte per character. printly does that — and it is the cheaper path when it
works. But a good number of cheap printers **ignore `ESC t` entirely** and stay
on CP437 forever, and on those there is no byte you can send that produces `ğ`
or `İ`. (The Cashino PTP-II this package was developed against is one: every
page from 0 to 50 was swept, none took effect.)

So printly can draw the glyphs instead and send the dots:

```dart
final job = printly.newJob(
  config: const PrintConfig(paperWidth: PrintlyPaperWidth.mm58),
);
await job.textRaster('PRINTLY MAĞAZA', align: PrintlyTextAlign.center, bold: true);
await job.textRaster('Ürün: Türk Kahvesi — ĞÜŞİÖÇ ğüşıöç');
await printly.print(device, job);
```

Text is shaped by the platform's own engine — the same one behind every `Text`
widget — so the printer's character set stops mattering.

Rendering is asynchronous while the printer commands are not, so for a longer
receipt render once and chain the results synchronously. A `PrintlyBitmap` is
immutable, which makes a logo rendered at startup free to reuse on every
receipt afterwards:

```dart
final logo = await PrintlyRaster.image(pngBytes, width: 384);
final header = await PrintlyRaster.text('MAĞAZA', width: 384, bold: true);

job..bitmap(logo)..bitmap(header)..text('...')..cut();
```

You can also print a widget you already have on screen:

```dart
final key = GlobalKey();
// somewhere in the tree, mounted and visible:
//   RepaintBoundary(key: key, child: SizedBox(width: 384, child: MyReceipt()))
await job.widget(key);
```

The boundary has to be **mounted and painted** — `Offstage` and
`Opacity(opacity: 0)` subtrees are never painted and cannot be captured, which
printly reports rather than letting the engine assert.

printly takes bytes, not URLs — fetching is your app's job, and keeping HTTP
out of the plugin keeps an `INTERNET` permission out of every app that depends
on it. The example shows the whole path with `dart:io` and no extra package.

**Watch the ink coverage, not just the size.** A broad area of solid black
draws more current than a cheap 5 V head can sustain, and a printer can shut
down mid-receipt without reporting anything your app can catch. Ordinary
receipt text sits near 8%; a logo pulled off the web routinely lands at 30–40%.
Keep artwork close to text-like coverage, prefer line art over photographs, and
leave `PrintlyDithering.floydSteinberg` on for images — scattered dots draw
less peak current than solid runs. `PrintlyBitmap.byteLength` and `heightMm`
let you check a job before sending it; printly does not block on your behalf,
because the real limit varies by printer and power supply and we will not
pretend to know yours.

## Quick start

```dart
import 'package:printly/printly.dart';

final printly = Printly.instance;

// 1. Permissions + scan
await printly.requestPermissions();
await printly.startScan();
printly.devicesStream.listen((devices) => /* show list */ ...);

// 2. Connect (Classic or BLE — the device knows its transport)
await printly.connect(device);

// 3. Build and print a receipt
final job = printly.newJob(paperWidth: PrintlyPaperWidth.mm58);
job
  ..text('MAĞAZA', align: PrintlyTextAlign.center,
      style: PrintlyTextStyle.bold, charset: PrintlyCharset.turkish)
  ..divider()
  ..text('Teşekkürler', charset: PrintlyCharset.turkish)
  ..qr('https://example.com')
  ..barcode('PRINTLY', type: PrintlyBarcodeType.code128)
  ..feed(2)
  ..cut();
await printly.print(device, job);
```

Errors are typed — no string matching required:

```dart
try {
  await printly.connect(device);
} on PrintlyConnectionException catch (e) {
  if (e.code == PrintlyErrorCode.connectTimeout) {
    // retry / show "printer off?" hint
  }
} on PrintlyPermissionException {
  await printly.requestPermissions();
}
```

### Sanitizing QR & barcode payloads

`PrintJob.qr()` and `PrintJob.barcode()` reject input they can't encode —
`qr()` requires Latin-1 (so `ş ı ğ İ` and typographic punctuation like `₺`
or smart quotes throw by default), and `barcode()`'s CODE128/CODE39 have
their own narrow charsets. That default (`PrintlyUnmappable.throwError`)
is unchanged — silent data loss inside a scannable code stays strictly
opt-in. Pass `unmappable: PrintlyUnmappable.transliterate` to convert
readable equivalents (Turkish letters, smart quotes, dashes) via
`TurkishCodePage.toLatin1()` first and substitute whatever's left, or
`PrintlyUnmappable.replace` to substitute everything unrepresentable
outright:

```dart
job.qr(
  '₺150 — “Kahve” siparişi',
  unmappable: PrintlyUnmappable.transliterate,
);
// -> '?150 - "Kahve" siparisi' — the em dash and curly quotes transliterate,
// "ş" becomes "s", but "₺" has no readable Latin-1 equivalent and falls to
// the replacement byte ('?' by default; pass `replacement:` to change it).
```

`TurkishCodePage.toLatin1()` is also public on its own, for sanitizing any
string headed somewhere Latin-1-only (a field, a log, a receipt line) without
going through a `PrintJob` call.

## Scanning

`startScan()` defaults to a 10 s timeout (`kDefaultScanTimeout`) and a
platform-appropriate transport set — `{classic, ble}` on Android, `{ble}` on
iOS (it has no public Classic API). Override either per call, or set
`Printly.instance.defaultScanTimeout` once for every call that omits
`timeout`:

```dart
await printly.startScan(); // 10 s, platform-default transports
await printly.startScan(timeout: const Duration(seconds: 20));
printly.defaultScanTimeout = const Duration(seconds: 20); // app-wide default
```

**Nameless devices are hidden by default (0.3.0).** In one office scan, 135
of 141 BLE records were nameless privacy-rotated phones, wearables and
beacons — noise no picker can present. `startScan()` therefore drops
nameless BLE advertisements natively, before they ever cross the platform
channel. Pass `includeUnnamed: true` (also on `PrintlyScanSession.start()`)
for diagnostic UIs that must see everything. Nameless *Classic* sightings
are never filtered (their name can arrive in a later inquiry broadcast),
and neither are nameless re-sightings of devices already on the list, so
RSSI keeps refreshing.

**"My printer doesn't show up in the list."** Some printers simply never
advertise a name over BLE. That's exactly what `includeUnnamed: true`
above is for — pass it and the printer appears, identified by `address`
instead of `name` (build your own fallback label, e.g. `device.name ??
device.address`). Two platform notes:
- **Android:** if you already know the printer's MAC, you can skip
  discovery entirely — see "Connecting without scanning" below.
- **iOS:** CoreBluetooth never exposes a MAC, only a per-phone UUID learned
  from a scan — so `includeUnnamed: true` is the *only* way to reach a
  nameless printer there, at least once, to learn its address.

**The bonded-seed trap.** On Android, Classic discovery seeds `devicesStream`
from the OS bond cache *before* any inquiry result arrives, so a printer you
paired months ago (and that may not even be powered on) can appear
immediately. `PrintlyDevice.seenInScan` is `false` for those seed-only
entries — connecting to one can still end in a timeout. Pass
`includeBonded: false` to exclude bonded seeds from `devicesStream` entirely
until an inquiry actually confirms them, or check `seenInScan` yourself
before offering a "connect" affordance on an unconfirmed entry.

**The location-service trap (Android 6–11).** On Android API < 31, Bluetooth
discovery is also gated on the OS location *service* (not just the location
*permission*) — granting the permission is not enough. With the service off,
scans return zero results and the platform raises no error, so the app has no
signal to explain the empty list. printly detects this and rejects
`startScan()` with `PrintlyScanException(PrintlyErrorCode.locationServicesDisabled)`
instead. Check ahead of time with `isLocationServiceEnabled()` and route the
user to the right screen with `openLocationSettings()`:

```dart
if (!await printly.isLocationServiceEnabled()) {
  await printly.openLocationSettings();
  return;
}
await printly.startScan();
```

This does not apply to Android 12+ (`neverForLocation` Bluetooth permissions
drop the location-service requirement) or to iOS — on both,
`isLocationServiceEnabled()` always returns `true` and `openLocationSettings()`
is a no-op that returns `false`.

**Classic printers and the scan timeout.** Android's Classic inquiry cycle
takes ~12.8 s end to end; the 10 s default window can cut it short, so a
Classic-only printer that answers late in the cycle may be missed. In
Classic-heavy environments, give the inquiry room to finish:

```dart
printly.defaultScanTimeout = const Duration(seconds: 15);
```

`ScanStrategy.classicFirst` (opt-in, experimental) scans Classic first on
Android and falls back to a single BLE round only if nothing named answered —
the idea being that a Classic inquiry saturates the radio and a parallel scan
can miss BLE-only printers under contention. **Field data has not yet shown
round 1 confirming a device** (see the timeout note above — the round-1
window structurally undercuts the inquiry cycle), so prefer the default
`parallel` strategy unless you have measured a benefit on your hardware;
reports welcome via the "New Printer Test" issue template. It degrades
silently to a single BLE round on iOS.

For screen-scoped scanning (e.g. a "pick a printer" dialog), use
`newScanSession()` instead of the process-lifetime `devicesStream`/
`isScanningStream` — a session's `devices`/`isScanning` streams are seeded
empty/`false` and never replay a previous screen's stale state:

```dart
class _PrinterPickerState extends State<PrinterPicker> {
  late final PrintlyScanSession _session = printly.newScanSession();

  @override
  void initState() {
    super.initState();
    _session.start();
  }

  @override
  void dispose() {
    _session.dispose(); // not just stop() — see the API doc
    super.dispose();
  }

  // build(): StreamBuilder on _session.devices / _session.isScanning
}
```

### Connecting without scanning (known address)

Scanning is a discovery affordance, not a requirement. If you already know
the printer's MAC address — a fixed fleet, a QR label on the device, an
address stored by your own app — construct the `PrintlyDevice` yourself and
connect directly:

```dart
final printer = PrintlyDevice(
  address: 'DC:0D:30:12:34:56',
  availableTransports: {ConnectionType.classic}, // or {ConnectionType.ble}
);
await printly.connect(printer);
```

This skips the scan entirely: no location-service gate, no 10-second wait,
no list to pick from. It also composes into a "remember my printer" flow —
persist `jsonEncode(device.toJson())` with whatever storage your app already
uses, rebuild it on startup via `PrintlyDevice.fromJson(jsonDecode(raw))`, and
connect.

**iOS caveat:** on iOS the `address` is not a MAC — CoreBluetooth hides MAC
addresses and identifies peripherals by a per-phone UUID that can only be
learned from a scan. Direct-address connect is therefore an Android
technique; on iOS, store the UUID your app observed in a previous scan of
that same phone, or scan again.

## Network printers (TCP/9100)

Ethernet and Wi-Fi printers speak raw ESC/POS over a TCP socket, usually on
port 9100. Build a network device and connect the same way you would a
Bluetooth one:

```dart
final printer = PrintlyDevice.network(host: '192.168.0.5', port: 9100);
await printly.connect(printer);
final job = printly.newJob(paperWidth: PrintlyPaperWidth.mm58);
job.text('Merhaba');
await printly.print(printer, job);
await printly.disconnect(device: printer);
```

When a printer uses DHCP — or moves to a different wall port / router lease —
sweep the local `/24` LAN on port 9100 (~1.2 s with default settings):

```dart
final printers = await printly.discoverNetworkPrinters();
// Every responsive host on TCP/9100 is returned as a PrintlyDevice.network.
// Probes are zero-write TCP handshakes (Socket.destroy()), so non-ESC/POS
// printers on port 9100 never print garbage bytes and already-connected
// single-socket printers are preserved without opening a second socket.
```

`connect()` completing means the **socket is open**, not that the printer is
ready — TCP gives no readiness signal the way BLE service discovery does.

**Android:** add `INTERNET` to your app's manifest — printly does not declare
it, to keep the permission out of Bluetooth-only apps:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

Without it, `discoverNetworkPrinters()` throws a `PrintlyScanException` with
`PrintlyErrorCode.permissionDenied` (rather than reporting "no printers"), and
`connect()` fails with `PrintlyErrorCode.connectFailed`; both messages name the
missing permission.

**iOS:** connecting to a printer on the local network triggers the iOS 14+
local-network permission. Add a usage description to `ios/Runner/Info.plist`:

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>Used to print to your network printer.</string>
```

iOS reports a denied local-network permission as "no route to host"
(`EHOSTUNREACH`, errno 65) on every dial. `discoverNetworkPrinters()` turns a
sweep in which nothing answered and nearly every probe failed that way into a
`PrintlyScanException` with `PrintlyErrorCode.permissionDenied`, whose message
points to Settings → Privacy & Security → Local Network. `connect()` fails with
`PrintlyErrorCode.connectFailed`, and its message carries the OS error and
errno. Measured on iOS 27 with the permission refused both at the first-run
prompt and later in Settings.

**Testing against a fake:** a `PrintlyPlatform` fake never sees network
`connect`/`write` calls — the TCP transport lives in Dart, above the platform
interface. Fake the Bluetooth path through `PrintlyPlatform`; test the network
path against a real loopback `ServerSocket`.

### Several counters on one LAN

A TCP/9100 printer has no identity a scan can read: a responding socket says
"something prints here", not "this is counter 3's printer". Plan the network
so the app never has to guess:

- **One terminal, one printer.** Give each printer a static IP outside the
  DHCP pool, or a DHCP reservation, and label the printer with it. Store that
  address in the app per counter; a DHCP lease shuffle between two identical
  printers otherwise sends receipts to the wrong counter without any error.
- **Treat scan results as candidates.** `discoverNetworkPrinters()` returns
  every host listening on 9100, and office laser printers listen there too.
  Sending ESC/POS to a PCL/PostScript printer prints pages of garbage. Confirm
  a candidate against the printer's self-test page (it prints its IP) before
  saving it, and never connect to the only result automatically: the real
  printer may just be off.
- **Keep printers off guest Wi-Fi.** Port 9100 has no authentication, and
  guest networks usually isolate clients from each other, so the terminal
  could not reach the printer anyway. A staff VLAN keeps both properties.
- **Choose printers you can pin.** Prefer models with a front-panel or
  config-file static IP setting; a printer that only does DHCP needs a router
  reservation to stay put.

## Platform setup

### Android

Bluetooth needs no manifest changes — the plugin declares the Bluetooth
permissions (with the correct `maxSdkVersion` splits for Android 12+). Call
`Printly.instance.requestPermissions()` before scanning.

Network printers need one entry you have to add yourself:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

The plugin deliberately leaves `INTERNET` out so Bluetooth-only apps do not
inherit it, and the Flutter tool injects it into *debug and profile* manifests
only — so forgetting it works while you develop and fails in release. See
[Network printers (TCP/9100)](#network-printers-tcp9100).

### iOS

1. Add the Bluetooth usage description to `ios/Runner/Info.plist` (no `Podfile`
   preprocessor macros are required — permissions run natively through
   CoreBluetooth and Swift Package Manager):

   ```xml
   <key>NSBluetoothAlwaysUsageDescription</key>
   <string>Used to find and print to your thermal printer.</string>
   ```

2. Printing to network printers additionally needs the local-network usage
   description — iOS 14+ prompts on the first connection, and a denial
   surfaces as `PrintlyErrorCode.connectFailed`. Skip this if you only use
   Bluetooth; see [Network printers (TCP/9100)](#network-printers-tcp9100):

   ```xml
   <key>NSLocalNetworkUsageDescription</key>
   <string>Used to print to your network printer.</string>
   ```

3. iOS limitations: Bluetooth **Classic** requires MFi certification, so
   Classic printers are Android-only (`PrintlyErrorCode.classicRequiresMfi`);
   use the BLE transport on iOS. Most cheap 58 mm printers are dual-mode —
   they appear as Classic on Android and expose a BLE mode that iOS can see.

## Migrating between versions

### 0.5.0 → 1.0.0

- **`newJob()` and `PrintJob.create()` are now synchronous.** Both return
  `PrintJob` directly instead of `Future<PrintJob>` — ESC/POS framing now runs
  through printly's pure-Dart encoder with no runtime asset read. Drop `await`
  (or `.then(...)`) at every call site:

  ```dart
  // Before (0.5.0):
  final job = await printly.newJob(paperWidth: PrintlyPaperWidth.mm58);

  // Now (1.0.0):
  final job = printly.newJob(paperWidth: PrintlyPaperWidth.mm58);
  ```

- **Removed the deprecated last-device persistence and auto-reconnect APIs**
  (`loadLastConnectedDevice()`, `lastConnectedDevice`,
  `forgetLastConnectedDevice()`, `reconnectLastDevice()`,
  `enableAutoReconnect()`, `isAutoReconnectEnabled`) together with the
  `shared_preferences` dependency. Persist the printer in your own storage
  using `PrintlyDevice.toJson()` / `PrintlyDevice.fromJson()`:

  ```dart
  // Save after a successful connect:
  await storage.write('last_printer', jsonEncode(device.toJson()));

  // Restore and reconnect on startup:
  final raw = await storage.read('last_printer');
  final saved = raw == null
      ? null
      : PrintlyDevice.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
  if (saved != null) {
    await printly.connect(saved);
  }
  ```

  To retry automatically when Bluetooth turns back on, subscribe to
  `printly.adapterState` and call `printly.connect(saved)` on
  `BluetoothAdapterState.poweredOn`.

- **Zero third-party runtime dependencies (`esc_pos_utils_plus`,
  `shared_preferences`, `permission_handler`, and `rxdart` removed).** 31
  direct and transitive packages have been dropped, leaving only Flutter's
  official `plugin_platform_interface`.
  - If your own app code imported any of those packages transitively without
    declaring them in `pubspec.yaml`, add them explicitly.
  - On iOS, you can delete the `PERMISSION_BLUETOOTH=1`
    `GCC_PREPROCESSOR_DEFINITIONS` snippet from `ios/Podfile` if it was only
    there for `printly` — `checkPermissions()`, `requestPermissions()`, and
    `openAppSettings()` are now implemented natively in Swift/Kotlin and can
    also be stubbed directly on `PrintlyPlatform` in consumer tests.
  - `PrintlyPermissionStatus.limited`, `PrintlyPermissionStatus.provisional`,
    and `PrintlyPlatform.getAndroidSdkInt()` (dead leftovers from
    `permission_handler`) have been removed.

- **Canonical ESC/POS wire-stream cleanup:**
  - `FS .` (`0x1C 0x2E`, cancel Kanji mode) is emitted once per job in the
    `ESC @` header (`0x1B 0x40 0x1C 0x2E`) instead of on every style update.
  - `ESC $ 0 0` (`0x1B 0x24 0x00 0x00`) is no longer emitted before each
    `text()` line. If you write inline printable bytes via `job.raw(...)`,
    terminate the line with `LF` (`0x0A`) before calling `job.text(...)`.
  - `ESC t n` (`0x1B 0x74 n`) is now cached per job and emitted only when the
    active code page changes.

### 0.2.x → 0.3.0

- `startScan()` (and `PrintlyScanSession.start()`) now default to
  **`includeUnnamed: false`** — nameless BLE advertisements no longer
  appear in `devicesStream`. If your printer never advertises a name (see
  "My printer doesn't show up in the list" above), pass `includeUnnamed:
  true` explicitly. Custom `PrintlyPlatform` implementations must add the
  new parameter to their `startScan()` override.
- `devicesStream` no longer re-emits the full list on an RSSI-only change.
  If you relied on every RSSI tick producing a stream event (e.g. a live
  signal-strength indicator), read `Printly.instance` /
  `ScanController.currentDevices` instead, which always reflects the
  latest RSSI synchronously.
- The last-device persistence cluster —
  `loadLastConnectedDevice()`/`lastConnectedDevice`/
  `forgetLastConnectedDevice()`/`reconnectLastDevice()`/
  `enableAutoReconnect()`/`isAutoReconnectEnabled` — is **deprecated**
  (compiler warning, still functional) and is removed in 1.0.0 together
  with the `shared_preferences` dependency. Persist the address and
  transport with your own storage and reconstruct the device via the
  public `PrintlyDevice` constructor — see "Connecting without scanning"
  above.

### 0.1.x → 0.2.0

`0.2.0` merges each physical radio into a single `PrintlyDevice` and moves
transport selection into `connect()`:

- `device.type` is gone — a dual-mode printer used to show up twice (once as
  Classic, once as BLE); it now shows up **once**, with
  `device.availableTransports` listing every transport it was seen on.
  Replace `device.type` reads with `device.availableTransports`, and pick a
  specific one at connect time: `printly.connect(device, transport:
  ConnectionType.ble)`. Leaving `transport` out uses the platform default —
  Classic on Android for a dual-mode radio (the field-proven RFCOMM path),
  BLE always on iOS.
- Persisted last-connected devices from 0.1.x are migrated automatically —
  `loadLastConnectedDevice()`/`reconnectLastDevice()` still work with no
  action needed.
- Any 0.1.x call site that built a `const PrintlyDevice(...)` no longer
  compiles: `availableTransports` is validated with a runtime assert
  (must be non-empty), which `const` evaluation can't satisfy. Drop the
  `const`.
- `adapterState` used to fold missing Android runtime permissions into
  `BluetoothAdapterState.unauthorized` and then freeze there (Android never
  re-broadcasts on a permission change). It now reports the radio's actual
  state only. Gate permission-dependent UI on `checkPermissions()` instead
  of watching `adapterState` for `unauthorized`.
- `kDefaultScanTimeout` dropped from 30 s to 10 s, and the implicit
  `startScan()` transport set is now platform-aware (`{ble}` on iOS) instead
  of always `{classic, ble}`. Pass an explicit `timeout`/`types`, or set
  `Printly.instance.defaultScanTimeout`, to keep the old behaviour.

## Ecosystem readiness

Because printly is a *package*, it has to be ready for platform transitions
before the apps that depend on it:

- **Swift Package Manager** — the iOS sources ship with both a
  `Package.swift` (used automatically by Flutter 3.44+, where SPM is the
  default) and a `.podspec`, so CocoaPods-based apps keep working
  unchanged during the transition.
- **Built-in Kotlin (AGP 9)** — printly does not apply the Kotlin Gradle
  Plugin; Kotlin is compiled by the Android Gradle Plugin itself, so it never
  appears in Flutter's "plugins that apply KGP" warning and does not stop
  your app from setting `android.builtInKotlin=true`. Apps that still apply
  KGP themselves, or are on AGP 8, build it unchanged. This is why printly
  requires Flutter 3.44 or newer.
- **Android 16 KB page sizes** — printly's Android side is pure Kotlin and
  ships **no native (`.so`) binaries**, so the plugin itself is 16 KB
  compatible as-is (Google Play requires 16 KB support for new apps and
  updates targeting Android 15+ since November 1st, 2025). Your app's
  overall compatibility is determined by your Flutter version and other
  plugins; verify a release build with
  `zipalign -c -P 16 -v 4 app-release.apk`.

## Status

| Sprint | Focus | Status |
| --- | --- | --- |
| 1 | Foundation & scaffold | ✅ done |
| 2 | Bluetooth state & permissions | ✅ done |
| 3 | Device discovery & connection | ✅ done |
| 4 | ESC/POS core & Turkish charset | ✅ done |
| 5 | iOS Bluetooth print, SPM & 16 KB readiness | ✅ done |
| 6 | Raster pipeline, docs & release | ✅ done |

## Tested hardware

| Printer | Transport | Paper | Notes |
| --- | --- | --- | --- |
| Cashino PTP-II | Classic (SPP) + BLE | 58 mm | Text/QR/barcode verified on Android 12; BLE print verified from iOS. **Ignores `ESC t` entirely** (pages 0–50 swept, none took effect) — Turkish works here through the raster path, verified on paper. Supports `GS v 0`; no cutter, and it answers the cut command by feeding blank paper. |
| Custom TK180 | Network (TCP/9100) | 52 mm ticket | Connect, LAN discovery and Turkish raster receipts verified on paper through printly from Android; connect and discovery from iOS. `ESC t` **is** honoured, but Turkish code pages (PC857/WPC1254) are not installed in this firmware — Turkish prints through the raster path (`GS v 0`). **Pre-notched ticket stock:** `GS V` cuts wherever the content ends, not on the notch; cut with Custom's `GS F8` (align to cutter) + `ESC i` sent through `raw()` and drop the trailing feed — the example's *Ticket mode* does this. The printer aligns loaded stock itself, so an extra `GS F6` (align to print head) feeds one blank ticket. No SNMP, no web interface; single-socket TCP stack (a second connection drops the first, last-writer-wins). DHCP off from the factory (static IP). |

Two printers so far: the PTP-II was driven by printly on Android and iOS, and
the TK180 by printly over the network on Android (printing) and iOS (connect
and discovery). Support beyond these device classes is the goal, not a claim.

## License

MIT — see [LICENSE](LICENSE).
