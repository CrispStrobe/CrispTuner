import 'dart:typed_data';

import 'audio_service_stub.dart';

/// Logical microphone state. A stop takes effect here before platform
/// cleanup finishes, so queued audio cannot revive a stopped session.
enum CaptureStatus { idle, starting, listening, permissionDenied, failed }

/// Serializes microphone ownership and gives each request its own identity.
///
/// Permission prompts and platform startup cannot always be cancelled. A
/// newer request invalidates their callbacks immediately; once the pending
/// operation settles, its resources are cleaned up before the next start.
class CaptureSession {
  final AudioService _service;
  final void Function(Uint8List) _onData;
  final void Function()? _onChanged;

  CaptureStatus _status = CaptureStatus.idle;
  bool _requested = false;
  bool _isDisposed = false;
  int _generation = 0;
  bool _needsStop = false;
  Future<void> _operations = Future<void>.value();
  Future<void>? _disposal;

  CaptureSession({
    required AudioService service,
    required void Function(Uint8List) onData,
    void Function()? onChanged,
  })  : _service = service,
        _onData = onData,
        _onChanged = onChanged;

  CaptureStatus get status => _status;
  bool get requested => _requested;
  bool get isListening => _status == CaptureStatus.listening;
  int get generation => _generation;
  bool get isDisposed => _isDisposed;

  /// Whether this identity still belongs to the requested capture session.
  bool isCurrent(int generation) => _requested && _matches(generation);

  bool _matches(int generation) => !_isDisposed && generation == _generation;

  /// Request capture, replacing any previous session or pending start.
  /// Initial audio may arrive before the platform's start future resolves.
  Future<void> start({String? deviceId}) {
    if (_isDisposed) return Future<void>.value();
    final generation = ++_generation;
    _requested = true;
    _status = CaptureStatus.starting;
    final operation = _enqueue(() => _start(generation, deviceId));
    _onChanged?.call();
    return operation;
  }

  Future<void> _start(int generation, String? deviceId) async {
    if (!isCurrent(generation)) return;
    // A replacement start owns the microphone only after the old stream
    // closes. A failed close remains retryable on the next request.
    final stopped = await _stopPlatform();
    if (!isCurrent(generation)) return;
    if (!stopped) {
      _fail(generation);
      return;
    }
    try {
      final permitted = await _service.hasPermission();
      if (!isCurrent(generation)) return;
      if (!permitted) {
        _requested = false;
        _status = CaptureStatus.permissionDenied;
        _onChanged?.call();
        return;
      }
      var selectedDevice = deviceId;
      if (selectedDevice != null) {
        // A selected USB/Bluetooth input may have disappeared since the
        // settings list was shown. Use the default rather than repeatedly
        // failing the browser's exact-device constraint for a stale ID.
        final devices = await _service.listInputDevices();
        if (!isCurrent(generation)) return;
        if (!devices.any((device) => device.id == selectedDevice)) {
          selectedDevice = null;
        }
      }
      // Startup can acquire resources and then throw. Mark them as needing
      // cleanup before calling it, including a synchronous exception.
      _needsStop = true;
      int? lowByte;
      await _service.startListening((data) {
        if (!isCurrent(generation) || data.isEmpty) return;
        var complete = data;
        if (lowByte case final first?) {
          complete = Uint8List(data.length + 1)
            ..[0] = first
            ..setRange(1, data.length + 1, data);
        }
        final count = complete.length & ~1;
        // This byte can only be completed by the same microphone generation.
        // On stop or replacement the queued callback and its tail are stale.
        lowByte = count < complete.length ? complete.last : null;
        if (count != 0) {
          _onData(count == complete.length
              ? complete
              : Uint8List.sublistView(complete, 0, count));
        }
      }, deviceId: selectedDevice);
      if (!isCurrent(generation)) {
        await _stopPlatform();
        return;
      }
      _status = CaptureStatus.listening;
      _onChanged?.call();
    } catch (_) {
      await _stopPlatform();
      _fail(generation);
    }
  }

  /// Stop accepting audio immediately, then release the platform stream.
  Future<void> stop() {
    if (_isDisposed) return _disposal ?? Future<void>.value();
    final generation = ++_generation;
    _requested = false;
    _status = CaptureStatus.idle;
    final operation = _enqueue(() async {
      final stopped = await _stopPlatform();
      if (!stopped) _fail(generation);
    });
    _onChanged?.call();
    return operation;
  }

  /// Permanently cancel requests, then dispose after pending platform work.
  /// No change notification is sent during disposal.
  Future<void> dispose() {
    if (_disposal case final pending?) return pending;
    _isDisposed = true;
    ++_generation;
    _requested = false;
    _status = CaptureStatus.idle;
    return _disposal = _enqueue(() async {
      await _stopPlatform();
      try {
        _service.dispose();
      } catch (_) {
        // Disposal is terminal. Audio callbacks are already invalidated,
        // even when a platform fails to release its own resources.
      }
    });
  }

  Future<bool> _stopPlatform() async {
    if (!_needsStop) return true;
    try {
      await _service.stopListening();
      _needsStop = false;
      return true;
    } catch (_) {
      return false;
    }
  }

  void _fail(int generation) {
    if (!_matches(generation)) return;
    _requested = false;
    _status = CaptureStatus.failed;
    _onChanged?.call();
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    final pending = _operations.then((_) => operation());
    // A caller's notification exception must not prevent later cleanup.
    _operations = pending.catchError((Object _, StackTrace __) {});
    return pending;
  }
}
