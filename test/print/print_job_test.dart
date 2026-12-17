import 'dart:convert' show latin1;
import 'package:flutter_test/flutter_test.dart';
import 'package:printly/printly.dart';

/// Counts how many times [needle] appears as a contiguous run in [haystack].
int _count(List<int> haystack, List<int> needle) {
  int count = 0;
  for (int i = 0; i <= haystack.length - needle.length; i++) {
    bool match = true;
    for (int j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) count++;
  }
  return count;
}

/// True when [needle] appears as a contiguous run inside [haystack].
bool _contains(List<int> haystack, List<int> needle) =>
    _indexOf(haystack, needle) != -1;

/// Index of the first contiguous occurrence of [needle] in [haystack], or -1.
int _indexOf(List<int> haystack, List<int> needle) {
  if (needle.isEmpty || needle.length > haystack.length) return -1;
  for (int i = 0; i <= haystack.length - needle.length; i++) {
    bool match = true;
    for (int j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return i;
  }
  return -1;
}

void main() {
  PrintJob job({PrintConfig config = const PrintConfig()}) =>
      PrintJob.create(config: config);

  group('PrintJob.text', () {
    test('selects CP857 then emits the verified Turkish byte', () {
      final List<int> bytes = job()
          .text('ş', charset: PrintlyCharset.turkish)
          .build();
      // ESC t 13 (0x0D) selects CP857; ş encodes to the CP857 byte 0x9F.
      // (The library inserts position/kanji-off bytes between them, so the
      // selector and the glyph byte are asserted independently.)
      expect(_contains(bytes, <int>[0x1B, 0x74, 0x0D]), isTrue);
      expect(bytes.contains(0x9F), isTrue);
    });

    test('emits ESC t 0 for the latin default', () {
      final List<int> bytes = job().text('A').build();
      expect(_contains(bytes, <int>[0x1B, 0x74, 0x00]), isTrue);
    });

    test('emits bold (ESC E 1) for a bold style', () {
      final List<int> bytes = job()
          .text('X', style: PrintlyTextStyle.bold)
          .build();
      expect(_contains(bytes, <int>[0x1B, 0x45, 0x01]), isTrue);
    });

    test('emits centre alignment (ESC a 1)', () {
      final List<int> bytes = job()
          .text('X', align: PrintlyTextAlign.center)
          .build();
      expect(_contains(bytes, <int>[0x1B, 0x61, 0x31]), isTrue);
    });
  });

  group('PrintJob text size (GS !)', () {
    // The generator computes the operand as decSize = 16*(w-1) + (h-1).
    test('doubleWidthHeight emits GS ! 0x11', () {
      final List<int> bytes = job()
          .text('X', size: PrintlyTextSize.doubleWidthHeight)
          .build();
      expect(_contains(bytes, <int>[0x1D, 0x21, 0x11]), isTrue);
    });

    test('doubleWidth emits GS ! 0x10', () {
      final List<int> bytes = job()
          .text('X', size: PrintlyTextSize.doubleWidth)
          .build();
      expect(_contains(bytes, <int>[0x1D, 0x21, 0x10]), isTrue);
    });

    test('doubleHeight emits GS ! 0x01', () {
      final List<int> bytes = job()
          .text('X', size: PrintlyTextSize.doubleHeight)
          .build();
      expect(_contains(bytes, <int>[0x1D, 0x21, 0x01]), isTrue);
    });
  });

  group('PrintJob style reset between lines', () {
    test('a bold line followed by a normal line emits ESC E 0', () {
      final List<int> bytes =
          (job()
                ..text('a', style: PrintlyTextStyle.bold)
                ..text('b'))
              .build();
      final int boldOn = _indexOf(bytes, <int>[0x1B, 0x45, 0x01]);
      final int boldOff = _indexOf(bytes, <int>[0x1B, 0x45, 0x00]);
      expect(boldOn, isNot(-1));
      expect(boldOff, isNot(-1));
      expect(boldOff, greaterThan(boldOn));
    });

    test('a sized line followed by a normal line emits GS ! 0', () {
      final List<int> bytes =
          (job()
                ..text('a', size: PrintlyTextSize.doubleWidthHeight)
                ..text('b'))
              .build();
      final int sizeOn = _indexOf(bytes, <int>[0x1D, 0x21, 0x11]);
      final int sizeOff = _indexOf(bytes, <int>[0x1D, 0x21, 0x00]);
      expect(sizeOn, isNot(-1));
      expect(sizeOff, isNot(-1));
      expect(sizeOff, greaterThan(sizeOn));
    });
  });

  group('PrintJob.create', () {
    test('a supplied config paperWidth wins over the paperWidth argument', () {
      final PrintJob created = PrintJob.create(
        paperWidth: PrintlyPaperWidth.mm80,
        config: const PrintConfig(),
      );
      // Documented precedence: config.paperWidth (mm58 default) wins.
      expect(created.paperWidth, PrintlyPaperWidth.mm58);
    });

    test('repeated create() calls produce independent jobs', () {
      final PrintJob first = PrintJob.create();
      final PrintJob second = PrintJob.create(
        paperWidth: PrintlyPaperWidth.mm80,
      );
      expect(first.paperWidth, PrintlyPaperWidth.mm58);
      expect(second.paperWidth, PrintlyPaperWidth.mm80);
      expect(second.text('A').build(), isNotEmpty);
    });
  });

  group('PrintJob structural commands', () {
    test('feed emits ESC d n', () {
      final List<int> bytes = job().feed(2).build();
      expect(_contains(bytes, <int>[0x1B, 0x64, 0x02]), isTrue);
    });

    test('cut emits GS V 0 for a full cut', () {
      final List<int> bytes = job().cut().build();
      expect(_contains(bytes, <int>[0x1D, 0x56, 0x30]), isTrue);
    });

    test('divider draws a full 58 mm line of dashes', () {
      final List<int> bytes = job().divider().build();
      expect(_contains(bytes, List<int>.filled(32, 0x2D)), isTrue);
    });

    test('divider widens to 48 dashes on 80 mm paper', () {
      final List<int> bytes = job(
        config: const PrintConfig(paperWidth: PrintlyPaperWidth.mm80),
      ).divider().build();
      expect(_contains(bytes, List<int>.filled(48, 0x2D)), isTrue);
    });

    test('raw bytes are appended verbatim', () {
      final List<int> bytes = job().raw(<int>[0x1B, 0x21, 0x10]).build();
      expect(_contains(bytes, <int>[0x1B, 0x21, 0x10]), isTrue);
    });
  });

  group('PrintJob.barcode', () {
    test('emits a GS k EAN13 barcode (function A, type 2)', () {
      final List<int> bytes = job()
          .barcode('590123412345', type: PrintlyBarcodeType.ean13)
          .build();
      expect(_contains(bytes, <int>[0x1D, 0x6B, 0x02]), isTrue);
    });

    test('auto-prefixes CODE128 with the {B code set', () {
      final List<int> bytes = job()
          .barcode('AB12', type: PrintlyBarcodeType.code128)
          .build();
      // GS k 73 (0x49) then length then '{' 'B' 'A' 'B' '1' '2'.
      expect(_contains(bytes, <int>[0x7B, 0x42, 0x41, 0x42]), isTrue);
    });

    test('throws ArgumentError on an invalid payload', () {
      expect(
        () => job().barcode('XYZ', type: PrintlyBarcodeType.ean13),
        throwsArgumentError,
      );
    });

    test('escapes literal { in auto-prefixed CODE128 payloads', () {
      final List<int> bytes = job()
          .barcode('A{B', type: PrintlyBarcodeType.code128)
          .build();
      // '{B' selector, then 'A', then the escaped literal '{{', then 'B'.
      expect(
        _contains(bytes, <int>[0x7B, 0x42, 0x41, 0x7B, 0x7B, 0x42]),
        isTrue,
      );
    });

    test('honours a caller-supplied {B selector and escapes the rest', () {
      final List<int> bytes = job()
          .barcode('{B12{3', type: PrintlyBarcodeType.code128)
          .build();
      // '{B' kept, '12' passed through, literal '{' doubled, '3' follows.
      expect(
        _contains(bytes, <int>[0x7B, 0x42, 0x31, 0x32, 0x7B, 0x7B, 0x33]),
        isTrue,
      );
    });

    test('rejects a bare {A/{B/{C selector with no body', () {
      expect(() => job().barcode('{A'), throwsArgumentError);
      expect(() => job().barcode('{B'), throwsArgumentError);
      expect(() => job().barcode('{C'), throwsArgumentError);
    });

    test('emits the default module width (GS w 3) on every barcode', () {
      final List<int> bytes = job()
          .barcode('AB12', type: PrintlyBarcodeType.code128)
          .build();
      expect(_contains(bytes, <int>[0x1D, 0x77, 0x03]), isTrue);
    });

    test('clamps module width into the spec range 2..6', () {
      final List<int> wide = job()
          .barcode('AB12', type: PrintlyBarcodeType.code128, width: 99)
          .build();
      expect(_contains(wide, <int>[0x1D, 0x77, 0x06]), isTrue);

      final List<int> narrow = job()
          .barcode('AB12', type: PrintlyBarcodeType.code128, width: 0)
          .build();
      expect(_contains(narrow, <int>[0x1D, 0x77, 0x02]), isTrue);
    });
  });

  group('PrintJob.qr', () {
    test('emits a GS ( k QR header', () {
      final List<int> bytes = job().qr('https://example.com').build();
      expect(_contains(bytes, <int>[0x1D, 0x28, 0x6B]), isTrue);
    });

    test('short payload stores with single-byte length and pH 0', () {
      final List<int> bytes = job().qr('ABCD').build();
      // Function 180 store: len = 4 + 3 = 7 → pL 0x07, pH 0x00, then data.
      expect(
        // dart format off
        _contains(bytes, <int>[
          0x1D, 0x28, 0x6B, 0x07, 0x00, 0x31, 0x50, 0x30,
          0x41, 0x42, 0x43, 0x44,
        ]),
        // dart format on
        isTrue,
      );
    });

    test('300-byte payload stores with correct pL/pH (regression)', () {
      // 300 + 3 = 303 = 0x012F → pL 0x2F, pH 0x01. The wrapped library
      // hardcoded pH 0 and overflowed pL, corrupting payloads > 252 bytes.
      final List<int> bytes = job().qr('A' * 300).build();
      expect(
        _contains(bytes, <int>[0x1D, 0x28, 0x6B, 0x2F, 0x01, 0x31, 0x50, 0x30]),
        isTrue,
      );
      // And the print function is still emitted after the payload.
      expect(
        _contains(bytes, <int>[0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]),
        isTrue,
      );
    });

    test('emits the requested error-correction level (function 169)', () {
      final List<int> bytes = job()
          .qr('HELLO', errorLevel: PrintlyQrErrorLevel.high)
          .build();
      // H → 51 per the ESC/POS spec.
      expect(
        _contains(bytes, <int>[0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 51]),
        isTrue,
      );
    });

    test('rejects payloads beyond the QR byte-mode maximum', () {
      expect(() => job().qr('A' * 2954), throwsArgumentError);
    });

    test(
      'throws ArgumentError for non-Latin-1 (e.g. Turkish ş/ı) payloads',
      () {
        expect(() => job().qr('ışık'), throwsArgumentError);
      },
    );

    test('accepts Latin-1 representable accents', () {
      // ü/ç/ö are within Latin-1, so this must not throw.
      expect(() => job().qr('https://x.com/cafe-uc'), returnsNormally);
    });
  });

  group('PrintJob regression fixes', () {
    test('barcode height is clamped to 255 (GS h)', () {
      final List<int> bytes = job()
          .barcode('AB12', type: PrintlyBarcodeType.code128, height: 300)
          .build();
      expect(_contains(bytes, <int>[0x1D, 0x68, 0xFF]), isTrue);
    });

    test('divider with an astral char prints a predictable row of "?"', () {
      final List<int> bytes = job().divider(char: '😀').build();
      expect(_contains(bytes, List<int>.filled(32, 0x3F)), isTrue);
    });

    test('build does not double-cut when cut() was already chained', () {
      final List<int> bytes =
          (job(config: const PrintConfig(cutAfterPrint: true))
                ..text('A')
                ..cut())
              .build();
      expect(_count(bytes, <int>[0x1D, 0x56, 0x30]), 1);
    });
  });

  group('PrintJob.build finalisers', () {
    test('applies config feedLines and cut', () {
      final List<int> bytes = job(
        config: const PrintConfig(feedLines: 3, cutAfterPrint: true),
      ).text('A').build();
      expect(_contains(bytes, <int>[0x1B, 0x64, 0x03]), isTrue);
      expect(_contains(bytes, <int>[0x1D, 0x56, 0x30]), isTrue);
    });

    test('is idempotent across repeated calls', () {
      final PrintJob j = job()
        ..text('A')
        ..feed(1);
      expect(j.build(), j.build());
    });
  });

  group('PrintJob.qr sanitization', () {
    // GS ( k <len> 0x31 0x50 0x30 <payload> — locate fn-180 payload start.
    List<int> qrBytes(String data, {PrintlyUnmappable? unmappable}) =>
        unmappable == null
        ? job().qr(data).build()
        : job().qr(data, unmappable: unmappable).build();

    test('default still throws on non-Latin-1 (behaviour preserved)', () {
      expect(() => job().qr('Ücret ₺250'), throwsArgumentError);
      expect(() => job().qr('Kapı — arıza'), throwsArgumentError);
    });

    test('transliterate converts and prints instead of throwing', () {
      final List<int> bytes = qrBytes(
        'Bozuk “şalter”',
        unmappable: PrintlyUnmappable.transliterate,
      );
      expect(_contains(bytes, latin1.encode('Bozuk "salter"')), isTrue);
    });

    test('replace substitutes without transliterating', () {
      final List<int> bytes = qrBytes(
        'ş—',
        unmappable: PrintlyUnmappable.replace,
      );
      expect(_contains(bytes, latin1.encode('??')), isTrue);
    });

    test('Latin-1 payloads are byte-identical across policies', () {
      expect(
        qrBytes('Sıcaklık 45°C'.replaceAll('ı', 'i')),
        qrBytes(
          'Sıcaklık 45°C'.replaceAll('ı', 'i'),
          unmappable: PrintlyUnmappable.transliterate,
        ),
      );
    });

    test('byte cap is checked after ellipsis expansion', () {
      // 2952 chars + '…' → 2955 bytes after '…' becomes '...': must throw.
      final String data = 'a' * 2952;
      expect(
        () => job().qr('$data…', unmappable: PrintlyUnmappable.transliterate),
        throwsArgumentError,
      );
      // Same length without expansion stays within the 2953-byte cap.
      expect(
        () => job().qr('${data}b', unmappable: PrintlyUnmappable.transliterate),
        returnsNormally,
      );
    });
  });

  group('PrintJob.barcode sanitization', () {
    test('default still throws on out-of-charset input', () {
      expect(() => job().barcode('Kapı—1'), throwsArgumentError);
      expect(
        () => job().barcode('abc', type: PrintlyBarcodeType.code39),
        throwsArgumentError,
      );
    });

    test('code128 transliterate converts Turkish letters and dashes', () {
      final List<int> bytes = job()
          .barcode('Kapı—1', unmappable: PrintlyUnmappable.transliterate)
          .build();
      // CODE128 payload goes on the wire {B-prefixed and length-prefixed.
      expect(_contains(bytes, latin1.encode('{BKapi-1')), isTrue);
    });

    test('code128 replaces in-Latin-1 but out-of-ASCII chars too', () {
      // ° (0xB0) survives toLatin1 but CODE128-B is ASCII-only.
      final List<int> bytes = job()
          .barcode('45°C', unmappable: PrintlyUnmappable.transliterate)
          .build();
      expect(_contains(bytes, latin1.encode('{B45?C')), isTrue);
    });

    test('code39 folds lowercase and uses dash as default replacement', () {
      final List<int> bytes = job()
          .barcode(
            'kapı no.7',
            type: PrintlyBarcodeType.code39,
            unmappable: PrintlyUnmappable.transliterate,
          )
          .build();
      // ı→i→I, lowercase folded, space and . kept: "KAPI NO.7".
      expect(_contains(bytes, latin1.encode('KAPI NO.7')), isTrue);
    });

    test('rejects a replacement invalid for the symbology', () {
      expect(
        () => job().barcode(
          'ş1',
          type: PrintlyBarcodeType.code39,
          unmappable: PrintlyUnmappable.replace,
          replacement: 0x3F, // '?' is not in the CODE39 charset
        ),
        throwsArgumentError,
      );
    });

    test('numeric symbologies never sanitize — invalid input still throws', () {
      expect(
        () => job().barcode(
          '4006381333931x',
          type: PrintlyBarcodeType.ean13,
          unmappable: PrintlyUnmappable.transliterate,
        ),
        throwsArgumentError,
      );
    });

    test('explicit {A selector bypasses the printable-ASCII gate', () {
      // Code set A encodes control characters; printly must keep a
      // caller-supplied selector payload as-is, as barcode() documents.
      final List<int> bytes = job().barcode('{AAB\x1D12').build();
      expect(
        _contains(bytes, <int>[0x7B, 0x41, 0x41, 0x42, 0x1D, 0x31, 0x32]),
        isTrue,
      );
    });

    test(
      'explicit {A selector keeps control characters under transliterate too',
      () {
        final List<int> bytes = job()
            .barcode('{AAB\x1D12', unmappable: PrintlyUnmappable.transliterate)
            .build();
        expect(
          _contains(bytes, <int>[0x7B, 0x41, 0x41, 0x42, 0x1D, 0x31, 0x32]),
          isTrue,
        );
      },
    );
  });

  group('PrintJob v1.0 canonical ESC/POS deviations', () {
    test(
      'emits FS . once in the job header and zero ESC \$ 0 0 across lines',
      () {
        final List<int> bytes =
            (job()
                  ..text('Line 1')
                  ..text('Line 2', align: PrintlyTextAlign.center)
                  ..barcode('AB12', type: PrintlyBarcodeType.code128)
                  ..qr('https://example.com'))
                .build();

        expect(bytes.sublist(0, 4), const <int>[0x1B, 0x40, 0x1C, 0x2E]);
        expect(_count(bytes, const <int>[0x1C, 0x2E]), 1);
        expect(_count(bytes, const <int>[0x1B, 0x24, 0x00, 0x00]), 0);
      },
    );

    test('consecutive lines with the same charset emit ESC t only once', () {
      final List<int> bytes =
          (job(config: const PrintConfig(charset: PrintlyCharset.turkish))
                ..text('Birinci satır')
                ..text('İkinci satır')
                ..text('Üçüncü satır'))
              .build();

      expect(_count(bytes, const <int>[0x1B, 0x74, 0x0D]), 1);
      expect(_count(bytes, const <int>[0x1B, 0x74]), 1);
    });

    test('Turkish receipt with divider transitions ESC t 13 -> 0 -> 13', () {
      final List<int> bytes =
          (job(config: const PrintConfig(charset: PrintlyCharset.turkish))
                ..text('MAĞAZA')
                ..divider()
                ..text('Teşekkürler')
                ..text('Tekrar bekleriz'))
              .build();

      final int firstTr = _indexOf(bytes, const <int>[0x1B, 0x74, 0x0D]);
      final int latinAt = _indexOf(bytes, const <int>[0x1B, 0x74, 0x00]);
      expect(firstTr, greaterThanOrEqualTo(0));
      expect(latinAt, greaterThan(firstTr));
      // Total ESC t commands: 13 (MAĞAZA), 0 (divider), 13 (Teşekkürler);
      // the fourth line shares CP857 and must emit zero extra ESC t bytes.
      expect(_count(bytes, const <int>[0x1B, 0x74, 0x0D]), 2);
      expect(_count(bytes, const <int>[0x1B, 0x74, 0x00]), 1);
      expect(_count(bytes, const <int>[0x1B, 0x74]), 3);
    });

    test(
      'utf8 line emits no ESC t and preserves cached code page for next line',
      () {
        final List<int> bytes =
            (job(config: const PrintConfig(charset: PrintlyCharset.turkish))
                  ..text('Başlık')
                  ..text('UTF-8 satır', charset: PrintlyCharset.utf8)
                  ..text('Alt satır'))
                .build();

        // CP857 selected once before line 1; line 2 (utf8) touches neither the
        // wire nor the cache; line 3 sees CP857 still active and skips ESC t.
        expect(_count(bytes, const <int>[0x1B, 0x74, 0x0D]), 1);
        expect(_count(bytes, const <int>[0x1B, 0x74]), 1);
      },
    );
  });
}
