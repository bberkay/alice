import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/ago.dart';
import '../app/app_mark.dart';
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
import 'cover_colour.dart';
import 'library.dart';

/// The books: their covers, the one read most recently first, each with its
/// name and how far it has been read under it; a "+" to add more, and a gear
/// that leads to the few settings.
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
  final _scroll = ScrollController();
  var _adding = 0;
  var _typed = '';

  late final AppLifecycleListener _returning;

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
    // "Two hours ago" is said afresh whenever the app is come back to.
    _returning = AppLifecycleListener(onResume: () => setState(() {}));
    Diagnostics.instance?.libraryPosition = () => _scroll.hasClients ? _scroll.offset : 0;
    // The covers are drawn anew once the switches for a trial are known.
    Diagnostics.instance?.onFlags = () {
      if (mounted) setState(() {});
    };
  }

  @override
  void dispose() {
    _returning.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// A book was opened with Alice from elsewhere. Whatever is on screen makes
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
          aliceRoute<void>(
            (context) =>
                PdfReaderScreen(library: library, settings: settings, translator: translator, meta: meta, file: file),
          ),
        );
      } else {
        final book = await library.open(meta);
        if (!mounted) return;
        await Navigator.of(context).push(
          aliceRoute<void>(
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
    Navigator.of(context).push(aliceRoute<void>((context) => SettingsScreen(settings: settings, syncer: syncer)));
  }

  void _tell(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // What a book is, and removing it.

  Future<void> _showMenu(BookMeta meta, Offset at) async {
    final colors = AliceColors.of(context);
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
    final colors = AliceColors.of(context);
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
    final colors = AliceColors.of(context);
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
                    : _Shelf(
                        books: books,
                        // The book being read has a place of its own at the top,
                        // unless the covers are being narrowed down by typing.
                        current: _typed.isEmpty ? _library.current : null,
                        library: _library,
                        syncer: widget.syncer,
                        controller: _scroll,
                        onOpen: _open,
                        onMenu: _showMenu,
                      ),
              ),
            ],
          );
        },
      ),
    );
    if (Platform.isLinux || Platform.isWindows) {
      screen = DropTarget(
        onDragDone: (dropped) => _add([for (final file in dropped.files) () => _library.addFile(file.path)]),
        child: screen,
      );
    }
    return SystemBars(
      color: colors.background,
      // The top of the screen is the header's, to colour as it likes.
      child: Scaffold(body: SafeArea(top: false, child: screen)),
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

/// How far the covers stand from the sides of a screen this wide.
double _edgeOf(double width) => width < 600 ? 18 : 28;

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
    final colors = AliceColors.of(context);
    final ink = colors.text;
    // The name and the buttons stand a little inside the edges of the card
    // under them. Flush with it they look further out than it is, because
    // its corners are round.
    final inset = _edgeOf(MediaQuery.sizeOf(context).width) + 2;
    return Container(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      height: 52 + MediaQuery.paddingOf(context).top,
      child: Row(
        children: [
          SizedBox(width: inset),
          Expanded(
            child: typed.isEmpty
                ? Row(
                    children: [
                      // The leaf of the icon before the name: close to it, and
                      // a little low, so that it stands on the line the name is
                      // written on.
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: AppMark(size: 24, color: colors.accent),
                      ),
                      const SizedBox(width: 5),
                      Text('Alice', style: titleStyle(22, colors.accent, italic: true, weight: 500)),
                    ],
                  )
                : Row(
                    children: [
                      Flexible(
                        child: Text(
                          typed,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: interface(15, ink, weight: 500),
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
            Padding(
              padding: const EdgeInsets.all(14),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: ink)),
            )
          else
            IconButton(icon: const Icon(Icons.add), tooltip: 'Add a book', color: ink, onPressed: onAdd),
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
              color: ink,
              onPressed: onSettings,
            ),
          ),
          // A button has 12 of room around its picture, and the gear is drawn
          // 2 inside that: so its ink ends as far in as the name's begins.
          SizedBox(width: inset - 14),
        ],
      ),
    );
  }
}

