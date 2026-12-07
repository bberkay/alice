import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/paths.dart';
import 'package:alice/book/model.dart';
import 'package:alice/library/library.dart';
import 'package:alice/sync/remote.dart';
import 'package:alice/sync/sync_engine.dart';

import '../library/library_screen_test.dart' show onePixel;
import '../support/epub_fixture.dart';
import '../support/fake_remote.dart';

/// A device for these tests: a library in a folder of its own, and what a
/// sync told it had changed.
class Device {
  Device(this.name, this.remote) : folder = Directory.systemTemp.createTempSync('alice-sync-$name-') {
    paths = AppPaths(folder)..create();
    library = open();
  }

  final String name;
  final FakeRemote remote;
  final Directory folder;
  late final AppPaths paths;
  late Library library;
  final changes = <String>[];

  /// The library as it is on disk, as after starting the app again.
  Library open() => library = Library(
    paths,
    device: name,
    makeCover: (paths, meta) async {
      paths.coverFile(meta.hash).writeAsBytesSync(onePixel);
      return true;
    },
  );

  Future<void> sync({bool moveBooks = true}) async {
    changes.clear();
    await SyncEngine(paths, remote, moveBooks: moveBooks, onChange: changes.add).run();
    open();
  }

  Future<BookMeta> add(String title) async {
    final meta = await library.add(epub(title), name: '$title.epub');
    // The cover is made after the book is in.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return meta;
  }

  bool has(String name) => File('${folder.path}/$name').existsSync();
}

/// The same bytes for the same title every time: a book made twice would
/// differ by the time written in it, and be two books.
Uint8List epub(String title) {
  return _made[title] ??= buildEpub(title: title, chapters: {'a.xhtml': xhtml('<p>Text of $title.</p>')});
}

final _made = <String, Uint8List>{};

