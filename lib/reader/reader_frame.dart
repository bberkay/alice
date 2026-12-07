import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../app/diagnostics.dart';
import '../app/settings.dart';
import '../app/theme.dart';
import '../library/cover_colour.dart';
import '../translate/translating.dart';
import '../translate/translation_panel.dart';

/// What every book on screen has around it, whatever its format: nothing but
/// the page, until a tap in the middle of the screen or the mouse at the top
/// edge brings down a slim bar with the few controls there are. The bar
/// leaves by itself.
class ReaderFrame extends StatefulWidget {
  const ReaderFrame({
    super.key,
    required this.title,
    required this.place,
    required this.progress,
    required this.settings,
    required this.onGoBack,
    this.onContents,
    this.textSize = true,
    this.translating,
    this.colour,
    required this.child,
  });

  final String title;

  /// Where in the book the reader is, in words: a chapter's name, a page.
  final ValueListenable<String?> place;

  /// How far through the book the reader is, from 0 to 1. Shown in the bar as
  /// a percentage and nowhere else.
  final ValueListenable<double> progress;
  final Settings settings;

  /// Called when "Back to where you were" is used. See [ReaderFrameState.offerBack].
  final VoidCallback onGoBack;

  /// Opens the table of contents. Null for a book without one.
  final VoidCallback? onContents;

  /// Whether the size of the text can be changed. Not so for a PDF.
  final bool textSize;

  /// Finds the translation of what is selected in [child], which is then
  /// shown over the page. Null for a page whose text cannot be selected.
  final Translating? translating;

  /// The colour of the book's cover, which the bar takes a shade of. See
  /// [colourOfCover].
  final int? colour;
  final Widget child;

  @override
  State<ReaderFrame> createState() => ReaderFrameState();
}

class ReaderFrameState extends State<ReaderFrame> {
  var _barVisible = false;
  var _mouseOnBar = false;
  var _backOffered = false;
  String? _backFrom;
  Timer? _hideBar;
  Timer? _hideBack;

  // For telling a tap on the page from a scroll, a selection or a link.
  Offset? _downAt;
  var _downTime = Duration.zero;
  Duration? _tapTaken;
  Duration? _selectionCleared;
  var _hasSelection = false;
  final _clock = Stopwatch()..start();

  /// Where the finger or the mouse last touched the page or let go of it.
  final _pointer = ValueNotifier<Offset>(Offset.zero);

  @override
  void dispose() {
    _hideBar?.cancel();
    _hideBack?.cancel();
    _pointer.dispose();
    super.dispose();
  }

  /// Says that the tap just made was for something on the page, a link for
  /// one, and not for the bar.
  void tookTap() => _tapTaken = _clock.elapsed;

  /// Says whether any text is selected. A tap while it is, or the tap that
  /// ends it, is not for the bar.
  void selectionChanged({required bool has}) {
    if (_hasSelection && !has) _selectionCleared = _clock.elapsed;
    _hasSelection = has;
  }

  /// Offers, for a few seconds, to go back to where the reader was before a
  /// jump. Taking the offer calls [ReaderFrame.onGoBack].
  ///
  /// [from] names the other device when the jump was not the reader's doing
  /// but that device's: the book was read on there, and this one followed.
  /// That offer says so, and stays longer, since nobody was expecting it.
  void offerBack({String? from}) {
    _hideBack?.cancel();
    setState(() {
      _backOffered = true;
      _backFrom = from;
    });
    _hideBack = Timer(Duration(seconds: from == null ? 8 : 15), () {
      if (mounted) setState(() => _backOffered = false);
    });
  }

  void hideBar() {
    _hideBar?.cancel();
    if (mounted && _barVisible) setState(() => _barVisible = false);
  }

  void _showBar({bool forAWhile = true}) {
    _hideBar?.cancel();
    if (!_barVisible) setState(() => _barVisible = true);
    // Under the mouse it stays for as long as the mouse does.
    if (forAWhile && !_mouseOnBar) _hideBar = Timer(const Duration(seconds: 4), hideBar);
  }

  /// Hides the bar once the mouse has been away from it for a moment.
  void _hideBarSoon() {
    _hideBar?.cancel();
    _hideBar = Timer(const Duration(milliseconds: 900), hideBar);
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointer.value = event.position;
    _downAt = event.kind == PointerDeviceKind.touch ? event.position : null;
    _downTime = _clock.elapsed;
  }

  void _onPointerUp(PointerUpEvent event) {
    // A selection that was being stretched is finished now.
    _pointer.value = event.position;
    widget.translating?.settle();
    final downAt = _downAt;
    _downAt = null;
    if (downAt == null) return;
    final quick = _clock.elapsed - _downTime < const Duration(milliseconds: 250);
    final still = (event.position - downAt).distance < 12;
    final height = MediaQuery.sizeOf(context).height;
    final inMiddle = event.position.dy > height * 0.2 && event.position.dy < height * 0.8;
    if (!quick || !still || !inMiddle) return;
    Diagnostics.instance?.tapped();
    // Links and the selection hear about the tap after this does.
    Timer(const Duration(milliseconds: 40), () {
      if (!mounted) return;
      if (_hasSelection || _wasJust(_tapTaken) || _wasJust(_selectionCleared)) return;
      Diagnostics.instance?.tapActed();
      _barVisible ? hideBar() : _showBar();
    });
  }

