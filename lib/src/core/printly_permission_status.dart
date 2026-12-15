/// Aggregate result of a Bluetooth permission check or request, owned by
/// printly and shared across the native method channel via [wireCode].
enum PrintlyPermissionStatus {
  /// All requested permissions were granted.
  granted,

  /// At least one permission was denied; the user can be asked again (or has
  /// not been prompted yet).
  denied,

  /// At least one permission was permanently denied — the OS will not show
  /// the prompt again. Send the user to the app settings via
  /// `Printly.instance.openAppSettings()`.
  permanentlyDenied,

  /// The OS restricts the permission (e.g. parental controls or MDM); the user
  /// cannot grant it.
  restricted;

  /// Stable wire code shared with `WireCodes.kt` (`PERM_*`) and
  /// `WireCodes.swift` (`perm*`). Do not reorder.
  int get wireCode => switch (this) {
    PrintlyPermissionStatus.granted => 0,
    PrintlyPermissionStatus.denied => 1,
    PrintlyPermissionStatus.permanentlyDenied => 2,
    PrintlyPermissionStatus.restricted => 3,
  };

  /// Decodes a [wireCode] received from the native side. Unknown values fall
  /// back to [PrintlyPermissionStatus.denied] so malformed responses fail
  /// closed rather than claiming access was granted.
  static PrintlyPermissionStatus fromWireCode(int code) => switch (code) {
    0 => PrintlyPermissionStatus.granted,
    1 => PrintlyPermissionStatus.denied,
    2 => PrintlyPermissionStatus.permanentlyDenied,
    3 => PrintlyPermissionStatus.restricted,
    _ => PrintlyPermissionStatus.denied,
  };

  /// Convenience flag: `true` only for [granted].
  bool get isGranted => this == PrintlyPermissionStatus.granted;
}
