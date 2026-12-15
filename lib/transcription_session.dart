import 'dart:async';
import 'dart:typed_data';

import 'transcription.dart';
import 'transcription_backend.dart';

/// Owns the live model across microphone, mode and backend changes.
///
/// [enabled] records the player's choice even while capture is stopped. A
/// worker only runs while both that choice and capture are active. Every
/// change invalidates pending answers immediately, before asynchronous
/// cleanup; platform start/stop calls themselves are serialized. Restarting
/// capture therefore also resets the backend's note-tracking history.
///
/// Ordinary cleanup does not wait for inference. An explicit take finish
/// can briefly drain pending and buffered windows for review.
class TranscriptionSession {
  TranscriptionSession({
    required TranscriptionBackend backend,
    required void Function(TranscriptionResult) onResult,
    required void Function(Object) onError,
    void Function()? onChanged,
    bool Function()? wantsBasicPitchTrace,
    bool Function()? wantsBasicPitchNoteHeads,
  })  : _backend = backend,
        _onResult = onResult,
        _onError = onError,
        _onChanged = onChanged,
        _wantsBasicPitchTrace = wantsBasicPitchTrace,
        _wantsBasicPitchNoteHeads = wantsBasicPitchNoteHeads;

  TranscriptionBackend _backend;
  final void Function(TranscriptionResult) _onResult;
  final void Function(Object) _onError;
  final void Function()? _onChanged;
  final bool Function()? _wantsBasicPitchTrace;
  final bool Function()? _wantsBasicPitchNoteHeads;

  /// Includes a backend whose start or stop failed: retain ownership until
  /// a later cleanup actually succeeds, rather than starting a second model.
  TranscriptionBackend? _liveBackend;
  Future<void> _operations = Future<void>.value();
  bool _enabled = false;
  bool _captureActive = false;
  bool _ready = false;
  bool _disposed = false;
  int _generation = 0;
  Future<TranscriptionResult>? _inference;
  Completer<TranscriptionResult?>? _cancelDrain;

  TranscriptionBackend get backend => _backend;
  bool get enabled => _enabled;
  bool get isReady => _ready;
  bool get isDisposed => _disposed;
  int get generation => _generation;

  Future<void> setEnabled(bool value) {
    if (_disposed || value == _enabled) return _operations;
    _enabled = value;
    return _schedule();
  }

  Future<void> setCaptureActive(bool value) {
    if (_disposed || value == _captureActive) return _operations;
    _captureActive = value;
    return _schedule();
  }

  /// Stop the old backend before starting its replacement, preserving the
  /// current mode and capture choices. Superseded replacements never start.
  Future<void> replaceBackend(TranscriptionBackend value) {
    if (_disposed || identical(value, _backend)) return _operations;
    _backend = value;
    return _schedule();
  }

  Future<void> _schedule({Future<void> Function(int)? beforeStop}) {
    _abortDrain();
    final request = ++_generation;
    final target = _backend;
    final shouldRun = _enabled && _captureActive;
    _ready = false;
    _inference = null;
    _onChanged?.call();
    _operations = _operations.then((_) async {
      if (_isCurrent(request) && beforeStop != null) await beforeStop(request);
      await _apply(request, target, shouldRun);
    });
    return _operations;
  }

  /// Stops live publication immediately and drains [windows] in capture
  /// order within one budget. [onArchived] receives the window index, or
  /// null for the result of the inference already in flight.
  Future<void> finishCapture({
    required List<Float64List> windows,
    required void Function(TranscriptionResult, int? index) onArchived,
    Duration budget = const Duration(seconds: 3),
  }) {
    if (!_captureActive || !_ready) return setCaptureActive(false);
    final pending = _inference;
    if (pending == null && windows.isEmpty) return setCaptureActive(false);
    final target = _backend;
    final cancel = Completer<TranscriptionResult?>();
    _captureActive = false;
    final operation = _schedule(beforeStop: (request) async {
      final clock = Stopwatch()..start();
      Future<bool> archive(Future<TranscriptionResult> work, int? index) async {
        final result =
            await Future.any<TranscriptionResult?>([work, cancel.future])
                .timeout(budget - clock.elapsed, onTimeout: () => null);
        if (result == null || !_isCurrent(request)) return false;
        onArchived(result, index);
        return true;
      }

      try {
        if (pending != null && !await archive(pending, null)) return;
        for (var index = 0; index < windows.length; index++) {
          if (!_isCurrent(request) || clock.elapsed >= budget) return;
          final work = _transcribe(target, windows[index]);
          if (work == null || !await archive(work, index)) return;
        }
      } catch (_) {
        // The review keeps its prior coverage if the final inference fails.
      } finally {
        if (identical(_cancelDrain, cancel)) _cancelDrain = null;
      }
    });
    _cancelDrain = cancel;
    return operation;
  }

