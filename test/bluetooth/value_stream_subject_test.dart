import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:printly/src/bluetooth/value_stream_subject.dart';

void main() {
  group('ValueStreamSubject (pure dart:async BehaviorSubject replacement)', () {
    test('unseeded subject has no value initially and does not emit to early '
        'subscribers until add() is called', () async {
      final ValueStreamSubject<int> subject = ValueStreamSubject<int>();
      expect(subject.hasValue, isFalse);
      expect(() => subject.value, throwsStateError);
      expect(subject.stream.isBroadcast, isTrue);

      final List<int> early = <int>[];
      final StreamSubscription<int> sub = subject.stream.listen(early.add);
      await pumpEventQueue();
      expect(early, isEmpty);

      subject.add(42);
      expect(subject.hasValue, isTrue);
      expect(subject.value, 42);
      await pumpEventQueue();
      expect(early, <int>[42]);

      await sub.cancel();
      await subject.close();
    });

    test('late subscriber receives the latest value immediately', () async {
      final ValueStreamSubject<String> subject = ValueStreamSubject<String>();
      subject
        ..add('first')
        ..add('second');

      final List<String> lateEvents = <String>[];
      final StreamSubscription<String> sub = subject.stream.listen(
        lateEvents.add,
      );
      await pumpEventQueue();

      expect(lateEvents, <String>['second']);

      await sub.cancel();
      await subject.close();
    });

    test('seeded subject exposes value synchronously and replays seed before '
        'subsequent synchronous adds in FIFO order', () async {
      final ValueStreamSubject<int> subject = ValueStreamSubject<int>.seeded(0);
      expect(subject.hasValue, isTrue);
      expect(subject.value, 0);

      final List<int> received = <int>[];
      final StreamSubscription<int> sub = subject.stream.listen(received.add);
      subject
        ..add(1)
        ..add(2);
      await pumpEventQueue();

      expect(received, <int>[0, 1, 2]);
      expect(subject.value, 2);

      await sub.cancel();
      await subject.close();
    });

    test(
      'supports multiple concurrent subscribers and clean cancellation',
      () async {
        final ValueStreamSubject<int> subject = ValueStreamSubject<int>.seeded(
          1,
        );
        final List<int> a = <int>[];
        final List<int> b = <int>[];

        final StreamSubscription<int> subA = subject.stream.listen(a.add);
        final StreamSubscription<int> subB = subject.stream.listen(b.add);
        await pumpEventQueue();

        subject.add(2);
        await pumpEventQueue();
        await subA.cancel();

        subject.add(3);
        await pumpEventQueue();

        expect(a, <int>[1, 2]);
        expect(b, <int>[1, 2, 3]);

        await subB.cancel();
        await subject.close();
      },
    );

    test(
      'onListen fires lazily on first listener, not on stream getter',
      () async {
        int listenCalls = 0;
        final ValueStreamSubject<int> subject = ValueStreamSubject<int>(
          onListen: () => listenCalls++,
        );

        final Stream<int> stream = subject.stream;
        expect(listenCalls, 0);

        final StreamSubscription<int> sub1 = stream.listen((_) {});
        expect(listenCalls, 1);

        final StreamSubscription<int> sub2 = stream.listen((_) {});
        expect(listenCalls, 1);

        await sub1.cancel();
        await sub2.cancel();
        await subject.close();
      },
    );

    test(
      'forwards errors via addError without corrupting cached value',
      () async {
        final ValueStreamSubject<int> subject = ValueStreamSubject<int>.seeded(
          7,
        );
        final List<Object> errors = <Object>[];
        final List<int> values = <int>[];

        final StreamSubscription<int> sub = subject.stream.listen(
          values.add,
          onError: (Object e) => errors.add(e),
        );
        subject.addError(ArgumentError('boom'));
        await pumpEventQueue();

        expect(values, <int>[7]);
        expect(errors.single, isA<ArgumentError>());
        expect(subject.value, 7);

        await sub.cancel();
        await subject.close();
      },
    );

    test(
      'close() marks subject closed, completes listeners, and rejects further '
      'adds with StateError',
      () async {
        final ValueStreamSubject<int> subject = ValueStreamSubject<int>.seeded(
          9,
        );
        bool done = false;
        subject.stream.listen((_) {}, onDone: () => done = true);

        await subject.close();
        await pumpEventQueue();

        expect(subject.isClosed, isTrue);
        expect(done, isTrue);
        expect(() => subject.add(10), throwsStateError);
        expect(() => subject.addError(Exception()), throwsStateError);
      },
    );
  });
}
