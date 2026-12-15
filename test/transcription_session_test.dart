import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/transcription.dart';
import 'package:flutter_tuner/transcription_backend.dart';
import 'package:flutter_tuner/transcription_session.dart';

class _Backend implements TranscriptionBackend {
  _Backend(this.id, {List<String>? events}) : events = events ?? [];

  @override
  final String id;
  final List<String> events;
  Future<void> Function()? onStart;
  Future<void> Function()? onStop;
  Object? inferenceError;
  bool refuseInference = false;
  bool running = false;
  final inferences = <Completer<TranscriptionResult>>[];

  @override
  String get displayName => id;
  @override
  bool get isAvailable => true;
  @override
  int get inputSampleRate => 22050;
  @override
  int get windowSamples => 4;
  @override
  bool get isRunning => running;

  @override
  Future<void> start() async {
    events.add('$id start');
    await onStart?.call();
    running = true;
  }

  @override
  Future<void> stop() async {
    events.add('$id stop');
    await onStop?.call();
    running = false;
  }

  @override
  Future<TranscriptionResult>? transcribe(Float64List window) {
    if (inferenceError case final error?) throw error;
    if (refuseInference) return null;
    final result = Completer<TranscriptionResult>();
    inferences.add(result);
    return result.future;
  }
}

const _oldResult = TranscriptionResult(
    [TranscribedNote(48, 0.9, 0.8)], Duration(milliseconds: 12));
