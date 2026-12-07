import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../app/ago.dart';
import '../app/theme.dart';
import 'syncer.dart';

/// What the settings page says about syncing, as cards: whether this device
/// is kept in step with the other one and when it last was; and the way to
/// bring another device in.
///
/// A device is brought in with a setup code, which the device that syncs
/// already shows as a picture for a camera and gives as text to copy.
class SyncPanel extends StatefulWidget {
  const SyncPanel({super.key, required this.syncer});

  final Syncer syncer;

  @override
  State<SyncPanel> createState() => _SyncPanelState();
}

class _SyncPanelState extends State<SyncPanel> {
  QrImage? _code;
  var _copied = false;
  var _trying = false;
  String? _problem;

  Syncer get _syncer => widget.syncer;

  void _toggleCode() {
    setState(() {
      _copied = false;
      _code = _code != null
          ? null
          : QrImage(
              QrCode(payload: QrPayload.fromString(_syncer.setupCode!), errorCorrectLevel: QrErrorCorrectLevel.low),
            );
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _syncer.setupCode!));
    if (mounted) setState(() => _copied = true);
  }

  Future<void> _paste() async {
    final copied = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    if (copied.trim().isEmpty) {
      setState(() => _problem = 'Nothing has been copied');
      return;
    }
    setState(() {
      _trying = true;
      _problem = null;
    });
    final problem = await _syncer.connect(copied);
    if (mounted) {
      setState(() {
        _trying = false;
        _problem = problem;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    return ListenableBuilder(
      listenable: _syncer,
      builder: (context, child) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _syncer.connected ? _connected(colors) : _alone(colors),
      ),
    );
  }

  Widget _state(
    AliceColors colors, {
    required IconData icon,
    required String says,
    String? under,
    bool trouble = false,
  }) {
    final tint = trouble ? colors.trouble : colors.accent;
    final strong = interface(13.5, colors.text, weight: 600, height: 1.35);
    final quiet = interface(13.5, colors.secondary, height: 1.35);
    // A strip set into the card, with a small mark: the card's heading is
    // the largest thing on the card, and this stands under it.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: colors.background, borderRadius: controlRadius),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tint),
          const SizedBox(width: 10),
          Expanded(
            child: under == null
                ? Text(says, style: strong)
                : LayoutBuilder(
                    builder: (context, constraints) {
                      // On one line with a dot between them, where there is
                      // room for that; one under the other where there is not.
                      final line = TextSpan(
                        children: [
                          TextSpan(text: says, style: strong),
                          TextSpan(text: '  ·  $under', style: quiet),
                        ],
                      );
                      final measure = TextPainter(
                        text: line,
                        textDirection: TextDirection.ltr,
                        textScaler: MediaQuery.textScalerOf(context),
                        maxLines: 1,
                      )..layout();
                      final fits = measure.width <= constraints.maxWidth;
                      measure.dispose();
                      if (fits) return Text.rich(line, maxLines: 1);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(says, style: strong),
                          Text(under, style: quiet),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  List<Widget> _connected(AliceColors colors) {
    final last = _syncer.lastSynced;
    final failure = _syncer.failure;
    final code = _code;
    final when = last == null ? 'Not synced yet' : 'Last synced ${ago(last)}';
    return [
      AliceCard(
        heading: 'Syncing',
        icon: Icons.sync,
        children: [
          if (_syncer.running)
            _state(colors, icon: Icons.sync, says: 'Syncing…', under: when)
          else if (failure == null)
            _state(colors, icon: Icons.cloud_done_outlined, says: 'Everything is in sync', under: when)
          else
            _state(
              colors,
              icon: _syncer.needsAttention ? Icons.error_outline : Icons.cloud_off_outlined,
              says: failure,
              under: when,
              trouble: _syncer.needsAttention,
            ),
          const SizedBox(height: 14),
          Text(
            'Your books, and where you are in each, are kept the same on your phone and your computer.',
            style: interface(13, colors.secondary, height: 1.45),
          ),
          const SizedBox(height: 14),
          AliceButton(label: 'Sync now', icon: Icons.sync, onPressed: _syncer.running ? null : _syncer.sync),
        ],
      ),
      const SizedBox(height: 14),
      AliceCard(
        heading: 'Another device',
        icon: Icons.devices_other,
        children: [
          Text(
            'A new phone or computer gets your books by a code. Show the code here, then point that device’s '
            'camera at it, or copy it and paste it in Alice’s settings there.',
            style: interface(13, colors.secondary, height: 1.45),
          ),
          const SizedBox(height: 14),
          if (code == null)
            AliceButton(label: 'Show the code', icon: Icons.qr_code_2, quiet: true, onPressed: _toggleCode)
          else ...[
            Container(
              decoration: const BoxDecoration(
                color: Color(0xFFFFFFFF),
                borderRadius: BorderRadius.all(Radius.circular(10)),
              ),
              padding: const EdgeInsets.all(14),
              child: CustomPaint(size: const Size.square(216), painter: _CodePainter(code)),
            ),
            const SizedBox(height: 12),
            Text(
              'The code opens your storage. Show it to nobody else.',
              style: interface(13, colors.secondary, height: 1.45),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                AliceButton(label: _copied ? 'Copied' : 'Copy the code', quiet: true, onPressed: _copy),
                AliceButton(label: 'Hide the code', quiet: true, onPressed: _toggleCode),
              ],
            ),
          ],
        ],
      ),
    ];
  }

  List<Widget> _alone(AliceColors colors) {
    return [
      AliceCard(
        heading: 'Syncing',
        icon: Icons.sync,
        children: [
          _state(colors, icon: Icons.cloud_off_outlined, says: 'This device keeps its books to itself'),
          const SizedBox(height: 14),
          Text(
            'To have the same books here as on your other device, open Alice there, go to its settings and '
            'show the code under “Another device”. Point this device’s camera at the code, or copy it and '
            'paste it here.',
            style: interface(13, colors.secondary, height: 1.45),
          ),
          const SizedBox(height: 14),
          AliceButton(
            label: _trying ? 'Trying the storage…' : 'Paste the code',
            icon: Icons.content_paste,
            onPressed: _trying ? null : _paste,
          ),
          if (_problem != null) ...[
            const SizedBox(height: 12),
            Text(_problem!, style: interface(13, colors.trouble, weight: 500, height: 1.4)),
          ],
        ],
      ),
    ];
  }
}

/// Draws a setup code as the pattern of squares that cameras read, always
/// black on white, whatever the colours of the rest.
class _CodePainter extends CustomPainter {
  const _CodePainter(this.code);

  final QrImage code;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / code.moduleCount;
    final ink = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (var row = 0; row < code.moduleCount; row++) {
      for (var column = 0; column < code.moduleCount; column++) {
        if (code.isDark(row, column)) canvas.drawRect(Rect.fromLTWH(column * cell, row * cell, cell, cell), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_CodePainter old) => old.code != code;
}
