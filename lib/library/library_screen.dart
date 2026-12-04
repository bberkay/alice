import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/diagnostics.dart';
import '../app/incoming.dart';
import '../app/settings.dart';
import '../app/settings_screen.dart';
import '../app/theme.dart';
import '../epub/epub_parser.dart';
import '../pdf/pdf_reader.dart';
import '../reader/reader_screen.dart';
import '../sync/remote.dart';
import '../sync/syncer.dart';
import '../translate/translator.dart';
import 'library.dart';

/// The books: nothing but their covers, the one read most recently first, a
/// "+" to add more, and a gear that leads to the few settings.
///
/// A book that the other device has and this one has not yet is shown paler.
/// Opening it fetches it first.
///
/// A book is also added by dropping its file on the window, or by "Open with"
/// from another app on the phone. On the desktop, typing narrows the covers
/// down to the books whose title or author has what was typed; Enter opens
/// the first of them and Escape brings all back. A long press or a right
/// click on a cover says what the book is and offers to remove it.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.library,
    required this.settings,
    required this.translator,
    required this.syncer,
    this.openAtStart,
  });

  final Library library;
  final Settings settings;
  final Translator translator;
  final Syncer syncer;

  /// A file to add and open as soon as the app starts.
  final String? openAtStart;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  var _adding = 0;
  var _typed = '';

  Library get _library => widget.library;

  @override
  void initState() {
    super.initState();
    final path = widget.openAtStart;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (path != null) _add([() => _library.addFile(path)]);
      _library.makeMissingCovers();
    });
    Incoming.listen(_handedOver, onSetup: _setUp);
  }

  /// A book was opened with Leaf from elsewhere. Whatever is on screen makes
  /// way for it.
  Future<void> _handedOver(String path) async {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    await _add([() => _library.addFile(path)]);
  }

  /// Connects this device with the setup code that a camera app has read off
  /// the other device's screen.
  Future<void> _setUp(String code) async {
    // The measuring build can be told to stop syncing, to leave it as it
    // was found after a trial.
    if (diagnosticsOn && code.endsWith('#forget')) {
      widget.syncer.forget();
      Diagnostics.log('FORGOT');
      return _tell('This device syncs no more');
    }
    final problem = await widget.syncer.connect(code);
    Diagnostics.log('SETUP|${problem ?? 'ok'}');
    if (mounted) _tell(problem ?? 'This device now syncs with the other one');
  }

  // Adding.

  Future<void> _pick() async {
    const books = XTypeGroup(
      label: 'Books',
      extensions: ['epub', 'pdf'],
      mimeTypes: ['application/epub+zip', 'application/pdf'],
    );
    final files = await openFiles(acceptedTypeGroups: [books]);
    await _add([
      for (final file in files)
        // What was picked is a file wherever the system can hand one over.
        if (file.path.isNotEmpty && File(file.path).existsSync())
          () => _library.addFile(file.path)
        else
          () async => _library.add(await file.readAsBytes(), name: file.name),
    ]);
  }

  /// Adds books one after another. A single book is opened once it is there.
  Future<void> _add(List<Future<BookMeta> Function()> books) async {
    if (books.isEmpty) return;
    setState(() => _adding += books.length);
    BookMeta? added;
    for (final book in books) {
      try {
        added = await book();
      } on BookFormatException catch (error) {
        if (mounted) _tell(error.message);
      } on FileSystemException {
        if (mounted) _tell('That file could not be read.');
      }
      if (mounted) setState(() => _adding--);
    }
    if (mounted && books.length == 1 && added != null) await _open(added);
  }

  Future<void> _open(BookMeta meta) async {
    final library = _library;
    final settings = widget.settings;
    final translator = widget.translator;
    final syncer = widget.syncer;
    if (!library.isHere(meta)) {
      // On the other device only, so far. Asked for, it is fetched now.
      try {
        await syncer.fetchBook(meta);
      } on RemoteFailure catch (failure) {
        final why = failure.missing
            ? 'This book has not come from the other device yet'
            : (failure.offline ? 'There is no connection to fetch this book with' : failure.message);
        if (mounted) _tell(why);
        return;
      } on Object {
        if (mounted) _tell('This book could not be fetched');
        return;
      }
      // The reader may have gone on to another book meanwhile.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    }
    Diagnostics.instance?.opening(meta.title);
    // The other device may have read on in it. Asked once the book is on
    // screen, which nothing may hold up, and not at all if the answer is
    // only seconds old.
    WidgetsBinding.instance.addPostFrameCallback((_) => syncer.syncUnlessFresh());
    try {
      if (meta.format == 'pdf') {
        final file = library.paths.bookFile(meta.hash, 'pdf');
        await Navigator.of(context).push(
          leafRoute<void>(
            (context) =>
                PdfReaderScreen(library: library, settings: settings, translator: translator, meta: meta, file: file),
          ),
        );
      } else {
        final book = await library.open(meta);
        if (!mounted) return;
        await Navigator.of(context).push(
          leafRoute<void>(
            (context) =>
                ReaderScreen(library: library, settings: settings, translator: translator, meta: meta, book: book),
          ),
        );
      }
    } on BookFormatException catch (error) {
      if (mounted) _tell(error.message);
      return;
    } on FileSystemException {
      if (mounted) _tell('This book is not on this device any more');
      return;
    }
    // Once the reader is gone and has saved where it was.
    await WidgetsBinding.instance.endOfFrame;
    unawaited(syncer.sync());
  }

  void _openSettings() {
    final settings = widget.settings;
    final syncer = widget.syncer;
    Navigator.of(context).push(leafRoute<void>((context) => SettingsScreen(settings: settings, syncer: syncer)));
  }

  void _tell(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // What a book is, and removing it.

  Future<void> _showMenu(BookMeta meta, Offset at) async {
    final colors = LeafColors.of(context);
    final screen = MediaQuery.sizeOf(context);
    final chosen = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, screen.width - at.dx, screen.height - at.dy),
      color: colors.card,
      shape: const RoundedRectangleBorder(borderRadius: controlRadius),
      items: [
        PopupMenuItem(
          enabled: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(meta.title, style: interface(14, colors.text, weight: 600, height: 1.3)),
                if (meta.author != null) Text(meta.author!, style: interface(13, colors.secondary, height: 1.4)),
              ],
            ),
          ),
        ),
        PopupMenuItem(
          value: 'remove',
          child: Text('Remove', style: interface(14, colors.text)),
        ),
      ],
    );
    if (chosen != 'remove' || !mounted) return;
    // With syncing, removing is for both devices and cannot be taken back.
    if (widget.syncer.connected && !await _sure(meta)) return;
    _library.remove(meta.hash);
  }

  Future<bool> _sure(BookMeta meta) async {
    final colors = LeafColors.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: cardRadius),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Text(
            'Remove “${meta.title}” from this device and the other one?',
            style: interface(15, colors.text, height: 1.4),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep', style: interface(14, colors.secondary, weight: 500)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Remove', style: interface(14, colors.accent, weight: 600)),
          ),
        ],
      ),
    );
    return sure ?? false;
  }

  // Typing, on the desktop.

  List<BookMeta> get _shown {
    final books = _library.books;
    final wanted = fold(_typed.trim());
    if (wanted.isEmpty) return books;
    return [
      for (final book in books)
        if (fold('${book.title} ${book.author ?? ''}').contains(wanted)) book,
    ];
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isAltPressed || keyboard.isMetaPressed) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (_typed.isNotEmpty) {
      if (key == LogicalKeyboardKey.escape) {
        setState(() => _typed = '');
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.backspace) {
        setState(() => _typed = _typed.characters.skipLast(1).string);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
        final shown = _shown;
        if (shown.isNotEmpty) _open(shown.first);
        return KeyEventResult.handled;
      }
    }
    final letter = event.character;
    final printable = letter != null && letter.isNotEmpty && letter.runes.first >= 0x20 && letter.runes.first != 0x7F;
    // A space only counts once something has been typed.
    if (!printable || (letter == ' ' && _typed.isEmpty)) return KeyEventResult.ignored;
    setState(() => _typed += letter);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    Widget screen = Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: ListenableBuilder(
        listenable: _library,
        builder: (context, child) {
          final books = _shown;
          return Column(
            children: [
              _Header(
                typed: _typed,
                adding: _adding > 0,
                syncer: widget.syncer,
                onClear: () => setState(() => _typed = ''),
                onAdd: _pick,
                onSettings: _openSettings,
              ),
              Expanded(
                child: books.isEmpty
                    ? Center(
                        child: Text(
                          _typed.isEmpty ? 'Add a book with +' : 'No book has that in its title',
                          style: interface(14, colors.secondary),
                        ),
                      )
                    : _Covers(books: books, library: _library, syncer: widget.syncer, onOpen: _open, onMenu: _showMenu),
              ),
            ],
          );
        },
      ),
    );
    if (Platform.isLinux) {
      screen = DropTarget(
        onDragDone: (dropped) => _add([for (final file in dropped.files) () => _library.addFile(file.path)]),
        child: screen,
      );
    }
    return SystemBars(
      color: colors.background,
      child: Scaffold(body: SafeArea(child: screen)),
    );
  }
}

