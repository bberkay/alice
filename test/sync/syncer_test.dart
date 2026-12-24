import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/paths.dart';
import 'package:alice/book/model.dart';
import 'package:alice/library/library.dart';
import 'package:alice/sync/remote.dart';
import 'package:alice/sync/s3_remote.dart';
import 'package:alice/sync/setup_code.dart';
import 'package:alice/sync/syncer.dart';

import '../library/library_screen_test.dart' show onePixel;
import '../support/fake_remote.dart';
import '../support/fake_s3.dart';
import 'sync_engine_test.dart' show epub;

const anywhere = Connection(endpoint: 'storage.example', bucket: 'b', keyId: 'i', key: 'k');

void main() {
  late FakeRemote remote;
  final folders = <Directory>[];
  final syncers = <Syncer>[];

  Library libraryOf(String device) {
    final folder = Directory.systemTemp.createTempSync('alice-syncer-$device-');
    folders.add(folder);
    return Library(
      AppPaths(folder)..create(),
      device: device,
      makeCover: (paths, meta) async {
        paths.coverFile(meta.hash).writeAsBytesSync(onePixel);
        return true;
      },
    );
  }

  Syncer syncerOf(
    Library library, {
    Connection? connection = anywhere,
    bool metered = false,
    Duration placeDelay = const Duration(milliseconds: 40),
    SyncRunner? runner,
  }) {
    final syncer = Syncer(
      library,
      connection: connection,
      runner: runner ?? runHere(remote),
      metered: () async => metered,
      placeDelay: placeDelay,
    );
    syncers.add(syncer);
    return syncer;
  }

  Future<void> wait(int milliseconds) => Future<void>.delayed(Duration(milliseconds: milliseconds));

  setUp(() => remote = FakeRemote());

  tearDown(() async {
    for (final syncer in syncers) {
      syncer.dispose();
    }
    syncers.clear();
    // Covers and parsed books may still be on their way to disk.
    await wait(50);
    for (final folder in folders) {
      folder.deleteSync(recursive: true);
    }
    folders.clear();
  });

  test('a device without a connection syncs nothing and says so', () async {
    final library = libraryOf('desktop');
    final syncer = syncerOf(library, connection: null);
    await library.add(epub('Walden'), name: 'Walden.epub');

    expect(syncer.connected, isFalse);
    expect(syncer.setupCode, isNull);
    await syncer.sync();
    await wait(1200);
    expect(remote.lists, 0);
    expect(syncer.lastSynced, isNull);
  });

  test('books and places cross from one device to the other', () async {
    final desktop = libraryOf('desktop');
    final phone = libraryOf('phone');
    final fromDesktop = syncerOf(desktop);
    final toPhone = syncerOf(phone);
    final meta = await desktop.add(epub('Walden'), name: 'Walden.epub');
    desktop.saveState(meta.hash, const Position(0, 1), 0.5);

    await fromDesktop.sync();
    expect(fromDesktop.failure, isNull);
    expect(fromDesktop.lastSynced, isNotNull);

    final arrivals = <String>[];
    phone.arrivals.listen(arrivals.add);
    await toPhone.sync();
    // The library needs no reading from disk again to know.
    expect(phone.books.single.title, 'Walden');
    expect(phone.isHere(phone.books.single), isTrue);
    expect(phone.stateOf(meta.hash)!.position, const Position(0, 1));
    expect(arrivals, [meta.hash]);
    // The book is taken apart for reading as soon as it has come.
    await wait(300);
    expect(phone.paths.parsedFolder(meta.hash).existsSync(), isTrue);
    expect(await phone.open(phone.books.single).timeout(const Duration(seconds: 5)), isNotNull);
    // And the time of the last sync is still known after a restart.
    expect(syncerOf(phone).lastSynced, isNotNull);
  });

  test('the place this device had is kept, once, when a newer one takes over', () async {
    final desktop = libraryOf('desktop');
    final phone = libraryOf('phone');
    final meta = await desktop.add(epub('Walden'), name: 'Walden.epub');
    desktop.saveState(meta.hash, const Position(0, 1), 0.1);
    await syncerOf(desktop).sync();
    final toPhone = syncerOf(phone);
    await toPhone.sync();
    // The first place a device hears of replaces none.
    expect(phone.takePrevious(meta.hash), isNull);

    phone.saveState(meta.hash, const Position(0, 2), 0.2);
    await toPhone.sync();
    final toDesktop = syncerOf(desktop);
    await toDesktop.sync();
    expect(desktop.stateOf(meta.hash)!.position, const Position(0, 2));
    // It outlasts a restart of the app, and is given once.
    final restarted = Library(desktop.paths, device: 'desktop', makeCover: (paths, meta) async => false);
    expect(restarted.takePrevious(meta.hash)!.position, const Position(0, 1));
    expect(restarted.takePrevious(meta.hash), isNull);
    expect(desktop.takePrevious(meta.hash)!.position, const Position(0, 1));
  });

  test('a place is sent by itself a little after the reader moves on', () async {
    final library = libraryOf('desktop');
    final syncer = syncerOf(library);
    final meta = await library.add(epub('Walden'), name: 'Walden.epub');
    await syncer.sync();
    remote.sent.clear();
    remote.lists = 0;

    library.saveState(meta.hash, const Position(0, 1), 0.1);
    library.saveState(meta.hash, const Position(0, 1, 9), 0.2);
    expect(remote.sent, isEmpty);
    await wait(200);
    expect(remote.sent, ['state/${meta.hash}.json']);
    expect(remote.lists, 0);
    final sent = jsonDecode(utf8.decode(remote.files['state/${meta.hash}.json']!)) as Map<String, dynamic>;
    expect((sent['position'] as Map<String, dynamic>)['offset'], 9);
  });

  test('adding or removing a book syncs soon after', () async {
    final library = libraryOf('desktop');
    syncerOf(library);
    final meta = await library.add(epub('Walden'), name: 'Walden.epub');
    await library.add(epub('A Room'), name: 'A Room.epub');
    await wait(1400);
    expect(remote.lists, 1);
    expect(remote.files.keys.where((name) => name.startsWith('books/')), hasLength(2));

    library.remove(meta.hash);
    await wait(1400);
    expect(remote.files.keys.where((name) => name.startsWith('books/')), hasLength(1));
  });

  test('when a sync ends, the time of it is on disk already and its file is let go of', () async {
    final library = libraryOf('desktop');
    final syncer = syncerOf(library);
    // Forgetting the connection right then deletes the file, which Windows
    // refuses while it is still being written.
    final found = <String>[];
    syncer.addListener(() {
      if (syncer.lastSynced == null) return;
      final file = library.paths.synced;
      found.add(file.existsSync() ? file.readAsStringSync() : 'nothing');
    });
    await syncer.sync();
    expect(found, [syncer.lastSynced!.toUtc().toIso8601String()]);
  });

  test('a sync asked for during a sync is followed by another', () async {
    final library = libraryOf('desktop');
    final syncer = syncerOf(library);
    await library.add(epub('Walden'), name: 'Walden.epub');
    final states = <bool>[];
    syncer.addListener(() => states.add(syncer.running));

    final first = syncer.sync();
    final second = syncer.sync();
    expect(identical(first, second), isTrue);
    await first;
    await wait(100);
    expect(remote.lists, 2);
    expect(states.first, isTrue);
    expect(states.last, isFalse);
    expect(syncer.running, isFalse);
  });

  test('a sync that has only just run is not run again for the asking', () async {
    final library = libraryOf('desktop');
    final syncer = syncerOf(library);
    syncer.syncUnlessFresh();
    await wait(100);
    expect(remote.lists, 1);
    // As when the app comes to the front and a book is opened right away.
    syncer.syncUnlessFresh();
    syncer.syncUnlessFresh();
    await wait(100);
    expect(remote.lists, 1);
    // Asked for outright, it runs all the same.
    await syncer.sync();
    expect(remote.lists, 2);
  });

  test('says why a sync did not go through, and whether waiting will mend it', () async {
    final library = libraryOf('desktop');
    final syncer = syncerOf(library);
    remote.offline = true;
    await syncer.sync();
    expect(syncer.failure, 'No connection');
    expect(syncer.needsAttention, isFalse);
    expect(syncer.lastSynced, isNull);

    remote.offline = false;
    remote.refusal = const RemoteFailure('The storage does not accept this key (403)');
    await syncer.sync();
    expect(syncer.failure, contains('does not accept this key'));
    expect(syncer.needsAttention, isTrue);

    remote.refusal = null;
    await syncer.sync();
    expect(syncer.failure, isNull);
    expect(syncer.needsAttention, isFalse);
  });

  test('over a connection that costs, a book comes when it is asked for', () async {
    final desktop = libraryOf('desktop');
    final meta = await desktop.add(epub('Walden'), name: 'Walden.epub');
    await syncerOf(desktop).sync();

    final phone = libraryOf('phone');
    final syncer = syncerOf(phone, metered: true);
    await syncer.sync();
    final known = phone.books.single;
    expect(phone.isHere(known), isFalse);
    expect(remote.fetched, isEmpty);

    final fetch = syncer.fetchBook(known);
    expect(syncer.isFetching(meta.hash), isTrue);
    // Asked for twice, it is fetched once.
    expect(identical(syncer.fetchBook(known), fetch), isTrue);
    await fetch;
    expect(syncer.isFetching(meta.hash), isFalse);
    expect(phone.isHere(known), isTrue);
    expect(remote.fetched, ['books/${meta.hash}.epub']);
  });

  test('a book that is not in the storage yet cannot be fetched, and that is said', () async {
    final desktop = libraryOf('desktop');
    await desktop.add(epub('Walden'), name: 'Walden.epub');
    await syncerOf(desktop, metered: true).sync();

    final phone = libraryOf('phone');
    final syncer = syncerOf(phone);
    await syncer.sync();
    await expectLater(
      syncer.fetchBook(phone.books.single),
      throwsA(isA<RemoteFailure>().having((failure) => failure.missing, 'missing', isTrue)),
    );
    expect(syncer.isFetching(phone.books.single.hash), isFalse);
  });

  group('a setup code', () {
    test('connects a device once the storage has answered', () async {
      final library = libraryOf('phone');
      final syncer = syncerOf(library, connection: null);
      final code = writeSetupCode(anywhere);

      expect(await syncer.connect('nothing of the kind'), 'That is not a setup code');
      remote.offline = true;
      expect(await syncer.connect(code), 'No connection');
      expect(syncer.connected, isFalse);
      expect(library.paths.connection.existsSync(), isFalse);

      remote.offline = false;
      expect(await syncer.connect(code), isNull);
      expect(syncer.connected, isTrue);
      expect(syncer.setupCode, code);
      // It is still connected the next time the app starts.
      final again = Syncer(library, runner: runHere(remote), metered: () async => false);
      syncers.add(again);
      expect(again.connected, isTrue);
      expect(again.setupCode, code);
    });

    test('for another storage starts afresh there, and loses nothing here', () async {
      final library = libraryOf('phone');
      final syncer = syncerOf(library, connection: null);
      final meta = await library.add(epub('Walden'), name: 'Walden.epub');
      library.saveState(meta.hash, const Position(0, 1), 0.5);
      expect(await syncer.connect(writeSetupCode(anywhere)), isNull);
      await syncer.sync();
      expect(remote.files, hasLength(4));

      // The same code again changes nothing; the storage is not asked to take anything twice.
      remote.sent.clear();
      expect(await syncer.connect(writeSetupCode(anywhere)), isNull);
      await syncer.sync();
      expect(remote.sent, isEmpty);

      // Another storage, which is empty, gets everything.
      final elsewhere = FakeRemote();
      final moved = syncerOf(library, runner: runHere(elsewhere));
      const other = Connection(endpoint: 'storage.example', bucket: 'b', keyId: 'i', key: 'k', folder: 'other/');
      expect(await moved.connect(writeSetupCode(other)), isNull);
      await moved.sync();
      expect(elsewhere.files, hasLength(4));
      expect(library.stateOf(meta.hash)!.position, const Position(0, 1));
    });

    test('can be forgotten: the device keeps its books and syncs no more', () async {
      final library = libraryOf('phone');
      final syncer = syncerOf(library);
      final meta = await library.add(epub('Walden'), name: 'Walden.epub');
      await syncer.sync();
      final lists = remote.lists;

      syncer.forget();
      expect(syncer.connected, isFalse);
      expect(syncer.lastSynced, isNull);
      expect(library.paths.connection.existsSync(), isFalse);
      library.saveState(meta.hash, const Position(0, 1), 0.5);
      await syncer.sync();
      await wait(150);
      expect(remote.lists, lists);
      expect(library.books.single.title, 'Walden');
      expect(remote.files, hasLength(3));
      expect(syncerOf(library, connection: null).connected, isFalse);
    });
  });

  group('away from the screen, against a storage that is spoken to for real', () {
    late FakeS3 s3;

    setUp(() async => s3 = await FakeS3.start());
    tearDown(() => s3.stop());

    test('a library crosses whole', () async {
      final desktop = libraryOf('desktop');
      final meta = await desktop.add(epub('Walden'), name: 'Walden.epub');
      desktop.saveState(meta.hash, const Position(0, 1), 0.5);
      final from = Syncer(desktop, connection: s3.connection(), metered: () async => false);
      syncers.add(from);
      await from.sync();
      expect(from.failure, isNull);
      expect(s3.files.keys.toSet(), {
        'meta/${meta.hash}.json',
        'state/${meta.hash}.json',
        'covers/${meta.hash}.png',
        'books/${meta.hash}.epub',
      });

      final phone = libraryOf('phone');
      final to = Syncer(phone, connection: s3.connection(), metered: () async => false);
      syncers.add(to);
      await to.sync();
      expect(to.failure, isNull);
      expect(phone.books.single.title, 'Walden');
      expect(phone.isHere(phone.books.single), isTrue);
      expect(phone.stateOf(meta.hash)!.position, const Position(0, 1));
      expect(phone.paths.bookFile(meta.hash, 'epub').readAsBytesSync(), epub('Walden'));
    });

    test('a storage that is not there is a failure that says so, not a crash', () async {
      final library = libraryOf('desktop');
      await library.add(epub('Walden'), name: 'Walden.epub');
      final connection = s3.connection();
      await s3.stop();
      final syncer = Syncer(library, connection: connection, metered: () async => false);
      syncers.add(syncer);
      await syncer.sync();
      expect(syncer.failure, 'No connection');
      expect(syncer.needsAttention, isFalse);
    });

    test('a wrong key is a failure that needs seeing to', () async {
      final library = libraryOf('desktop');
      final syncer = Syncer(
        library,
        connection: s3.connection(key: 'another'),
        metered: () async => false,
      );
      syncers.add(syncer);
      await syncer.sync();
      expect(syncer.failure, contains('does not accept this key'));
      expect(syncer.needsAttention, isTrue);
    });
  });
}
