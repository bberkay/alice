import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/diagnostics.dart';
import '../app/incoming.dart';
import '../app/settings.dart';
import '../app/theme.dart';
import '../epub/epub_parser.dart';
import '../pdf/pdf_reader.dart';
import '../reader/reader_screen.dart';
import '../translate/translator.dart';
import 'library.dart';

/// The books on this device: nothing but their covers, the one read most
/// recently first, and a "+" to add more.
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
    this.openAtStart,
  });

  final Library library;
  final Settings settings;
  final Translator translator;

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
    Incoming.listen((path) async {
      await _add([() => _library.addFile(path)]);
      // What another app handed over was copied for Leaf alone.
      File(path).delete().ignore();
    });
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
    Diagnostics.instance?.opening(meta.title);
    final library = _library;
    final settings = widget.settings;
    final translator = widget.translator;
    try {
      if (meta.format == 'pdf') {
        final file = library.paths.bookFile(meta.hash, 'pdf');
        await Navigator.of(context).push(
          leafRoute<void>(
            (context) =>
                PdfReaderScreen(library: library, settings: settings, translator: translator, meta: meta, file: file),
          ),
        );
        return;
      }
      final book = await library.open(meta);
      if (!mounted) return;
      await Navigator.of(context).push(
        leafRoute<void>(
          (context) =>
              ReaderScreen(library: library, settings: settings, translator: translator, meta: meta, book: book),
        ),
      );
    } on BookFormatException catch (error) {
      if (mounted) _tell(error.message);
    }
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
    if (chosen == 'remove') _library.remove(meta.hash);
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
              _Header(typed: _typed, adding: _adding > 0, onClear: () => setState(() => _typed = ''), onAdd: _pick),
              Expanded(
                child: books.isEmpty
                    ? Center(
                        child: Text(
                          _typed.isEmpty ? 'Add a book with +' : 'No book has that in its title',
                          style: interface(14, colors.secondary),
                        ),
                      )
                    : _Covers(books: books, library: _library, onOpen: _open, onMenu: _showMenu),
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
  const _Header({required this.typed, required this.adding, required this.onClear, required this.onAdd});

  final String typed;
  final bool adding;
  final VoidCallback onClear;
  final VoidCallback onAdd;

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
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _Covers extends StatelessWidget {
  const _Covers({required this.books, required this.library, required this.onOpen, required this.onMenu});

  final List<BookMeta> books;
  final Library library;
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
    required this.width,
    required this.onOpen,
    required this.onMenu,
  });

  final BookMeta book;
  final File picture;
  final double width;
  final VoidCallback onOpen;
  final void Function(Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    final named = _Named(book: book);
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
            // A book without a picture of its cover is shown by its name.
            child: picture.existsSync()
                ? Image.file(
                    picture,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                    cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
                    gaplessPlayback: true,
                    semanticLabel: book.title,
                    errorBuilder: (context, error, stack) => named,
                  )
                : named,
          ),
        ),
      ),
    );
  }
}

class _Named extends StatelessWidget {
  const _Named({required this.book});

  final BookMeta book;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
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
                color: colors.text,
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
              style: interface(11, colors.secondary, height: 1.3),
            ),
          ],
        ],
      ),
    );
  }
}
