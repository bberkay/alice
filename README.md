# Leaf

A personal e-book reader for Linux and Android. It opens EPUB and PDF files,
keeps the reading place in sync between the two devices, and translates
selected text.

`PLAN.md` describes what Leaf is and how it is being built. `probe/` holds the
tests that were run on the phone and the desktop before building started.

## Working on it

Flutter is installed in `~/.local/share/flutter` and is not on the `PATH`.

```sh
flutter analyze
flutter test                              # includes the owner's books in ~/Books when they are there
flutter run -d linux
dart run tool/inspect_epub.dart book.epub # what the parser makes of a book
```

## Licence

MIT. The bundled fonts, Literata and Inter, are under the SIL Open Font
License; see `assets/fonts`.