/// Makes text comparable the way someone typing would expect: capitals and
/// the marks on letters do not matter, so "dunya" finds "Dünya".
String fold(String text) {
  const marked = 'çğıİöşüâîûéèêáàíóúñäëïőű';
  const plain = 'cgiiosuaiueeeaaiounaeiou';
  final out = StringBuffer();
  for (final rune in text.runes) {
    final letter = String.fromCharCode(rune);
    final at = marked.indexOf(letter);
    if (at >= 0) {
      out.write(plain[at]);
      continue;
    }
    final lower = letter.toLowerCase();
    final again = marked.indexOf(lower);
    // A combining mark left behind by lower-casing is dropped.
    if (rune >= 0x300 && rune <= 0x36F) continue;
    out.write(again >= 0 ? plain[again] : lower);
  }
  return out.toString();
}

class _Header extends StatelessWidget {
  const _Header({
    required this.typed,
    required this.adding,
    required this.syncer,
    required this.onClear,
    required this.onAdd,
    required this.onSettings,
  });

  final String typed;
  final bool adding;
  final Syncer syncer;
  final VoidCallback onClear;
  final VoidCallback onAdd;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 20),
          Expanded(
            child: typed.isEmpty
                ? const SizedBox.shrink()
                : Row(
                    children: [
                      Flexible(
                        child: Text(
                          typed,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: interface(15, colors.text, weight: 500),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: 'Show all books',
                        color: colors.secondary,
                        onPressed: onClear,
                      ),
                    ],
                  ),
          ),
          if (adding)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(icon: const Icon(Icons.add), tooltip: 'Add a book', color: colors.text, onPressed: onAdd),
          // The gear wears a dot while syncing is failing for a reason that
          // waiting will not mend.
          ListenableBuilder(
            listenable: syncer,
            builder: (context, child) => Stack(
              alignment: Alignment.center,
              children: [
                child!,
                if (syncer.needsAttention)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: IgnorePointer(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: colors.accent, shape: BoxShape.circle),
                      ),
                    ),
                  ),
              ],
            ),
            child: IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: 'Settings',
              color: colors.text,
              onPressed: onSettings,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _Covers extends StatelessWidget {
  const _Covers({
    required this.books,
    required this.library,
    required this.syncer,
    required this.onOpen,
    required this.onMenu,
  });

  final List<BookMeta> books;
  final Library library;
  final Syncer syncer;
  final void Function(BookMeta book) onOpen;
  final void Function(BookMeta book, Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final phone = constraints.maxWidth < 600;
        final edge = phone ? 16.0 : 24.0;
        final gap = phone ? 12.0 : 20.0;
        // Three across on the phone; on a window, as many as fit at about 160 wide.
        final across = phone ? 3 : ((constraints.maxWidth - 2 * edge + gap) / (160 + gap)).floor().clamp(3, 12);
        final width = (constraints.maxWidth - 2 * edge - (across - 1) * gap) / across;
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(edge, 4, edge, edge + 8),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: across,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            childAspectRatio: 2 / 3,
          ),
          itemCount: books.length,
          itemBuilder: (context, index) {
            final book = books[index];
            return _Cover(
              key: ValueKey(book.hash),
              book: book,
              picture: library.coverOf(book.hash),
              here: library.isHere(book),
              syncer: syncer,
              width: width,
              onOpen: () => onOpen(book),
              onMenu: (at) => onMenu(book, at),
            );
          },
        );
      },
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({
    super.key,
    required this.book,
    required this.picture,
    required this.here,
    required this.syncer,
    required this.width,
    required this.onOpen,
    required this.onMenu,
  });

  final BookMeta book;
  final File picture;

  /// Whether the book's file is on this device. One that is not is shown
  /// paler, and is fetched when it is opened.
  final bool here;
  final Syncer syncer;
  final double width;
  final VoidCallback onOpen;
  final void Function(Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    final named = _Named(book: book, pale: !here);
    Widget cover = picture.existsSync()
        ? Image.file(
            picture,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
            gaplessPlayback: true,
            semanticLabel: book.title,
            // Paler by letting the card show through, which costs nothing to draw.
            color: here ? null : const Color(0x66FFFFFF),
            colorBlendMode: here ? null : BlendMode.modulate,
            errorBuilder: (context, error, stack) => named,
          )
        // A book without a picture of its cover is shown by its name.
        : named;
    if (!here) {
      cover = Stack(
        fit: StackFit.expand,
        children: [
          cover,
          ListenableBuilder(
            listenable: syncer,
            builder: (context, child) => syncer.isFetching(book.hash) ? child! : const SizedBox.shrink(),
            child: const Center(
              child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          ),
        ],
      );
    }
    return Tooltip(
      message: book.title,
      // On the phone a long press brings the menu, which names the book too.
      triggerMode: TooltipTriggerMode.manual,
      waitDuration: const Duration(milliseconds: 700),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onOpen,
          onLongPressStart: (details) => onMenu(details.globalPosition),
          onSecondaryTapUp: (details) => onMenu(details.globalPosition),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: const BorderRadius.all(Radius.circular(6)),
              border: Border.all(color: colors.border),
            ),
            child: cover,
          ),
        ),
      ),
    );
  }
}

class _Named extends StatelessWidget {
  const _Named({required this.book, required this.pale});

  final BookMeta book;
  final bool pale;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    final ink = pale ? colors.text.withValues(alpha: 0.4) : colors.text;
    final faint = pale ? colors.secondary.withValues(alpha: 0.4) : colors.secondary;
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              book.title,
              textAlign: TextAlign.center,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Literata',
                fontSize: 13,
                height: 1.3,
                color: ink,
                fontWeight: FontWeight.w700,
                fontVariations: const [FontVariation('wght', 600), FontVariation('opsz', 13)],
              ),
            ),
          ),
          if (book.author != null) ...[
            const SizedBox(height: 6),
            Text(
              book.author!,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: interface(11, faint, height: 1.3),
            ),
          ],
        ],
      ),
    );
  }
}
