import 'dart:async';
import 'dart:isolate';

/// One long-lived background isolate for a scan's pixel work: decoding the
/// photo, shrinking it, and turning patches into model input.
///
/// This replaces a fresh `compute()` isolate per call. A scan used to spawn
/// one per classifier batch and one per segmenter group (about 15 for a
/// 2000 px photo), and each spawn sets up a new heap. The worker starts on
/// first use and shuts down after [idleTimeout] with nothing running and no
/// photo held (see ScanPhoto), so it costs nothing between scans.
class VisionWorker {
  VisionWorker({this.idleTimeout = const Duration(seconds: 30)});

  /// The one the app uses.
  static final VisionWorker shared = VisionWorker();

  final Duration idleTimeout;

  Isolate? _isolate;
  SendPort? _send;
  ReceivePort? _receive;
  Future<void>? _starting;
  Timer? _idle;
  var _nextId = 0;
  final _pending = <int, Completer<Object?>>{};

  /// Photos decoded and kept inside the worker (ScanPhoto); the worker stays
  /// up while any are held.
  var _held = 0;

  bool get isRunning => _isolate != null;

  /// Runs [task] on the worker and returns its result. [task] must only
  /// capture sendable values: build it in a top-level function (see
  /// [onVisionWorker]) so it cannot capture `this` or a model session.
  Future<R> run<R>(FutureOr<R> Function() task) async {
    _idle?.cancel();
    await (_starting ??= _start());
    final id = _nextId++;
    final done = Completer<Object?>();
    _pending[id] = done;
    _send!.send((id, task));
    try {
      return (await done.future) as R;
    } finally {
      _scheduleIdle();
    }
  }

  void hold() {
    _held++;
    _idle?.cancel();
  }

  void unhold() {
    if (_held > 0) _held--;
    _scheduleIdle();
  }

  Future<void> _start() async {
    final receive = ReceivePort();
    _receive = receive;
    final ready = Completer<SendPort>();
    receive.listen((message) {
      if (message is SendPort) {
        ready.complete(message);
        return;
      }
      final (int id, bool ok, Object? value) = message as (int, bool, Object?);
      final done = _pending.remove(id);
      if (done == null) return;
      if (ok) {
        done.complete(value);
      } else {
        final (String error, String stack) = value as (String, String);
        done.completeError(RemoteError(error, stack));
      }
    });
    _isolate = await Isolate.spawn(_workerMain, receive.sendPort, debugName: 'vision-worker');
    _send = await ready.future;
  }

  void _scheduleIdle() {
    _idle?.cancel();
    if (_pending.isNotEmpty || _held > 0 || _isolate == null) return;
    _idle = Timer(idleTimeout, shutdown);
  }

  /// Stops the worker now. Anything still waiting fails.
  void shutdown() {
    _idle?.cancel();
    _isolate?.kill(priority: Isolate.immediate);
    _receive?.close();
    _isolate = null;
    _send = null;
    _receive = null;
    _starting = null;
    _held = 0;
    for (final p in _pending.values) {
      p.completeError(StateError('Vision worker stopped'));
    }
    _pending.clear();
  }
}

/// Drop-in for `compute(fn, arg)` that runs on [VisionWorker.shared].
/// Top-level, so the closure holds only [fn] and [arg].
Future<R> onVisionWorker<Q, R>(FutureOr<R> Function(Q) fn, Q arg, {VisionWorker? worker}) =>
    (worker ?? VisionWorker.shared).run(() => fn(arg));

void _workerMain(SendPort reply) {
  final port = ReceivePort();
  reply.send(port.sendPort);
  port.listen((message) async {
    final (int id, FutureOr<Object?> Function() task) = message as (int, FutureOr<Object?> Function());
    try {
      reply.send((id, true, await task()));
    } catch (e, st) {
      reply.send((id, false, ('$e', '$st')));
    }
  });
}