void main() {
  late FakeRemote remote;
  late Device desktop;
  late Device phone;

  setUp(() {
    remote = FakeRemote();
    desktop = Device('desktop', remote);
    phone = Device('phone', remote);
  });

  tearDown(() {
    desktop.folder.deleteSync(recursive: true);
    phone.folder.deleteSync(recursive: true);
  });

  test('a book added on one device comes to the other, whole', () async {
    final meta = await desktop.add('Walden');
    desktop.library.saveState(meta.hash, const Position(0, 1, 5), 0.4);
    await desktop.sync();

    expect(remote.files.keys.toSet(), {
      'meta/${meta.hash}.json',
      'state/${meta.hash}.json',
      'covers/${meta.hash}.png',
      'books/${meta.hash}.epub',
    });
    expect(phone.library.books, isEmpty);

    await phone.sync();
    final arrived = phone.library.books.single;
    expect(arrived.title, 'Walden');
    expect(phone.library.isHere(arrived), isTrue);
    expect(phone.paths.bookFile(meta.hash, 'epub').readAsBytesSync(), epub('Walden'));
    expect(phone.paths.coverFile(meta.hash).existsSync(), isTrue);
    expect(phone.library.stateOf(meta.hash)!.position, const Position(0, 1, 5));
    expect(phone.library.stateOf(meta.hash)!.device, 'desktop');
    expect(
      phone.changes,
      containsAll([
        'meta/${meta.hash}.json',
        'state/${meta.hash}.json',
        'covers/${meta.hash}.png',
        'books/${meta.hash}.epub',
      ]),
    );
    // Nothing is left over from the fetching.
    expect(phone.paths.books.listSync(), hasLength(1));
  });

  test('a run with nothing to settle only asks what is there', () async {
    await desktop.add('Walden');
    await desktop.sync();
    await phone.sync();
    remote.sent.clear();
    remote.fetched.clear();
    remote.reads = 0;
    remote.lists = 0;

    await desktop.sync();
    await phone.sync();
    expect(remote.lists, 2);
    expect(remote.sent, isEmpty);
    expect(remote.fetched, isEmpty);
    expect(remote.reads, 0);
    expect(desktop.changes, isEmpty);
    expect(phone.changes, isEmpty);
  });

  test('the place read last wins, whichever device syncs first', () async {
    final meta = await desktop.add('Walden');
    await desktop.sync();
    await phone.sync();

    // Both read on without a connection, the phone later.
    desktop.library.saveState(meta.hash, const Position(0, 1), 0.2);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    phone.library.saveState(meta.hash, const Position(0, 2), 0.6);

    await desktop.sync();
    await phone.sync();
    expect(phone.library.stateOf(meta.hash)!.position, const Position(0, 2));
    expect(phone.changes, isEmpty);
    await desktop.sync();
    expect(desktop.library.stateOf(meta.hash)!.position, const Position(0, 2));
    expect(desktop.library.stateOf(meta.hash)!.device, 'phone');
    expect(desktop.changes, ['state/${meta.hash}.json']);

    // And the other way round: the later place is the one that syncs first.
    phone.library.saveState(meta.hash, const Position(0, 0, 3), 0.1);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    desktop.library.saveState(meta.hash, const Position(0, 0, 9), 0.3);
    await desktop.sync();
    await phone.sync();
    await desktop.sync();
    expect(desktop.library.stateOf(meta.hash)!.position, const Position(0, 0, 9));
    expect(phone.library.stateOf(meta.hash)!.position, const Position(0, 0, 9));
  });

  test('a book removed on one device goes from the other and from the storage', () async {
    final walden = await desktop.add('Walden');
    final room = await desktop.add('A Room');
    desktop.library.saveState(walden.hash, const Position(0, 1), 0.5);
    await desktop.sync();
    await phone.sync();
    // The phone has taken it apart for reading and looked a word up in it.
    await phone.library.open(phone.library.books.firstWhere((book) => book.hash == walden.hash));
    phone.paths.translationFile(walden.hash)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{}');

    desktop.library.remove(walden.hash);
    await desktop.sync();
    expect(remote.files.keys.where((name) => name.contains(walden.hash)), ['meta/${walden.hash}.json']);

    await phone.sync();
    expect(phone.library.books.single.hash, room.hash);
    expect(phone.library.removed.single.hash, walden.hash);
    for (final left in ['books/${walden.hash}.epub', 'state/${walden.hash}.json', 'covers/${walden.hash}.png']) {
      expect(phone.has(left), isFalse, reason: left);
    }
    expect(phone.paths.translationFile(walden.hash).existsSync(), isFalse);
    expect(phone.paths.parsedFolder(walden.hash).existsSync(), isFalse);
    // It does not come back.
    await desktop.sync();
    await phone.sync();
    expect(desktop.library.books.single.hash, room.hash);
    expect(remote.files.keys.where((name) => name.contains(walden.hash)), ['meta/${walden.hash}.json']);
  });

  test('a removed book that is added again is a book again, everywhere', () async {
    final meta = await desktop.add('Walden');
    await desktop.sync();
    await phone.sync();
    phone.library.remove(meta.hash);
    await phone.sync();
    await desktop.sync();
    expect(desktop.library.books, isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    await phone.add('Walden');
    await phone.sync();
    await desktop.sync();
    expect(desktop.library.books.single.title, 'Walden');
    expect(desktop.library.isHere(desktop.library.books.single), isTrue);
    expect(desktop.library.removed, isEmpty);
  });

  test('without a connection nothing is lost, and the next run settles it', () async {
    final meta = await desktop.add('Walden');
    remote.offline = true;
    await expectLater(desktop.sync, throwsA(isA<RemoteFailure>().having((f) => f.offline, 'offline', isTrue)));
    desktop.library.saveState(meta.hash, const Position(0, 1), 0.5);
    expect(remote.files, isEmpty);

    remote.offline = false;
    await desktop.sync();
    await phone.sync();
    expect(phone.library.stateOf(meta.hash)!.position, const Position(0, 1));
  });

  test('a run that breaks off in the middle is carried on by the next', () async {
    for (final title in ['One', 'Two', 'Three']) {
      final meta = await desktop.add(title);
      desktop.library.saveState(meta.hash, const Position(0, 1), 0.5);
    }
    for (var allowed = 1; allowed < 40; allowed++) {
      remote.failAfter = allowed;
      try {
        await desktop.sync();
        break;
      } on RemoteFailure {
        // Again, with one more request let through than the last time.
      }
    }
    remote.failAfter = null;
    expect(remote.files, hasLength(12));
    // No file was sent twice for having been sent before the break.
    expect(remote.sent.toSet(), hasLength(remote.sent.length));

    await phone.sync();
    expect(phone.library.books, hasLength(3));
    expect(phone.library.books.every(phone.library.isHere), isTrue);
  });

  test('an emptied storage is filled again, not obeyed', () async {
    final meta = await desktop.add('Walden');
    desktop.library.saveState(meta.hash, const Position(0, 1), 0.5);
    await desktop.sync();
    remote.files.clear();

    await desktop.sync();
    expect(desktop.library.books.single.title, 'Walden');
    expect(desktop.library.stateOf(meta.hash)!.position, const Position(0, 1));
    expect(remote.files, hasLength(4));
  });

  test('over a connection that costs, everything but the books themselves moves', () async {
    final meta = await desktop.add('Walden');
    await desktop.sync(moveBooks: false);
    expect(remote.files.keys.toSet(), {'meta/${meta.hash}.json', 'covers/${meta.hash}.png'});
    await desktop.sync();

    await phone.sync(moveBooks: false);
    final known = phone.library.books.single;
    expect(known.title, 'Walden');
    expect(phone.library.isHere(known), isFalse);
    expect(phone.paths.coverFile(meta.hash).existsSync(), isTrue);

    // Asked for, it comes all the same.
    await SyncEngine(phone.paths, remote, onChange: phone.changes.add).fetchBook(known.hash, known.format);
    expect(phone.open().isHere(known), isTrue);
    expect(phone.changes.last, 'books/${meta.hash}.epub');
  });

  test('a book that arrives damaged is not kept', () async {
    final meta = await desktop.add('Walden');
    await desktop.sync();
    remote.files['books/${meta.hash}.epub'] = Uint8List.fromList([1, 2, 3]);

    await expectLater(phone.sync, throwsA(isA<RemoteFailure>()));
    expect(phone.paths.books.listSync(), isEmpty);
    // The rest of it is there, and the book can still come later.
    expect(phone.open().books.single.title, 'Walden');
  });

  test('the place of a book being read is sent by itself', () async {
    final meta = await desktop.add('Walden');
    await desktop.sync();
    await phone.sync();
    remote.sent.clear();
    remote.lists = 0;

    desktop.library.saveState(meta.hash, const Position(0, 1, 2), 0.3);
    await SyncEngine(desktop.paths, remote).sendPlace(meta.hash);
    expect(remote.sent, ['state/${meta.hash}.json']);
    expect(remote.lists, 0);
    // Sent once: the same place again asks nothing of the storage.
    await SyncEngine(desktop.paths, remote).sendPlace(meta.hash);
    expect(remote.sent, hasLength(1));

    await phone.sync();
    expect(phone.library.stateOf(meta.hash)!.position, const Position(0, 1, 2));
    // And the whole run after it has nothing left to send.
    await desktop.sync();
    expect(remote.sent, hasLength(1));
  });

  test('what does not belong in the storage is left alone and kept out', () async {
    final meta = await desktop.add('Walden');
    await desktop.sync();
    final other = 'f' * 64;
    remote.files['meta/../escape.json'] = utf8.encode('{}');
    remote.files['meta/$other.json'] = utf8.encode(jsonEncode({...meta.toJson(), 'hash': '../../elsewhere'}));
    remote.files['state/$other.json'] = utf8.encode('not json');
    remote.files['notes.txt'] = utf8.encode('mine');

    await phone.sync();
    expect(phone.library.books.single.hash, meta.hash);
    expect(phone.paths.meta.listSync(), hasLength(1));
    expect(File('${phone.folder.parent.path}/escape.json').existsSync(), isFalse);
    expect(remote.files.containsKey('notes.txt'), isTrue);
  });

  test('a place that changes while the newer one is on its way is not overwritten', () async {
    final meta = await desktop.add('Walden');
    desktop.library.saveState(meta.hash, const Position(0, 1), 0.1);
    await desktop.sync();
    await phone.sync();
    desktop.library.saveState(meta.hash, const Position(0, 2), 0.2);
    await desktop.sync();

    // The phone's reader moves just as the phone is reading the desktop's place.
    remote.onRead = (name) {
      if (name.startsWith('state/')) phone.library.saveState(meta.hash, const Position(0, 3), 0.3);
    };
    await phone.sync();
    remote.onRead = null;
    expect(phone.library.stateOf(meta.hash)!.position, const Position(0, 3));
    // The next run finds two changed places and takes the later: the phone's.
    await phone.sync();
    await desktop.sync();
    expect(desktop.library.stateOf(meta.hash)!.position, const Position(0, 3));
  });
}
