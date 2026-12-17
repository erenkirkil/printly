import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:printly/printly.dart';
import 'package:printly_example/viewmodel/action_log_view_model.dart';
import 'package:printly_example/viewmodel/raster_view_model.dart';
import 'package:printly_example/viewmodel/settings_view_model.dart';

PrintlyBitmap _dummyBitmap({required int width}) =>
    PrintlyBitmap.blank(width: width, height: 1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ActionLogViewModel log;
  late SettingsViewModel settings;

  setUp(() {
    log = ActionLogViewModel();
    settings = SettingsViewModel();
  });

  tearDown(() {
    settings.dispose();
    log.dispose();
  });

  test('rapid slider updates during an in-flight render trigger a follow-up '
      'render with the latest value instead of dropping it', () async {
    final Completer<PrintlyBitmap> firstGate = Completer<PrintlyBitmap>();
    final List<(String, double, int)> calls = <(String, double, int)>[];

    final RasterViewModel vm = RasterViewModel(
      log: log,
      settings: settings,
      renderText:
          (
            String text, {
            required int width,
            required double fontSize,
            required PrintlyTextAlign align,
            required bool bold,
            required int threshold,
          }) {
            calls.add((text, fontSize, width));
            if (calls.length == 1) {
              return firstGate.future;
            }
            return Future<PrintlyBitmap>.value(_dummyBitmap(width: width));
          },
    );
    addTearDown(vm.dispose);

    final Future<void> firstRender = vm.render();
    expect(calls, hasLength(1));

    // Rapid slider drags while the first render is still running.
    vm.fontSize = 30;
    vm.fontSize = 42;
    expect(calls, hasLength(1));

    firstGate.complete(_dummyBitmap(width: 384));
    await firstRender;
    // Allow the chained follow-up render() and ui.decodeImageFromPixels to settle.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(calls, hasLength(2));
    expect(calls.last.$2, 42);
    expect(vm.bitmap?.width, 384);
    expect(vm.preview, isNotNull);
  });

  test('changing SettingsViewModel.paperWidth automatically re-renders at the '
      'new dot width', () async {
    final List<int> widths = <int>[];
    final RasterViewModel vm = RasterViewModel(
      log: log,
      settings: settings,
      renderText:
          (
            String text, {
            required int width,
            required double fontSize,
            required PrintlyTextAlign align,
            required bool bold,
            required int threshold,
          }) async {
            widths.add(width);
            return _dummyBitmap(width: width);
          },
    );
    addTearDown(vm.dispose);

    vm.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(widths, <int>[384]);

    settings.paperWidth = PrintlyPaperWidth.mm80;
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(widths, <int>[384, 576]);
    expect(vm.bitmap?.width, 576);
  });

  test('dispose while render is in flight completes cleanly without notifying '
      'after dispose', () async {
    final Completer<PrintlyBitmap> gate = Completer<PrintlyBitmap>();
    final RasterViewModel vm = RasterViewModel(
      log: log,
      settings: settings,
      renderText:
          (
            String text, {
            required int width,
            required double fontSize,
            required PrintlyTextAlign align,
            required bool bold,
            required int threshold,
          }) => gate.future,
    );

    int notifications = 0;
    vm.addListener(() => notifications++);

    final Future<void> pending = vm.render();
    final int beforeDispose = notifications;
    vm.dispose();

    gate.complete(_dummyBitmap(width: 384));
    await pending;

    expect(notifications, beforeDispose);
  });

  test(
    'slider updates notify listeners immediately even while a render is in flight',
    () async {
      final Completer<PrintlyBitmap> gate = Completer<PrintlyBitmap>();
      int calls = 0;
      final RasterViewModel vm = RasterViewModel(
        log: log,
        settings: settings,
        renderText:
            (
              String text, {
              required int width,
              required double fontSize,
              required PrintlyTextAlign align,
              required bool bold,
              required int threshold,
            }) {
              calls++;
              if (calls == 1) return gate.future;
              return Future<PrintlyBitmap>.value(_dummyBitmap(width: width));
            },
      );
      addTearDown(vm.dispose);

      final Future<void> firstRender = vm.render();
      int notifications = 0;
      vm.addListener(() => notifications++);

      vm.fontSize = 36;
      expect(notifications, 1);

      gate.complete(_dummyBitmap(width: 384));
      await firstRender;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    },
  );
}
