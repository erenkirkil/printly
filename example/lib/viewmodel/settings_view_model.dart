import 'package:flutter/foundation.dart';
import 'package:printly/printly.dart';

/// Cross-tab settings: the selected paper width (every print job reads it) and
/// the platform version banner.
///
/// Injected into [PrintViewModel] rather than duplicated, so switching to 80 mm
/// on the Settings tab immediately changes what the Print tab produces.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel({this._printly});

  final Printly? _printly;

  Printly get _sdk => _printly ?? Printly.instance;

  PrintlyPaperWidth _paperWidth = PrintlyPaperWidth.mm58;
  String _platformVersion = 'Unknown';
  bool _disposed = false;

  PrintlyPaperWidth get paperWidth => _paperWidth;
  String get platformVersion => _platformVersion;

  set paperWidth(PrintlyPaperWidth value) {
    if (_paperWidth == value) return;
    _paperWidth = value;
    notifyListeners();
  }

  /// Kicks off the async platform-version lookup.
  ///
  /// Deliberately not in the constructor: the widget test pumps the app once
  /// with no method-channel handler installed, and a constructor that reached
  /// for the platform would make construction itself fallible.
  Future<void> start() async {
    String version;
    try {
      version = await _sdk.getPlatformVersion() ?? 'Unknown platform version';
    } on PrintlyException {
      version = 'Failed to get platform version.';
    }
    if (_disposed) return;
    _platformVersion = version;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
