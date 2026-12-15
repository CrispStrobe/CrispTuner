import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/practice_session.dart';

void main() {
  test('pause retains identity and excludes samples until resume', () {
    final session = PracticeSession(sampleLimit: 5);
    session.start();
    final take = session.takeId;
    expect(session.append(2), 2);
    session.pause();
    expect(session.append(3), 0);
    expect(session.samples, 2);
    session.resume();
    expect(session.takeId, take);
    expect(session.append(4), 3);
    expect(session.atLimit, isTrue);
    expect(session.append(1), 0);
    session.finish();
    expect(session.phase, PracticePhase.review);
    expect(session.samples, 5);
  });

  test('discard invalidates the take and frees the capture clock', () {
    final session = PracticeSession(sampleLimit: 5);
    session.start();
    final previous = session.takeId;
    session.append(2);
    session.pause();
    session.discard();
    expect(session.phase, PracticePhase.idle);
    expect(session.samples, 0);
    expect(session.takeId, isNot(previous));
    session.resume();
    expect(session.append(2), 0);
  });
}
