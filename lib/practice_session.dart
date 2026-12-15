/// The current practice take lives in memory until it is discarded or replaced.
enum PracticePhase { idle, recording, paused, review }

class PracticeSession {
  PracticeSession({required this.sampleLimit}) : assert(sampleLimit > 0);

  final int sampleLimit;
  PracticePhase _phase = PracticePhase.idle;
  int _samples = 0;
  int _takeId = 0;

  PracticePhase get phase => _phase;
  int get samples => _samples;
  int get takeId => _takeId;
  bool get isRecording => _phase == PracticePhase.recording;
  bool get isPaused => _phase == PracticePhase.paused;
  bool get atLimit => _samples >= sampleLimit;

  void start() {
    _takeId++;
    _samples = 0;
    _phase = PracticePhase.recording;
  }

  /// Consume only the part of a callback that fits in the take.
  int append(int count) {
    if (count < 0) throw ArgumentError.value(count, 'count');
    if (!isRecording) return 0;
    final remaining = sampleLimit - _samples;
    final accepted = count < remaining ? count : remaining;
    _samples += accepted;
    return accepted;
  }

  void pause() {
    if (isRecording) _phase = PracticePhase.paused;
  }

  void resume() {
    if (isPaused) _phase = PracticePhase.recording;
  }

  void finish() {
    if (isRecording || isPaused) {
      _phase = _samples == 0 ? PracticePhase.idle : PracticePhase.review;
    }
  }

  void discard() {
    _takeId++;
    _samples = 0;
    _phase = PracticePhase.idle;
  }
}
