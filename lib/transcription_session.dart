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
/// Inference futures are deliberately not awaited during cleanup: some
/// backends kill their worker without completing an outstanding inference.
/// Its eventual answer, if any, belongs to its original generation only.
class TranscriptionSession {
  TranscriptionSession({
    required TranscriptionBackend backend,
    required void Function(TranscriptionResult) onResult,
    required void Function(Object) onError,
    void Function()? onChanged,
  })  : _backend = backend,
        _onResult = onResult,
        _onError = onError,
        _onChanged = onChanged;

  TranscriptionBackend _backend;
  final void Function(TranscriptionResult) _onResult;
  final void Function(Object) _onError;
  final void Function()? _onChanged;

  /// Includes a backend whose start or stop failed: retain ownership until
  /// a later cleanup actually succeeds, rather than starting a second model.
  TranscriptionBackend? _liveBackend;
  Future<void> _operations = Future<void>.value();
  bool _enabled = false;
  bool _captureActive = false;
  bool _ready = false;
  bool _disposed = false;
  int _generation = 0;
  Object? _inference;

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

  Future<void> _schedule() {
    final request = ++_generation;
    final target = _backend;
    final shouldRun = _enabled && _captureActive;
    _ready = false;
    _inference = null;
    _onChanged?.call();
    _operations = _operations.then((_) => _apply(request, target, shouldRun));
    return _operations;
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
      pending = target.transcribe(window);
    } catch (error) {
      _inferenceFailed(request, target, error);
      return false;
    }
    if (pending == null) return false;

    final inference = Object();
    _inference = inference;
    unawaited(pending.then<void>((result) {
      if (identical(_inference, inference)) _inference = null;
      if (_canPublish(request, target)) _onResult(result);
    }, onError: (Object error, StackTrace stack) {
      if (identical(_inference, inference)) _inference = null;
      _inferenceFailed(request, target, error);
    }));
    return true;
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
