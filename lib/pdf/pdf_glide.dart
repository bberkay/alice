import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:pdfrx/pdfrx.dart';

import '../reader/glide.dart';

/// Makes the mouse wheel and the keyboard glide the pages of a PDF the way
/// they glide the text of an EPUB, instead of jumping.
class PdfGlide extends PdfViewerScrollInteractionDelegateProvider {
  PdfGlide();

  _PdfGlideDelegate? _delegate;

  /// Glides the pages [pixels] further down the book, or up if negative.
  void scrollBy(double pixels) => _delegate?.glideBy(Offset(0, -pixels));

  @override
  PdfViewerScrollInteractionDelegate create() => _delegate = _PdfGlideDelegate();

  @override
  bool operator ==(Object other) => identical(this, other);

  @override
  int get hashCode => identityHashCode(this);
}

class _PdfGlideDelegate implements PdfViewerScrollInteractionDelegate {
  PdfViewerController? _controller;
  TickerProvider? _vsync;
  Ticker? _ticker;

  /// Where the pages are heading, as the viewer counts it: how far its
  /// content is shifted.
  var _target = Offset.zero;
  var _across = GlideSimulation(from: 0, velocity: 0, target: 0);
  var _down = GlideSimulation(from: 0, velocity: 0, target: 0);

  /// The time of the frame being drawn and the time the glide began, in
  /// seconds on the ticker's clock.
  var _now = 0.0;
  var _began = 0.0;

  /// The shift this glide last set. Any other means the pages were moved by
  /// something else, a finger for one, and the glide is over.
  Offset? _lastSet;

  Offset get _shift {
    final translation = _controller!.value.getTranslation();
    return Offset(translation.x, translation.y);
  }

  @override
  void init(PdfViewerController controller, TickerProvider vsync) {
    _controller = controller;
    _vsync = vsync;
  }

  @override
  void dispose() {
    stop();
    _controller = null;
    _vsync = null;
  }

  @override
  void stop() {
    _ticker?.dispose();
    _ticker = null;
    _lastSet = null;
  }

  @override
  void pan(Offset delta, PdfViewerLayoutMetrics layoutMetrics) => glideBy(delta);

  /// Glides on by [delta] from where the pages are heading already. A glide
  /// under way keeps its clock and its speed, as in [GlidingScrollPosition].
  void glideBy(Offset delta) {
    final controller = _controller;
    final vsync = _vsync;
    if (controller == null || !controller.isReady || vsync == null) return;
    final shift = _shift;
    final gliding = _ticker != null && !_movedByOther(shift);
    final time = _now - _began;
    final speed = gliding ? Offset(_across.dx(time), _down.dx(time)) : Offset.zero;
    _target = (gliding ? _target : shift) + delta;
    _across = GlideSimulation(from: shift.dx, velocity: speed.dx, target: _target.dx);
    _down = GlideSimulation(from: shift.dy, velocity: speed.dy, target: _target.dy);
    _lastSet = shift;
    if (gliding) {
      _began = _now;
    } else {
      _ticker?.dispose();
      // The wheel was turned before the first frame that shows it, so the
      // glide is one frame old by then.
      _now = 0;
      _began = -1 / 60;
      _ticker = vsync.createTicker(_tick)..start();
    }
  }

  void _tick(Duration elapsed) {
    final controller = _controller;
    if (controller == null || _movedByOther(_shift)) return stop();
    _now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final time = _now - _began;
    final wanted = Offset(_across.x(time), _down.x(time));
    final matrix = controller.value.clone()..setTranslationRaw(wanted.dx, wanted.dy, 0);
    controller.value = controller.makeMatrixInSafeRange(matrix, forceClamp: true);
    final shift = _shift;
    _lastSet = shift;
    // An edge of the book ends the glide in that direction.
    final stoppedAcross = (shift.dx - wanted.dx).abs() > 0.001;
    final stoppedDown = (shift.dy - wanted.dy).abs() > 0.001;
    if (stoppedAcross || stoppedDown) {
      _target = Offset(stoppedAcross ? shift.dx : _target.dx, stoppedDown ? shift.dy : _target.dy);
      final speed = Offset(stoppedAcross ? 0 : _across.dx(time), stoppedDown ? 0 : _down.dx(time));
      _across = GlideSimulation(from: shift.dx, velocity: speed.dx, target: _target.dx);
      _down = GlideSimulation(from: shift.dy, velocity: speed.dy, target: _target.dy);
      _began = _now;
    }
    if (_across.isDone(_now - _began) && _down.isDone(_now - _began)) stop();
  }

  bool _movedByOther(Offset shift) {
    final last = _lastSet;
    return last != null && (shift - last).distance > 0.5;
  }

  @override
  void zoom(double scale, Offset focalPoint, PdfViewerLayoutMetrics layoutMetrics) {
    final controller = _controller;
    if (controller == null || !controller.isReady) return;
    stop();
    final zoom = (controller.currentZoom * scale).clamp(layoutMetrics.minScale, layoutMetrics.maxScale);
    if ((zoom - controller.currentZoom).abs() < 0.0001) return;
    controller.zoomOnLocalPosition(localPosition: focalPoint, newZoom: zoom, duration: Duration.zero);
  }
}
