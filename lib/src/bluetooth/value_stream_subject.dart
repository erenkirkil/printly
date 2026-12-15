import 'dart:async';

/// Pure-Dart broadcast stream controller that caches its most recently added
/// value and replays it to every new subscriber.
///
/// Replaces `rxdart`'s `BehaviorSubject` inside the Bluetooth controllers so
/// `printly` carries no reactive-streams dependency while preserving the exact
/// broadcast, microtask-timing, latest-value replay, and synchronous snapshot
/// contract:
/// - [ValueStreamSubject] starts with no cached value ([hasValue] is `false`);
///   early subscribers receive nothing until the first [add], while subscribers
///   attaching after at least one [add] immediately receive the latest value.
/// - [ValueStreamSubject.seeded] starts with an initial [value] ([hasValue] is
///   `true`) that is replayed to every subscriber upon listening.
/// - [onListen] is invoked lazily when the first listener attaches to [stream]
///   (reading the [stream] getter alone does not trigger it).
final class ValueStreamSubject<T> {
  /// Creates an unseeded subject whose [hasValue] is initially `false`.
  ValueStreamSubject({void Function()? onListen})
    : this._(null, false, onListen);

  /// Creates a subject pre-populated with [seed] ([hasValue] is `true`).
  ValueStreamSubject.seeded(T seed, {void Function()? onListen})
    : this._(seed, true, onListen);

  ValueStreamSubject._(this._value, this._hasValue, this._onListen) {
    _live = StreamController<T>.broadcast(
      onListen: () {
        if (!_didFireOnListen) {
          _didFireOnListen = true;
          _onListen?.call();
        }
      },
    );
  }

  final void Function()? _onListen;
  late final StreamController<T> _live;

  T? _value;
  bool _hasValue;
  bool _didFireOnListen = false;

  late final Stream<T> _stream = Stream<T>.multi((
    MultiStreamController<T> client,
  ) {
    if (_hasValue) {
      client.addSync(_value as T);
    }
    if (_live.isClosed) {
      client.closeSync();
      return;
    }

    final StreamSubscription<T> sub = _live.stream.listen(
      client.addSync,
      onError: client.addErrorSync,
      onDone: client.closeSync,
    );
    client.onCancel = sub.cancel;
  }, isBroadcast: true);

  /// Broadcast stream that replays the latest [value] (when [hasValue] is
  /// `true`) to each new listener before forwarding subsequent live events.
  Stream<T> get stream => _stream;

  /// Whether a seed or at least one [add] value is currently cached.
  bool get hasValue => _hasValue;

  /// Synchronous snapshot of the most recently cached value.
  ///
  /// Throws [StateError] when [hasValue] is `false`.
  T get value {
    if (!_hasValue) {
      throw StateError('ValueStreamSubject has no value yet.');
    }
    return _value as T;
  }

  /// Whether [close] has been called on this subject.
  bool get isClosed => _live.isClosed;

  /// Caches [event] as the latest [value] and broadcasts it to all active
  /// listeners in FIFO order.
  ///
  /// Throws [StateError] if [isClosed] is `true`.
  void add(T event) {
    if (_live.isClosed) {
      throw StateError('Cannot add event after ValueStreamSubject is closed.');
    }
    _value = event;
    _hasValue = true;
    _live.add(event);
  }

  /// Forwards [error] to all active listeners without altering [value].
  ///
  /// Throws [StateError] if [isClosed] is `true`.
  void addError(Object error, [StackTrace? stackTrace]) {
    if (_live.isClosed) {
      throw StateError('Cannot add error after ValueStreamSubject is closed.');
    }
    _live.addError(error, stackTrace);
  }

  /// Marks this subject closed and closes all active listener subscriptions.
  ///
  /// Safe to call more than once.
  Future<void> close() async {
    if (_live.isClosed) return;
    await _live.close();
  }
}