/// The book being read, larger and by name, and under it the covers of the
/// others. All of it scrolls as one.
class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.books,
    required this.current,
    required this.library,
    required this.syncer,
    required this.controller,
    required this.onOpen,
    required this.onMenu,
  });

  final List<BookMeta> books;
  final BookMeta? current;
  final Library library;
  final Syncer syncer;
  final ScrollController controller;
  final void Function(BookMeta book) onOpen;
  final void Function(BookMeta book, Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final current = this.current;
    final others = [
      for (final book in books)
        if (book.hash != current?.hash) book,
    ];
    final colors = AliceColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final phone = constraints.maxWidth < 600;
        final edge = _edgeOf(constraints.maxWidth);
        final gap = phone ? 14.0 : 24.0;
        // Three across on the phone; on a window, as many as fit at about 160 wide.
        final across = phone ? 3 : ((constraints.maxWidth - 2 * edge + gap) / (160 + gap)).floor().clamp(3, 12);
        final width = (constraints.maxWidth - 2 * edge - (across - 1) * gap) / across;
        Widget cover(BookMeta book, double width) => _Cover(
          key: ValueKey(book.hash),
          book: book,
          picture: library.coverOf(book.hash),
          here: library.isHere(book),
          syncer: syncer,
          width: width,
        );
        final large = phone ? 108.0 : 132.0;
        // Under each cover, room for a line with its name and one that says
        // how far it has been read, whatever size the phone sets letters in.
        final caption = 12 + 32 * MediaQuery.textScalerOf(context).scale(13) / 13;
        // A switch for measuring what the words under the covers cost.
        final worded = !(Diagnostics.instance?.flags.contains('nocaptions') ?? false);
        return CustomScrollView(
          controller: controller,
          slivers: [
            if (current != null) ...[
              SliverToBoxAdapter(
                child: Container(
                  // A card on the page, on a ground of its own.
                  margin: EdgeInsets.fromLTRB(edge - 4, 2, edge - 4, 0),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    // The colour of the book's own cover, made quiet.
                    color: groundOf(
                      library.colourOf(current.hash),
                      dark: Theme.of(context).brightness == Brightness.dark,
                      otherwise: colors.zone,
                    ),
                    borderRadius: const BorderRadius.all(Radius.circular(18)),
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: _Continue(
                        book: current,
                        percent: ((library.stateOf(current.hash)?.progress ?? 0) * 100).floor(),
                        read: library.stateOf(current.hash)?.updated,
                        cover: cover(current, large),
                        coverWidth: large,
                        onOpen: () => onOpen(current),
                        onMenu: (at) => onMenu(current, at),
                      ),
                    ),
                  ),
                ),
              ),
              if (others.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(edge, phone ? 24 : 30, edge, 8),
                    child: Row(
                      children: [
                        Text('Library', style: titleStyle(17, colors.text)),
                        const SizedBox(width: 8),
                        Text('${others.length}', style: titleStyle(14, colors.secondary, weight: 400, italic: true)),
                        const SizedBox(width: 14),
                        Expanded(child: Container(height: 1, color: colors.border)),
                      ],
                    ),
                  ),
                ),
            ],
            SliverPadding(
              padding: EdgeInsets.fromLTRB(edge, 6, edge, edge + 12),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: across,
                  mainAxisSpacing: phone ? 12 : 20,
                  crossAxisSpacing: gap,
                  // Covers are half again as tall as they are wide.
                  mainAxisExtent: width * 1.5 + caption,
                ),
                itemCount: others.length,
                itemBuilder: (context, index) {
                  final book = others[index];
                  final state = library.stateOf(book.hash);
                  return _Shelved(
                    cover: cover(book, width),
                    coverHeight: width * 1.5,
                    title: worded ? _short(book.title) : null,
                    percent: state == null || !worded ? null : (state.progress * 100).floor(),
                    pale: !library.isHere(book),
                    onOpen: () => onOpen(book),
                    onMenu: (at) => onMenu(book, at),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A long title without what comes after its colon: "How …", "The …".
String _short(String title) {
  final colon = title.indexOf(': ');
  return title.length > 36 && colon > 3 ? title.substring(0, colon) : title;
}

/// The book that is being read: its cover, its name, how far in it the
/// reader is, as a number, and when it was last read. A tap anywhere on it
/// opens the book; a long press or a right click brings its menu.
class _Continue extends StatelessWidget {
  const _Continue({
    required this.book,
    required this.percent,
    required this.read,
    required this.cover,
    required this.coverWidth,
    required this.onOpen,
    required this.onMenu,
  });

  final BookMeta book;
  final int percent;
  final DateTime? read;
  final Widget cover;
  final double coverWidth;
  final VoidCallback onOpen;
  final void Function(Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    final wide = coverWidth > 120;
    final read = this.read;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        onLongPressStart: (details) => onMenu(details.globalPosition),
        onSecondaryTapUp: (details) => onMenu(details.globalPosition),
        child: Row(
          children: [
            SizedBox(width: coverWidth, height: coverWidth * 1.5, child: cover),
            SizedBox(width: wide ? 26 : 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Continue reading', style: interface(12.5, colors.secondary)),
                  const SizedBox(height: 7),
                  Text(
                    _short(book.title),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle(wide ? 24 : 20, colors.text, height: 1.22),
                  ),
                  if (book.author != null) ...[
                    const SizedBox(height: 5),
                    Text(
                      book.author!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: interface(13.5, colors.secondary, height: 1.3),
                    ),
                  ],
                  SizedBox(height: wide ? 12 : 9),
                  // How far in the book, and when: with what else is said of
                  // the book, not off in a corner by itself.
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '$percent%', style: interface(13.5, colors.text, weight: 600, height: 1.3)),
                        if (read != null) TextSpan(text: '  ·  ${ago(read)}'),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: interface(13.5, colors.secondary, height: 1.3),
                  ),
                  SizedBox(height: wide ? 16 : 12),
                  // In ink, which reads on a ground of any colour.
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                    decoration: BoxDecoration(
                      color: colors.text,
                      borderRadius: const BorderRadius.all(Radius.circular(20)),
                    ),
                    child: Text('Continue', style: interface(13, colors.background, weight: 600)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A book among the others: its cover, and under it its name and how far it
/// has been read, if it has been opened at all. A tap anywhere on it opens
/// the book; a long press or a right click brings its menu.
///
/// It is built as covers come into view while the shelf is moving, so there
/// is as little to it as will do.
class _Shelved extends StatelessWidget {
  const _Shelved({
    required this.cover,
    required this.coverHeight,
    required this.title,
    required this.percent,
    required this.pale,
    required this.onOpen,
    required this.onMenu,
  });

  final Widget cover;
  final double coverHeight;
  final String? title;
  final int? percent;

  /// Whether the book has yet to come from the other device.
  final bool pale;
  final VoidCallback onOpen;
  final void Function(Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    final title = this.title;
    final percent = this.percent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        onLongPressStart: (details) => onMenu(details.globalPosition),
        onSecondaryTapUp: (details) => onMenu(details.globalPosition),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: double.infinity, height: coverHeight, child: cover),
            if (title != null) ...[
              const SizedBox(height: 9),
              Text(
                title,
                // One line, so that the covers stand in even rows.
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: interface(12.5, pale ? colors.secondary : colors.text, height: 1.3),
              ),
            ],
            if (percent != null) ...[
              const SizedBox(height: 2),
              Text('$percent%', style: interface(11.5, colors.secondary, height: 1.3)),
            ],
          ],
        ),
      ),
    );
  }
}

/// The picture of a book's cover, lying on the page.
class _Cover extends StatelessWidget {
  const _Cover({
    super.key,
    required this.book,
    required this.picture,
    required this.here,
    required this.syncer,
    required this.width,
  });

  final BookMeta book;
  final File picture;

  /// Whether the book's file is on this device. One that is not is shown
  /// paler, and is fetched when it is opened.
  final bool here;
  final Syncer syncer;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // A switch for measuring what the shadows and the folds cost.
    final lying = here && !(Diagnostics.instance?.flags.contains('flatcovers') ?? false);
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
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.card,
        // Covers lie on the page as books do: nearly square corners, a
        // soft shadow under them. A book that is not here yet lies flat.
        borderRadius: const BorderRadius.all(Radius.circular(3)),
        // On a dark page a shadow does not show: a fine edge does.
        border: dark ? Border.all(color: colors.border) : null,
        boxShadow: lying
            ? [
                BoxShadow(
                  color: dark ? const Color(0x80000000) : const Color(0x2E3A1F24),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: dark ? const Color(0x66000000) : const Color(0x243A1F24),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      // The fold where a book's cover meets its spine.
      foregroundDecoration: lying
          ? const BoxDecoration(
              gradient: LinearGradient(
                stops: [0, 0.022, 0.05, 0.09],
                colors: [Color(0x1F000000), Color(0x26FFFFFF), Color(0x12000000), Color(0x00000000)],
              ),
            )
          : null,
      child: cover,
    );
  }
}

/// The cover drawn for a book that has no picture of its own: its name and
/// its writer, set as on a plain cloth binding.
class _Named extends StatelessWidget {
  const _Named({required this.book, required this.pale});

  /// The cloths such books are bound in.
  static const _cloths = [
    Color(0xFF5A4332),
    Color(0xFF2C3B57),
    Color(0xFF7A5C2A),
    Color(0xFF4A3350),
    Color(0xFF7B1E36),
    Color(0xFF3A3632),
  ];

  final BookMeta book;
  final bool pale;

  @override
  Widget build(BuildContext context) {
    // The same book always wears the same cloth.
    final cloth = _cloths[int.parse(book.hash.substring(0, 6), radix: 16) % _cloths.length];
    final ink = const Color(0xFFF6ECE9).withValues(alpha: pale ? 0.55 : 1);
    return ColoredBox(
      color: cloth.withValues(alpha: pale ? 0.45 : 1),
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: DecoratedBox(
          decoration: BoxDecoration(border: Border.all(color: ink.withValues(alpha: 0.35))),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    book.title,
                    textAlign: TextAlign.center,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle(13, ink, height: 1.28),
                  ),
                ),
                if (book.author != null) ...[
                  Container(
                    width: 18,
                    height: 1,
                    margin: const EdgeInsets.symmetric(vertical: 8),
                    color: ink.withValues(alpha: 0.5),
                  ),
                  Text(
                    book.author!,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: interface(10.5, ink.withValues(alpha: 0.85), height: 1.3),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
