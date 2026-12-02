import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Makes the mouse wheel and the keyboard glide to where they send the text
/// instead of jumping there. A finger on a screen or a touchpad is not
/// affected: it moves the text itself.
class GlidingScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) {
    return GlidingScrollPosition(physics: physics, context: context, oldPosition: oldPosition);
  }
}

class GlidingScrollPosition extends ScrollPositionWithSingleContext {
  GlidingScrollPosition({required super.physics, required super.context, super.oldPosition});

  /// One notch of a wheel moves the text about three lines: this many times
  /// what the system says a notch is.
  static const wheelFactor = 2.0;

  /// Where the glide under way is heading.
  double _target = 0;

  @override
  void pointerScroll(double delta) {
    if (delta == 0) {
      super.pointerScroll(delta);
    } else {
      glideBy(delta * wheelFactor);
    }
  }

  /// Glides [delta] pixels on from where the text is heading already. A glide
  /// under way is not started over: it keeps the speed it has and is given
  /// further to go, so a turning wheel moves the text evenly, not in pushes.
  void glideBy(double delta) {
    final current = activity;
    if (current is _GlideActivity) {
      _target = (_target + delta).clamp(minScrollExtent, maxScrollExtent);
      current.headFor(_target);
      return;
    }
    final target = (pixels + delta).clamp(minScrollExtent, maxScrollExtent);
    if ((target - pixels).abs() < 0.5) return;
    _target = target;
    beginActivity(_GlideActivity(this, context.vsync, target));
  }
}

/// The way a glide moves: like something on a soft spring that is damped just
/// enough not to swing. It sets off gently, is quickest after a twentieth of a
/// second and has all but arrived after a quarter.
class GlideSimulation extends Simulation {
  GlideSimulation({required double from, required double velocity, required this.target})
    : _offset = from - target,
      _drift = velocity + _pull * (from - target);

  /// How strongly the text is drawn to where it is going, per second.
  static const _pull = 24.0;

  final double target;
  final double _offset;
  final double _drift;

  double _left(double time) => (_offset + _drift * time) * math.exp(-_pull * time);

  @override
  double x(double time) => isDone(time) ? target : target + _left(time);

  @override
  double dx(double time) => (_drift - _pull * (_offset + _drift * time)) * math.exp(-_pull * time);

  @override
  bool isDone(double time) => _left(time).abs() < 0.5 && dx(time).abs() < 20;
}

class _GlideActivity extends ScrollActivity {
  _GlideActivity(this._position, TickerProvider vsync, double target)
    : _glide = GlideSimulation(from: _position.pixels, velocity: 0, target: target),
      super(_position) {
    _ticker = vsync.createTicker(_tick)..start();
  }

  final GlidingScrollPosition _position;
  late final Ticker _ticker;
  GlideSimulation _glide;

  /// The time of the frame being drawn and the time [_glide] began, in
  /// seconds on the ticker's clock. The wheel was turned before the first
  /// frame that shows it, so the glide is one frame old by then and the text
  /// moves in that very frame.
  var _now = 0.0;
  var _began = -1 / 60;

  /// Gives the glide another place to go. The one clock keeps running, so the
  /// text goes on from the speed it has without missing a frame.
  void headFor(double target) {
    _glide = GlideSimulation(from: _position.pixels, velocity: velocity, target: target);
    _began = _now;
  }

  void _tick(Duration elapsed) {
    _now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final time = _now - _began;
    if (_position.setPixels(_glide.x(time)) != 0) {
      // Stopped by an end of the book.
      delegate.goIdle();
    } else if (_glide.isDone(time)) {
      delegate.goBallistic(0);
    }
  }

  @override
  bool get isScrolling => true;

  /// The text can be pointed at and clicked while it glides.
  @override
  bool get shouldIgnorePointer => false;

  @override
  double get velocity => _glide.dx(_now - _began);

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
