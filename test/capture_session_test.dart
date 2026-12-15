import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/audio_service_stub.dart';
import 'package:flutter_tuner/capture_session.dart';

/// A microphone whose permission, opening and closing can finish late.
/// It deliberately keeps old callbacks callable to model platform queues.
class _DeferredMicrophone implements AudioService {
  Completer<bool>? permissionGate;
  Completer<List<AudioInputDevice>>? enumerationGate;
  Completer<void>? startGate;
  Completer<void>? stopGate;
  bool permitted = true;
  Object? permissionError;
  Object? startError;
  Object? stopError;
  void Function()? duringStart;
  List<AudioInputDevice> availableDevices = const [];

  final callbacks = <Function(Uint8List)>[];
  final devices = <String?>[];
  final events = <String>[];
  int permissionCalls = 0;
  int enumerationCalls = 0;
  int startCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;
  int overlappingStarts = 0;
  bool active = false;

  @override
  Future<void> init() async {}

  @override
  Future<bool> hasPermission() async {
    permissionCalls++;
    events.add('permission');
    if (permissionError case final error?) throw error;
    final pending = permissionGate;
    if (pending != null) return pending.future;
    return permitted;
  }

  @override
  Future<List<AudioInputDevice>> listInputDevices() async {
    enumerationCalls++;
    events.add('devices');
    final pending = enumerationGate;
    if (pending != null) return pending.future;
    return availableDevices;
  }

  @override
  Future<void> startListening(
    Function(Uint8List) onData, {
    String? deviceId,
  }) async {
    if (active) overlappingStarts++;
    active = true;
    startCalls++;
    events.add('start');
    callbacks.add(onData);
    devices.add(deviceId);
    duringStart?.call();
    await startGate?.future;
    if (startError case final error?) throw error;
  }

  void emit(int callback, int value) =>
      callbacks[callback](Uint8List.fromList([value, 0]));

  @override
  Future<void> stopListening() async {
    stopCalls++;
    events.add('stop');
    await stopGate?.future;
    if (stopError case final error?) throw error;
    active = false;
  }

  @override
  void dispose() {
    disposeCalls++;
    events.add('dispose');
    active = false;
  }
}