  bool _wasJust(Duration? time) => time != null && _clock.elapsed - time < const Duration(milliseconds: 300);

  void _goBack() {
    _hideBack?.cancel();
    setState(() => _backOffered = false);
    widget.onGoBack();
  }

  void _toggleTheme() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    widget.settings.theme = dark ? ThemeChoice.light : ThemeChoice.dark;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    final settings = widget.settings;
    return SystemBars(
      color: colors.surface,
      child: Scaffold(
        backgroundColor: colors.surface,
        body: Stack(
          children: [
            Positioned.fill(
              child: SafeArea(
                bottom: false,
                child: Listener(onPointerDown: _onPointerDown, onPointerUp: _onPointerUp, child: widget.child),
              ),
            ),
            // Reaching the top edge with the mouse brings the bar down.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 14,
              child: MouseRegion(
                opaque: false,
                onEnter: (_) => _showBar(forAWhile: false),
                onExit: (_) => _hideBarSoon(),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: IgnorePointer(
                ignoring: !_barVisible,
                child: AnimatedSlide(
                  offset: _barVisible ? Offset.zero : const Offset(0, -1),
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  child: MouseRegion(
                    onEnter: (_) {
                      _mouseOnBar = true;
                      _hideBar?.cancel();
                    },
                    onExit: (_) {
                      _mouseOnBar = false;
                      _hideBarSoon();
                    },
                    child: _TopBar(
                      ground: barOf(
                        widget.colour,
                        dark: Theme.of(context).brightness == Brightness.dark,
                        otherwise: colors.chrome,
                      ),
                      title: widget.title,
                      chapter: widget.place,
                      progress: widget.progress,
                      onBack: () => Navigator.of(context).maybePop(),
                      onContents: widget.onContents,
                      textSize: widget.textSize,
                      onSmaller: settings.canShrink ? () => settings.stepTextSize(-1) : null,
                      onLarger: settings.canGrow ? () => settings.stepTextSize(1) : null,
                      onTheme: _toggleTheme,
                      onUsed: _showBar,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 28,
              child: IgnorePointer(
                ignoring: !_backOffered,
                child: AnimatedOpacity(
                  opacity: _backOffered ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Center(
                    child: _BackPill(
                      label: _backFrom == null ? 'Back to where you were' : 'Continued from the $_backFrom · Undo',
                      onPressed: _goBack,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.translating != null)
              Positioned.fill(
                child: TranslationPanel(translating: widget.translating!, pointer: _pointer),
              ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.ground,
    required this.title,
    required this.chapter,
    required this.progress,
    required this.onBack,
    required this.onContents,
    required this.textSize,
    required this.onSmaller,
    required this.onLarger,
    required this.onTheme,
    required this.onUsed,
  });

  final Color ground;
  final String title;
  final ValueListenable<String?> chapter;
  final ValueListenable<double> progress;
  final VoidCallback onBack;
  final VoidCallback? onContents;
  final bool textSize;
  final VoidCallback? onSmaller;
  final VoidCallback? onLarger;
  final VoidCallback onTheme;

  /// Called when a control that leaves the bar open was used, to keep it open.
  final VoidCallback onUsed;

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    VoidCallback? keepingOpen(VoidCallback? action) => action == null
        ? null
        : () {
            action();
            onUsed();
          };
    return Material(
      color: ground,
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.border)),
        ),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 4),
                _BarButton(icon: Icons.arrow_back, tooltip: 'Library', onPressed: onBack),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: ListenableBuilder(
                      listenable: Listenable.merge([chapter, progress]),
                      builder: (context, child) {
                        final percent = '${(progress.value * 100).floor()}%';
                        final name = chapter.value;
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: titleStyle(14.5, colors.text),
                            ),
                            Text(
                              name == null || name == title ? percent : '$percent · $name',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: interface(12, colors.secondary),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                if (onContents != null) _BarButton(icon: Icons.toc, tooltip: 'Contents', onPressed: onContents),
                if (textSize) ...[
                  _BarButton(icon: Icons.text_decrease, tooltip: 'Smaller text', onPressed: keepingOpen(onSmaller)),
                  _BarButton(icon: Icons.text_increase, tooltip: 'Larger text', onPressed: keepingOpen(onLarger)),
                ],
                _BarButton(
                  icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  tooltip: dark ? 'Light' : 'Dark',
                  onPressed: keepingOpen(onTheme),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    return IconButton(
      icon: Icon(icon, size: 22),
      tooltip: tooltip,
      onPressed: onPressed,
      color: colors.text,
      disabledColor: colors.secondary.withValues(alpha: 0.45),
      padding: EdgeInsets.zero,
      // Wide enough for a thumb, narrow enough to leave the title some room.
      constraints: const BoxConstraints.tightFor(width: 42, height: 44),
      style: IconButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: controlRadius)),
    );
  }
}

/// Offered for a few seconds after a jump, to return to where the reader was.
class _BackPill extends StatelessWidget {
  const _BackPill({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    return Material(
      color: colors.card,
      shape: StadiumBorder(side: BorderSide(color: colors.border)),
      elevation: 2,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.undo, size: 18, color: colors.text),
              const SizedBox(width: 8),
              Text(label, style: interface(14, colors.text, weight: 500)),
            ],
          ),
        ),
      ),
    );
  }
}
