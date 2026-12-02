import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app/diagnostics.dart';
import '../app/settings.dart';
import '../app/theme.dart';
import '../epub/epub_parser.dart';
import '../pdf/pdf_reader.dart';
import '../reader/reader_screen.dart';
import 'library.dart';

/// The books on this device. For now a plain list; the cover grid comes with
/// the library milestone.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.library, required this.settings, this.openAtStart});

  final Library library;
  final Settings settings;

  /// A file to add and open as soon as the app starts.
  final String? openAtStart;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  var _busy = false;

  @override
  void initState() {
    super.initState();
    final path = widget.openAtStart;
    if (path != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _addAndOpen(() => widget.library.addFile(path)));
    }
  }

  Future<void> _pick() async {
    const books = XTypeGroup(
      label: 'Books',
      extensions: ['epub', 'pdf'],
      mimeTypes: ['application/epub+zip', 'application/pdf'],
    );
    final file = await openFile(acceptedTypeGroups: [books]);
    if (file == null) return;
    // What was picked is a file wherever the system can hand one over.
    if (file.path.isNotEmpty && File(file.path).existsSync()) {
      await _addAndOpen(() => widget.library.addFile(file.path));
    } else {
      final bytes = await file.readAsBytes();
      await _addAndOpen(() => widget.library.add(bytes, name: file.name));
    }
  }

  Future<void> _addAndOpen(Future<BookMeta> Function() add) async {
    setState(() => _busy = true);
    try {
      final meta = await add();
      if (mounted) await _open(meta);
    } on BookFormatException catch (error) {
      if (mounted) _tell(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(BookMeta meta) async {
    Diagnostics.instance?.opening(meta.title);
    final library = widget.library;
    final settings = widget.settings;
    try {
      if (meta.format == 'pdf') {
        final file = library.paths.bookFile(meta.hash, 'pdf');
        await Navigator.of(context).push(
          leafRoute<void>((context) => PdfReaderScreen(library: library, settings: settings, meta: meta, file: file)),
        );
        return;
      }
      final book = await library.open(meta);
      if (!mounted) return;
      await Navigator.of(
        context,
      ).push(leafRoute<void>((context) => ReaderScreen(library: library, settings: settings, meta: meta, book: book)));
    } on BookFormatException catch (error) {
      if (mounted) _tell(error.message);
    }
  }

  void _tell(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    return SystemBars(
      color: colors.background,
      child: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: widget.library,
            builder: (context, child) {
              final books = widget.library.books;
              return Column(
                children: [
                  SizedBox(
                    height: 56,
                    child: Row(
                      children: [
                        const SizedBox(width: 20),
                        Expanded(child: Text('Leaf', style: interface(18, colors.text, weight: 600))),
                        if (_busy)
                          const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          )
                        else
                          IconButton(icon: const Icon(Icons.add), tooltip: 'Add a book', onPressed: _pick),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                  Expanded(
                    child: books.isEmpty
                        ? Center(child: Text('Add a book with +', style: interface(14, colors.secondary)))
                        : ListView.builder(
                            itemCount: books.length,
                            itemBuilder: (context, index) {
                              final book = books[index];
                              final progress = widget.library.stateOf(book.hash)?.progress;
                              final details = [
                                ?book.author,
                                if (progress != null) '${(progress * 100).floor()}%',
                              ].join(' · ');
                              return InkWell(
                                onTap: () => _open(book),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(book.title, style: interface(15, colors.text, weight: 500, height: 1.3)),
                                      if (details.isNotEmpty)
                                        Text(details, style: interface(13, colors.secondary, height: 1.5)),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
