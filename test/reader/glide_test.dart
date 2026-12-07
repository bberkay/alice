import 'package:flutter_test/flutter_test.dart';
import 'package:alice/reader/glide.dart';

void main() {
  const frame = 1 / 60;

  test('a glide sets off gently and arrives without swinging past', () {
    final glide = GlideSimulation(from: 0, velocity: 0, target: 100);
    // No push at the start: the first frame covers a small part of the way.
    expect(glide.x(frame), inExclusiveRange(1, 10));
    var last = 0.0;
    var fastest = 0.0;
    for (var time = frame; time < 1; time += frame) {
      final now = glide.x(time);
      expect(now, greaterThanOrEqualTo(last));
      expect(now, lessThanOrEqualTo(100));
      // From one frame to the next the speed changes little: no jerks.
      if (now - last > fastest) fastest = now - last;
      last = now;
    }
    expect(fastest, lessThan(16));
    expect(glide.x(0.25), greaterThan(95));
    expect(glide.isDone(0.4), isTrue);
    expect(glide.x(0.4), 100);
  });

  test('a glide given further to go keeps its speed', () {
    final first = GlideSimulation(from: 0, velocity: 0, target: 100);
    const when = 0.05;
    final speed = first.dx(when);
    final second = GlideSimulation(from: first.x(when), velocity: speed, target: 200);
    expect(second.x(0), closeTo(first.x(when), 0.001));
    expect(second.dx(0), closeTo(speed, 0.001));
    // And it does not slow down before it speeds up again.
    expect(second.dx(frame), greaterThan(speed));
  });

  test('a glide turned around slows, then comes back', () {
    final first = GlideSimulation(from: 0, velocity: 0, target: 100);
    final back = GlideSimulation(from: first.x(0.05), velocity: first.dx(0.05), target: 0);
    expect(back.x(frame), greaterThan(first.x(0.05)));
    expect(back.x(1), 0);
  });
}