  void _abortDrain() {
    _cancelDrain?.complete(null);
    _cancelDrain = null;
  }

  bool _isCurrent(int request) => !_disposed && request == _generation;

  bool _canPublish(int request, TranscriptionBackend target) =>
      _isCurrent(request) &&
      _enabled &&
      _captureActive &&
      _ready &&
      identical(target, _backend);

  Future<void> _apply(
      int request, TranscriptionBackend target, bool shouldRun) async {
    if (!_isCurrent(request)) return;
    try {
      await _stopLiveBackend();
    } catch (error) {
      _failCurrent(request, error);
      return;
    }
    if (!_isCurrent(request) || !shouldRun) return;

    // Own partial startup too, so both a failed and a cancelled start are
    // cleaned before the next queued operation can touch another worker.
    _liveBackend = target;
    try {
      await target.start();
    } catch (error) {
      await _cleanup();
      _failCurrent(request, error);
      return;
    }
    if (!_isCurrent(request)) {
      await _cleanup();
      return;
    }
    _ready = true;
    _onChanged?.call();
  }

  Future<void> _stopLiveBackend() async {
    final live = _liveBackend;
    if (live == null) return;
    await live.stop();
    _liveBackend = null;
  }

  Future<void> _cleanup() async {
    try {
      await _stopLiveBackend();
    } catch (_) {
      // Keep ownership for the next operation to retry. An error from a
      // superseded start or disposal must not disable the new session.
    }
  }

  void _failCurrent(int request, Object error) {
    if (!_isCurrent(request)) return;
    _enabled = false;
    _ready = false;
    _inference = null;
    ++_generation;
    _onChanged?.call();
    _onError(error);
  }

  /// Submit one live window, retaining the backend's drop-while-busy policy.
  /// Returns false while stopped, starting, busy, or after a synchronous
  /// backend failure. Only an answer from the current session is published.
  bool transcribe(Float64List window) {
    final request = _generation;
    final target = _backend;
    if (!_canPublish(request, target) || _inference != null) return false;

    final Future<TranscriptionResult>? pending;
    try {
      pending = _transcribe(target, window);
    } catch (error) {
      _inferenceFailed(request, target, error);
      return false;
    }
    if (pending == null) return false;

    _inference = pending;
    unawaited(pending.then<void>((result) {
      if (identical(_inference, pending)) _inference = null;
      if (_canPublish(request, target)) _onResult(result);
    }, onError: (Object error, StackTrace stack) {
      if (identical(_inference, pending)) _inference = null;
      _inferenceFailed(request, target, error);
    }));
    return true;
  }

  Future<TranscriptionResult>? _transcribe(
      TranscriptionBackend target, Float64List window) {
    if (target is BasicPitchTraceBackend) {
      return target.transcribe(window,
          includeActivations: _wantsBasicPitchTrace?.call() == true,
          includeNoteHeads: _wantsBasicPitchNoteHeads?.call() == true);
    }
    return target.transcribe(window);
  }

  void _inferenceFailed(
      int request, TranscriptionBackend target, Object error) {
    if (!_canPublish(request, target)) return;
    _enabled = false;
    // Invalidate immediately and release the failed worker through the same
    // queue used by all other lifecycle operations.
    unawaited(_schedule());
    _onError(error);
  }

  /// Invalidate callbacks immediately, then release any pending/active
  /// worker. No state notifications or error callbacks follow disposal.
  Future<void> dispose() {
    if (_disposed) return _operations;
    _abortDrain();
    _disposed = true;
    _enabled = false;
    _captureActive = false;
    _ready = false;
    _inference = null;
    ++_generation;
    _operations = _operations.then((_) => _cleanup());
    return _operations;
  }
}
