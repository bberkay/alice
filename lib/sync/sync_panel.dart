import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../app/theme.dart';
import 'syncer.dart';

/// What the settings page says about syncing: whether this device is kept
/// in step with the other one, when it last was, and the way to bring another
/// device in.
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
    final colors = LeafColors.of(context);
    return ListenableBuilder(
      listenable: _syncer,
      builder: (context, child) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _syncer.connected ? _connected(colors) : _alone(colors),
      ),
    );
  }

  List<Widget> _connected(LeafColors colors) {
    final last = _syncer.lastSynced;
    final failure = _syncer.failure;
    final code = _code;
    return [
      Text(
        _syncer.running ? 'Syncing…' : (failure ?? 'Your books and places are the same on both devices'),
        style: interface(15, colors.text, height: 1.4),
      ),
      const SizedBox(height: 4),
      Text(
        last == null ? 'Not synced yet' : 'Last synced ${ago(last)}',
        style: interface(13, colors.secondary, height: 1.4),
      ),
      const SizedBox(height: 16),
      LeafChoice(label: 'Sync now', onPressed: _syncer.running ? null : _syncer.sync),
      const SizedBox(height: 28),
      LeafChoice(label: code == null ? 'Set up another device' : 'Hide the code', onPressed: _toggleCode),
      if (code != null) ...[
        const SizedBox(height: 16),
        Container(
          color: const Color(0xFFFFFFFF),
          padding: const EdgeInsets.all(14),
          child: CustomPaint(size: const Size.square(216), painter: _CodePainter(code)),
        ),
        const SizedBox(height: 14),
        Text(
          'Point the other device’s camera at this. Or copy the code and, in Feather on the other device, '
          'paste it on this same page.',
          style: interface(13, colors.secondary, height: 1.45),
        ),
        const SizedBox(height: 6),
        Text('The code opens your storage. Show it to nobody.', style: interface(13, colors.secondary, height: 1.45)),
        const SizedBox(height: 14),
        LeafChoice(label: _copied ? 'Copied' : 'Copy the code', onPressed: _copy),
      ],
    ];
  }

  List<Widget> _alone(LeafColors colors) {
    return [
      Text('This device keeps its books to itself', style: interface(15, colors.text, height: 1.4)),
      const SizedBox(height: 8),
      Text(
        'To sync it, open Feather on the device that syncs already, come to this page there and choose '
        '“Set up another device”. Point this device’s camera at the code it shows, or copy the code and '
        'paste it here.',
        style: interface(13, colors.secondary, height: 1.45),
      ),
      const SizedBox(height: 16),
      LeafChoice(label: _trying ? 'Trying the storage…' : 'Paste the code', onPressed: _trying ? null : _paste),
      if (_problem != null) ...[
        const SizedBox(height: 12),
        Text(_problem!, style: interface(13, colors.text, height: 1.4)),
      ],
    ];
  }
}

/// How long ago [time] was, in words.
String ago(DateTime time, {DateTime? now}) {
  final passed = (now ?? DateTime.now()).difference(time);
  if (passed.inMinutes < 1) return 'just now';
  if (passed.inMinutes < 60) return passed.inMinutes == 1 ? 'a minute ago' : '${passed.inMinutes} minutes ago';
  if (passed.inHours < 24) return passed.inHours == 1 ? 'an hour ago' : '${passed.inHours} hours ago';
  return passed.inDays == 1 ? 'yesterday' : '${passed.inDays} days ago';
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
