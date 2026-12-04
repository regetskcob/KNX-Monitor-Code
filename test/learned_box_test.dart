import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/model/installation.dart';
import 'package:knx_monitor/model/learned_share.dart';
import 'package:knx_monitor/platform/addon.dart';
import 'package:knx_monitor/platform/box_link.dart';
import 'package:knx_monitor/platform/storage.dart';
import 'package:knx_monitor/platform/storage_io.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The server's data folder: compares like the server (`X-Busclear-Based-On`), and lets a phone
/// write right after a read.
class _ServerFolder implements AppStorage, ConditionalWrite {
  _ServerFolder(this.base);

  final AppStorage base;
  Future<void> Function()? afterRead;
  int conflicts = 0;

  @override
  Future<String?> read(String path) async {
    final text = await base.read(path);
    final hook = afterRead;
    afterRead = null;
    if (hook != null) await hook();
    return text;
  }

  @override
  Future<bool> writeIfUnchanged(String path, String text, {required String basedOn}) async {
    if (contentHash(await base.read(path)) != basedOn) {
      conflicts++;
      return false;
    }
    await base.write(path, text);
    return true;
  }

  @override
  Future<void> write(String path, String text) => base.write(path, text);
  @override
  Future<void> append(String path, String text) => base.append(path, text);
  @override
  Future<List<StoredFile>> list(String dir) => base.list(dir);
  @override
  Future<void> delete(String path) => base.delete(path);
}