// Drain queued microtasks without relying on microphone or wall-clock timing.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'stop immediately cancels a start that has not reached the microphone',
    () async {
      final microphone = _DeferredMicrophone();
      final session = CaptureSession(service: microphone, onData: (_) {});

      final starting = session.start();
      final generation = session.generation;
      expect(session.status, CaptureStatus.starting);
      expect(session.requested, isTrue);
      expect(session.isCurrent(generation), isTrue);
      final stopping = session.stop();

      expect(session.status, CaptureStatus.idle);
      expect(session.requested, isFalse);
      expect(session.isListening, isFalse);
      expect(session.generation, greaterThan(generation));
      expect(session.isCurrent(generation), isFalse);
      expect(session.isCurrent(session.generation), isFalse);
      await Future.wait([starting, stopping]);
      expect(microphone.startCalls, 0);
      await session.dispose();
    },
  );

  test(
    'the first audio during startup reaches the selected device session',
    () async {
      final microphone = _DeferredMicrophone()
        ..startGate = Completer<void>()
        ..availableDevices = const [
          AudioInputDevice(id: 'external-microphone', label: 'External mic'),
        ];
      final received = <int>[];
      final states = <CaptureStatus>[];
      late CaptureSession session;
      session = CaptureSession(
        service: microphone,
        onData: (data) => received.add(data.first),
        onChanged: () => states.add(session.status),
      );
      microphone.duringStart = () => microphone.emit(0, 7);

      final starting = session.start(deviceId: 'external-microphone');
      await _settle();
      expect(microphone.devices, ['external-microphone']);
      expect(received, [7]);
      expect(session.status, CaptureStatus.starting);
      microphone.startGate!.complete();
      await starting;
      expect(session.isListening, isTrue);
      expect(states, [CaptureStatus.starting, CaptureStatus.listening]);
      await session.dispose();
    },
  );

  test('split PCM samples stay with their microphone generation', () async {
    final microphone = _DeferredMicrophone();
    final received = <int>[];
    final session = CaptureSession(
      service: microphone,
      onData: received.addAll,
    );
    void send(int callback, List<int> bytes) =>
        microphone.callbacks[callback](Uint8List.fromList(bytes));

    await session.start();
    send(0, [0x34]);
    send(0, []);
    expect(received, isEmpty);
    send(0, [0x12, 0xff, 0x7f, 0x99]);
    expect(received, [0x34, 0x12, 0xff, 0x7f]);

    await session.start();
    send(0, [0xee]); // Late packet from the replaced stream.
    send(1, [0x00, 0x80]);
    expect(received, [0x34, 0x12, 0xff, 0x7f, 0x00, 0x80]);
    await session.dispose();
  });

  test(
    'permission granted after cancellation does not open the microphone',
    () async {
      final microphone = _DeferredMicrophone()
        ..permissionGate = Completer<bool>();
      final session = CaptureSession(service: microphone, onData: (_) {});
      final starting = session.start();
      await _settle();
      expect(microphone.permissionCalls, 1);

      final stopping = session.stop();
      microphone.permissionGate!.complete(true);
      await Future.wait([starting, stopping]);
      expect(microphone.startCalls, 0);
      expect(session.status, CaptureStatus.idle);
      await session.dispose();
    },
  );

  test('an unplugged selected microphone falls back to the default input',
      () async {
    final microphone = _DeferredMicrophone()
      ..availableDevices = const [
        AudioInputDevice(id: 'built-in', label: 'Built-in microphone'),
      ];
    final session = CaptureSession(service: microphone, onData: (_) {});
    await session.start(deviceId: 'unplugged-usb-microphone');
    expect(microphone.devices, [null]);
    expect(microphone.enumerationCalls, 1);
    expect(session.isListening, isTrue);
    await session.dispose();
  });

  test('cancellation while enumerating devices never opens the selected input',
      () async {
    final microphone = _DeferredMicrophone()
      ..enumerationGate = Completer<List<AudioInputDevice>>();
    final session = CaptureSession(service: microphone, onData: (_) {});
    final starting = session.start(deviceId: 'external');
    await _settle();
    expect(microphone.enumerationCalls, 1);
    expect(microphone.startCalls, 0);

    final stopping = session.stop();
    microphone.enumerationGate!.complete(const [
      AudioInputDevice(id: 'external', label: 'External microphone'),
    ]);
    await Future.wait([starting, stopping]);
    expect(microphone.startCalls, 0);
    expect(session.status, CaptureStatus.idle);
    await session.dispose();
  });

  test(
    'cancelled platform startup releases capture and rejects queued audio',
    () async {
      final microphone = _DeferredMicrophone()..startGate = Completer<void>();
      final received = <int>[];
      final session = CaptureSession(
        service: microphone,
        onData: (data) => received.add(data.first),
      );
      final starting = session.start();
      await _settle();
      expect(microphone.active, isTrue);

      final stopping = session.stop();
      microphone.emit(0, 1);
      microphone.startGate!.complete();
      await Future.wait([starting, stopping]);
      microphone.emit(0, 2);
      expect(received, isEmpty);
      expect(microphone.active, isFalse);
      expect(microphone.stopCalls, 1);
      expect(session.status, CaptureStatus.idle);
      await session.dispose();
    },
  );

  test(
    'a rapid restart waits for shutdown and accepts only the new stream',
    () async {
      final microphone = _DeferredMicrophone()
        ..availableDevices = const [
          AudioInputDevice(id: 'first', label: 'First mic'),
          AudioInputDevice(id: 'second', label: 'Second mic'),
        ];
      final received = <int>[];
      final session = CaptureSession(
        service: microphone,
        onData: (data) => received.add(data.first),
      );
      await session.start(deviceId: 'first');
      microphone.emit(0, 1);
      microphone.stopGate = Completer<void>();

      final stopping = session.stop();
      final restarting = session.start(deviceId: 'second');
      await _settle();
      expect(microphone.startCalls, 1);
      expect(session.status, CaptureStatus.starting);
      microphone.emit(0, 2);
      microphone.stopGate!.complete();
      await Future.wait([stopping, restarting]);
      microphone.emit(0, 3);
      microphone.emit(1, 4);

      expect(received, [1, 4]);
      expect(microphone.devices, ['first', 'second']);
      expect(microphone.overlappingStarts, 0);
      expect(session.isListening, isTrue);
      await session.dispose();
    },
  );

  test(
    'a replacement start closes the previous microphone without overlap',
    () async {
      final microphone = _DeferredMicrophone()
        ..availableDevices = const [
          AudioInputDevice(id: 'old', label: 'Old mic'),
          AudioInputDevice(id: 'new', label: 'New mic'),
        ];
      final session = CaptureSession(service: microphone, onData: (_) {});
      await session.start(deviceId: 'old');
      await session.start(deviceId: 'new');
      expect(microphone.devices, ['old', 'new']);
      expect(microphone.stopCalls, 1);
      expect(microphone.overlappingStarts, 0);
      expect(session.isListening, isTrue);
      await session.dispose();
    },
  );

  test(
    'startup failure cleans acquired resources and allows another attempt',
    () async {
      final microphone = _DeferredMicrophone()
        ..startError = StateError('device disconnected during startup');
      final session = CaptureSession(service: microphone, onData: (_) {});
      await session.start();
      expect(session.status, CaptureStatus.failed);
      expect(session.requested, isFalse);
      expect(microphone.stopCalls, 1);
      expect(microphone.active, isFalse);

      microphone.startError = null;
      await session.start();
      expect(session.isListening, isTrue);
      expect(microphone.overlappingStarts, 0);
      await session.dispose();
    },
  );

  test(
    'an old startup failure cannot overwrite the restarted session',
    () async {
      final microphone = _DeferredMicrophone()..startGate = Completer<void>();
      final session = CaptureSession(service: microphone, onData: (_) {});
      final starting = session.start();
      await _settle();
      final stopping = session.stop();
      final restarting = session.start();
      microphone.startGate!.completeError(StateError('old stream failed'));
      microphone.startGate = null;
      await Future.wait([starting, stopping, restarting]);
      expect(session.isListening, isTrue);
      expect(microphone.startCalls, 2);
      expect(microphone.overlappingStarts, 0);
      await session.dispose();
    },
  );

  test(
    'a stop failure still rejects audio and retries cleanup before restart',
    () async {
      final microphone = _DeferredMicrophone();
      final received = <int>[];
      final session = CaptureSession(
        service: microphone,
        onData: (data) => received.add(data.first),
      );
      await session.start();
      microphone.stopError = StateError('platform close failed');
      await session.stop();
      microphone.emit(0, 9);
      expect(received, isEmpty);
      expect(session.status, CaptureStatus.failed);
      expect(session.requested, isFalse);
      expect(session.isListening, isFalse);

      // Refuse to open another stream while the original still cannot close.
      await session.start();
      expect(microphone.startCalls, 1);
      expect(session.status, CaptureStatus.failed);
      microphone.stopError = null;
      await session.start();
      expect(microphone.startCalls, 2);
      expect(microphone.overlappingStarts, 0);
      expect(session.isListening, isTrue);
      await session.dispose();
    },
  );

  test('permission denial and permission errors never open capture', () async {
    final microphone = _DeferredMicrophone()..permitted = false;
    final session = CaptureSession(service: microphone, onData: (_) {});
    await session.start();
    expect(session.status, CaptureStatus.permissionDenied);
    expect(session.requested, isFalse);
    microphone.permissionError = StateError('permission service unavailable');
    await session.start();
    expect(session.status, CaptureStatus.failed);
    expect(session.requested, isFalse);
    expect(microphone.startCalls, 0);
    await session.dispose();
  });

  test(
    'disposal during permission waits to release service and forbids restart',
    () async {
      final microphone = _DeferredMicrophone()
        ..permissionGate = Completer<bool>();
      var changes = 0;
      final session = CaptureSession(
        service: microphone,
        onData: (_) {},
        onChanged: () => changes++,
      );
      final starting = session.start();
      await _settle();
      final generation = session.generation;
      final disposing = session.dispose();
      expect(session.isDisposed, isTrue);
      expect(session.requested, isFalse);
      expect(session.isCurrent(generation), isFalse);
      expect(session.generation, greaterThan(generation));
      expect(microphone.disposeCalls, 0);
      await session.start();

      microphone.permissionGate!.complete(true);
      await Future.wait([starting, disposing]);
      await session.stop();
      await session.dispose();
      expect(microphone.permissionCalls, 1);
      expect(microphone.startCalls, 0);
      expect(microphone.disposeCalls, 1);
      expect(changes, 1, reason: 'dispose and cancelled futures do not notify');
    },
  );

  test(
    'disposal during startup closes capture before disposing the service',
    () async {
      final microphone = _DeferredMicrophone()..startGate = Completer<void>();
      final received = <int>[];
      final session = CaptureSession(
        service: microphone,
        onData: (data) => received.add(data.first),
      );
      final starting = session.start();
      await _settle();
      final disposing = session.dispose();
      microphone.emit(0, 4);
      expect(microphone.disposeCalls, 0);
      microphone.startGate!.complete();
      await Future.wait([starting, disposing]);
      microphone.emit(0, 5);
      expect(received, isEmpty);
      expect(microphone.active, isFalse);
      expect(microphone.events, ['permission', 'start', 'stop', 'dispose']);
      expect(microphone.disposeCalls, 1);
      expect(session.status, CaptureStatus.idle);
    },
  );
}