const _newResult = TranscriptionResult(
    [TranscribedNote(55, 0.9, 0.8)], Duration(milliseconds: 12));

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _Backend backend;
  late TranscriptionSession session;
  late List<TranscriptionResult> results;
  late List<Object> errors;
  late int changes;
  final window = Float64List(4);

  setUp(() {
    backend = _Backend('first');
    results = [];
    errors = [];
    changes = 0;
    session = TranscriptionSession(
      backend: backend,
      onResult: results.add,
      onError: errors.add,
      onChanged: () => changes++,
    );
  });

  tearDown(() async => session.dispose());

  Future<void> start() async {
    await session.setEnabled(true);
    await session.setCaptureActive(true);
    expect(session.isReady, isTrue);
  }

  test('the mode stays selected while capture is off and releases its worker',
      () async {
    await session.setEnabled(true);
    expect(session.enabled, isTrue);
    expect(session.isReady, isFalse);
    expect(backend.events, isEmpty);
    expect(session.transcribe(window), isFalse);

    await session.setCaptureActive(true);
    expect(session.transcribe(window), isTrue);
    backend.inferences.single.complete(_newResult);
    await _settle();
    expect(results, [_newResult]);

    final stopped = session.setCaptureActive(false);
    expect(session.enabled, isTrue);
    expect(session.isReady, isFalse);
    expect(session.transcribe(window), isFalse);
    await stopped;
    expect(backend.running, isFalse);
    expect(backend.events, ['first start', 'first stop']);
  });

  test('disabling during startup cannot later turn the mode back on', () async {
    final ready = Completer<void>();
    backend.onStart = () => ready.future;
    await session.setCaptureActive(true);
    final started = session.setEnabled(true);
    await _settle();
    final stopped = session.setEnabled(false);
    expect(session.enabled, isFalse);
    ready.complete();
    await Future.wait([started, stopped]);
    expect(session.isReady, isFalse);
    expect(backend.running, isFalse);
    expect(backend.events, ['first start', 'first stop']);
    expect(errors, isEmpty);
  });

  test('disable invalidates answers before asynchronous shutdown finishes',
      () async {
    await start();
    session.transcribe(window);
    final stopped = Completer<void>();
    backend.onStop = () => stopped.future;
    final disabling = session.setEnabled(false);
    backend.inferences.single.completeError(StateError('late worker error'));
    await _settle();
    expect(session.enabled, isFalse);
    expect(session.isReady, isFalse);
    expect(errors, isEmpty);
    expect(results, isEmpty);
    stopped.complete();
    await disabling;
    expect(backend.running, isFalse);
  });

  for (final oldFails in [false, true]) {
    test('capture restart ignores an old ${oldFails ? 'error' : 'answer'}',
        () async {
      await start();
      expect(session.transcribe(window), isTrue);
      final old = backend.inferences.single;
      final stop = session.setCaptureActive(false);
      final restart = session.setCaptureActive(true);
      await Future.wait([stop, restart]);
      expect(session.transcribe(window), isTrue);
      backend.inferences.last.complete(_newResult);
      await _settle();

      if (oldFails) {
        old.completeError(StateError('old capture failed'));
      } else {
        old.complete(_oldResult);
      }
      await _settle();
      expect(results, [_newResult]);
      expect(errors, isEmpty);
      expect(session.enabled, isTrue);
      expect(session.isReady, isTrue);
      expect(backend.events, ['first start', 'first stop', 'first start']);
    });
  }

  for (final oldFails in [false, true]) {
    test('backend replacement ignores an old ${oldFails ? 'error' : 'answer'}',
        () async {
      await start();
      session.transcribe(window);
      final old = backend.inferences.single;
      final next = _Backend('next', events: backend.events);
      await session.replaceBackend(next);
      expect(session.backend, same(next));
      expect(session.enabled, isTrue);
      expect(session.transcribe(window), isTrue);
      next.inferences.single.complete(_newResult);
      if (oldFails) {
        old.completeError(StateError('old backend failed'));
      } else {
        old.complete(_oldResult);
      }
      await _settle();
      expect(results, [_newResult]);
      expect(errors, isEmpty);
      expect(backend.running, isFalse);
      expect(next.running, isTrue);
      expect(backend.events, ['first start', 'first stop', 'next start']);
    });
  }

  test('replacement waits for old cleanup and superseded models never start',
      () async {
    await start();
    final stopped = Completer<void>();
    backend.onStop = () => stopped.future;
    final next = _Backend('next', events: backend.events);
    final latest = _Backend('latest', events: backend.events);
    final replacing = session.replaceBackend(next);
    await _settle();
    final replacedAgain = session.replaceBackend(latest);
    expect(next.running, isFalse);
    expect(latest.running, isFalse);
    stopped.complete();
    await Future.wait([replacing, replacedAgain]);
    expect(backend.events, ['first start', 'first stop', 'latest start']);
    expect(session.backend, same(latest));
    expect(latest.running, isTrue);
  });

  test('disposal waits for late startup, releases it and sends no callbacks',
      () async {
    final ready = Completer<void>();
    backend.onStart = () => ready.future;
    await session.setCaptureActive(true);
    final started = session.setEnabled(true);
    await _settle();
    final changesBeforeDispose = changes;
    final disposed = session.dispose();
    expect(session.isDisposed, isTrue);
    expect(session.isReady, isFalse);
    expect(session.enabled, isFalse);
    ready.complete();
    await Future.wait([started, disposed]);
    expect(backend.running, isFalse);
    expect(backend.events, ['first start', 'first stop']);
    expect(changes, changesBeforeDispose);
    expect(errors, isEmpty);
    await session.setEnabled(true);
    await session.setCaptureActive(true);
    expect(backend.running, isFalse);
  });

  test('disposal does not wait for inference and ignores its eventual error',
      () async {
    await start();
    session.transcribe(window);
    await session.dispose();
    expect(backend.running, isFalse);
    backend.inferences.single.completeError(StateError('worker was stopped'));
    await _settle();
    expect(errors, isEmpty);
    expect(results, isEmpty);
  });

  test('shutdown failure during disposal cannot notify a disposed listener',
      () async {
    await start();
    backend.onStop = () async => throw StateError('shutdown failed');
    final changesBeforeDispose = changes;
    await session.dispose();
    expect(session.isDisposed, isTrue);
    expect(session.isReady, isFalse);
    expect(session.transcribe(window), isFalse);
    expect(changes, changesBeforeDispose);
    expect(errors, isEmpty);
  });

  test('busy inference is dropped and a later window can still run', () async {
    await start();
    backend.refuseInference = true;
    expect(session.transcribe(window), isFalse);
    backend.refuseInference = false;
    expect(session.transcribe(window), isTrue);
    expect(session.transcribe(window), isFalse);
    expect(backend.inferences, hasLength(1));
    backend.inferences.single.complete(_oldResult);
    await _settle();
    expect(session.transcribe(window), isTrue);
    backend.inferences.last.complete(_newResult);
    await _settle();
    expect(results, [_oldResult, _newResult]);
  });

  test('finishing archives pending, recovery and tail windows in order',
      () async {
    await start();
    expect(session.transcribe(window), isTrue);
    final archived = <(TranscriptionResult, int?)>[];
    final finished = session.finishCapture(
      windows: [window, window, window],
      onArchived: (result, index) => archived.add((result, index)),
    );
    expect(session.transcribe(window), isFalse);
    expect(backend.inferences, hasLength(1));
    backend.inferences.first.complete(_oldResult);
    await _settle();
    expect(backend.inferences, hasLength(2));
    backend.inferences.last.complete(_newResult);
    await _settle();
    expect(backend.inferences, hasLength(3));
    backend.inferences.last.complete(_oldResult);
    await _settle();
    expect(backend.inferences, hasLength(4));
    backend.inferences.last.complete(_newResult);
    await finished;
    expect(archived, [
      (_oldResult, null),
      (_newResult, 0),
      (_oldResult, 1),
      (_newResult, 2),
    ]);
    expect(results, isEmpty);
    expect(backend.running, isFalse);
  });

  test('finishing times out without waiting for a stuck backend reply',
      () async {
    await start();
    expect(session.transcribe(window), isTrue);
    final archived = <TranscriptionResult>[];
    await session.finishCapture(
      windows: [window, window],
      budget: const Duration(milliseconds: 5),
      onArchived: (result, _) => archived.add(result),
    );
    expect(backend.inferences, hasLength(1));
    expect(backend.running, isFalse);
    backend.inferences.single.complete(_oldResult);
    await _settle();
    expect(archived, isEmpty);
    expect(results, isEmpty);
  });

  for (final synchronous in [false, true]) {
    test(
        'a current ${synchronous ? 'synchronous' : 'async'} failure stops mode',
        () async {
      await start();
      final failure = StateError('inference failed');
      if (synchronous) backend.inferenceError = failure;
      expect(session.transcribe(window), !synchronous);
      if (!synchronous) backend.inferences.single.completeError(failure);
      await _settle();
      expect(session.enabled, isFalse);
      expect(session.isReady, isFalse);
      expect(backend.running, isFalse);
      expect(errors, [same(failure)]);
      expect(results, isEmpty);
    });
  }

  test('failed startup is cleaned and can be retried', () async {
    final failure = StateError('model load failed');
    backend.onStart = () async => throw failure;
    await session.setCaptureActive(true);
    await session.setEnabled(true);
    expect(session.enabled, isFalse);
    expect(session.isReady, isFalse);
    expect(backend.events, ['first start', 'first stop']);
    expect(errors, [same(failure)]);

    backend.onStart = null;
    await session.setEnabled(true);
    expect(session.isReady, isTrue);
  });

  test('a cancelled startup failure cannot disable a newer request', () async {
    final ready = Completer<void>();
    backend.onStart = () => ready.future;
    await session.setCaptureActive(true);
    final started = session.setEnabled(true);
    await _settle();
    final stopped = session.setEnabled(false);
    ready.completeError(StateError('cancelled startup'));
    await Future.wait([started, stopped]);
    expect(errors, isEmpty);
    expect(session.enabled, isFalse);
    expect(backend.running, isFalse);
  });

  test('a failed stop retains ownership until a later retry can release it',
      () async {
    await start();
    final failure = StateError('worker shutdown failed');
    backend.onStop = () async => throw failure;
    final next = _Backend('next', events: backend.events);
    await session.replaceBackend(next);
    expect(session.enabled, isFalse);
    expect(session.isReady, isFalse);
    expect(next.running, isFalse);
    expect(errors, [same(failure)]);

    backend.onStop = null;
    await session.setEnabled(true);
    expect(backend.running, isFalse);
    expect(next.running, isTrue);
    expect(session.isReady, isTrue);
  });
}