/// Angelernte Namen gehen zur Box, zusammengeführt mit denen anderer Geräte, und kommen zurück.
void main() {
  late Directory dir;
  late HttpServer server;
  final files = <String, String>{};
  // Holds the answer to reading learned.json while set; [reading] completes once one waits.
  Completer<void>? gate;
  Completer<void>? reading;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('learned_box');
    AppStorage.instance = IoStorage(dir);
    InstallationStore.instance.debugReset();
    files.clear();
    // A box that keeps what it is given under /api/files/.
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      final path = request.uri.path;
      if (path == '/api/installations') {
        request.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'active': null, 'list': <Object?>[]}));
      } else if (path.startsWith('/api/files/')) {
        final name = path.substring('/api/files/'.length);
        if (request.method == 'PUT') {
          files[name] = body;
          request.response.statusCode = HttpStatus.noContent;
        } else if (name == 'learned.json' && gate != null) {
          reading?.complete();
          await gate!.future;
          if (files[name] case final text?) request.response.write(text);
        } else if (files[name] case final text?) {
          request.response.write(text);
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    Addon.box = BoxLink(url: Uri.parse('http://127.0.0.1:${server.port}/'), key: 'zugang');
    await CatalogStore.instance.reload();
  });

  tearDown(() async {
    gate = null;
    reading = null;
    Addon.box = null;
    CatalogStore.debugStorageOnServer = false;
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Map<int, String> onBox() => {
    for (final g in GroupCatalog.fromJson(jsonDecode(files['learned.json']!) as Map<String, Object?>).groups.values)
      g.address: g.name,
  };
  Map<int, String> here() => {for (final g in CatalogStore.instance.learned.groups.values) g.address: g.name};

  test('anlernen, umbenennen, vergessen: die Box folgt, Namen anderer Geräte bleiben', () async {
    final store = CatalogStore.instance;
    final other = GroupCatalog({2: const GroupInfo(address: 2, name: 'Bad')});
    files['learned.json'] = jsonEncode(other.toJson());

    await store.learn([const GroupInfo(address: 1, name: 'Küche')]);
    expect(await store.syncWithBox(), isFalse, reason: 'zusammengeführt, keine Rückfrage');
    expect(onBox(), {1: 'Küche', 2: 'Bad'});
    expect(here(), {1: 'Küche', 2: 'Bad'}, reason: 'der Name des anderen Geräts kommt hierher');

    await store.learn([const GroupInfo(address: 1, name: 'Küche Decke')]);
    await store.syncWithBox();
    expect(onBox(), {1: 'Küche Decke', 2: 'Bad'});

    await store.forget(1);
    await store.syncWithBox();
    expect(onBox(), {2: 'Bad'});
    expect((await LearnedShare.changes(InstallationStore.instance.active.id)).isEmpty, isTrue);

    // Gespeichert wie die App es liest, auch nach einem Neustart.
    await store.reload();
    expect(here(), {2: 'Bad'});
  });

  test('während des Abgleichs angelernt: die Namen anderer Geräte gehen trotzdem nicht verloren', () async {
    final store = CatalogStore.instance;
    files['learned.json'] = jsonEncode(GroupCatalog({2: const GroupInfo(address: 2, name: 'Bad')}).toJson());
    await store.learn([const GroupInfo(address: 1, name: 'Küche')]);
    await store.syncWithBox();
    // Ein anderes Gerät lernt auf der Box nach.
    files['learned.json'] = jsonEncode(
      GroupCatalog({
        1: const GroupInfo(address: 1, name: 'Küche'),
        2: const GroupInfo(address: 2, name: 'Bad'),
        4: const GroupInfo(address: 4, name: 'Flur'),
      }).toJson(),
    );
    gate = Completer<void>();
    reading = Completer<void>();
    final sync = store.syncWithBox();
    await reading!.future;
    // Hier wird angelernt, während der Abgleich die Box liest.
    await store.learn([const GroupInfo(address: 3, name: 'Garage')]);
    final open = gate!;
    gate = null;
    open.complete();
    await sync;
    await store.syncWithBox();
    expect(onBox(), {1: 'Küche', 2: 'Bad', 3: 'Garage', 4: 'Flur'});
    expect(here(), {1: 'Küche', 2: 'Bad', 3: 'Garage', 4: 'Flur'});
  });

  test('alles vergessen nimmt nur die eigenen Namen weg, wenn die Box inzwischen mehr hat', () async {
    final store = CatalogStore.instance;
    await store.learn([const GroupInfo(address: 1, name: 'Küche')]);
    await store.syncWithBox();
    files['learned.json'] = jsonEncode(
      GroupCatalog({1: const GroupInfo(address: 1, name: 'Küche'), 3: const GroupInfo(address: 3, name: 'Flur')})
          .toJson(),
    );
    await store.clearLearned();
    await store.syncWithBox();
    expect(onBox(), {3: 'Flur'});
  });

  test('im Demohaus geht der leere Demo-Stand nicht auf die Box', () async {
    final store = CatalogStore.instance;
    await store.learn([const GroupInfo(address: 1, name: 'Küche')]);
    await store.syncWithBox();
    store.beginDemo(GroupCatalog.empty);
    await store.syncWithBox();
    expect(onBox(), {1: 'Küche'});
    store.endDemo();
    expect(here(), {1: 'Küche'});
  });

  test('im Browser: Namen, die ein Handy inzwischen auf die Box gebracht hat, bleiben', () async {
    final store = CatalogStore.instance;
    Addon.box = null;
    CatalogStore.debugStorageOnServer = true;
    await store.learn([const GroupInfo(address: 1, name: 'Küche')]);
    // A phone shares address 2 with the box while the page is open.
    await InstallationStore.instance.storage.write(
      'learned.json',
      jsonEncode(
        GroupCatalog({1: const GroupInfo(address: 1, name: 'Küche'), 2: const GroupInfo(address: 2, name: 'Bad')})
            .toJson(),
      ),
    );
    await store.learn([const GroupInfo(address: 3, name: 'Flur')]);
    final stored = GroupCatalog.fromJson(
      jsonDecode((await InstallationStore.instance.storage.read('learned.json'))!) as Map<String, Object?>,
    );
    expect({for (final g in stored.groups.values) g.address: g.name}, {1: 'Küche', 2: 'Bad', 3: 'Flur'});
    expect(here(), {1: 'Küche', 2: 'Bad', 3: 'Flur'});
  });

  test('im Browser: schreibt ein Handy zwischen Lesen und Schreiben, wird neu zusammengeführt', () async {
    final folder = _ServerFolder(AppStorage.instance);
    AppStorage.instance = folder;
    final store = CatalogStore.instance;
    Addon.box = null;
    CatalogStore.debugStorageOnServer = true;
    await store.learn([const GroupInfo(address: 1, name: 'Küche')]);
    // A phone shares address 2 right after the page read the file.
    folder.afterRead = () => InstallationStore.instance.storage.write(
      'learned.json',
      jsonEncode(
        GroupCatalog({1: const GroupInfo(address: 1, name: 'Küche'), 2: const GroupInfo(address: 2, name: 'Bad')})
            .toJson(),
      ),
    );
    await store.learn([const GroupInfo(address: 3, name: 'Flur')]);
    expect(folder.conflicts, 1);
    final stored = GroupCatalog.fromJson(
      jsonDecode((await InstallationStore.instance.storage.read('learned.json'))!) as Map<String, Object?>,
    );
    expect({for (final g in stored.groups.values) g.address: g.name}, {1: 'Küche', 2: 'Bad', 3: 'Flur'});
    expect(here(), {1: 'Küche', 2: 'Bad', 3: 'Flur'});
  });
}
