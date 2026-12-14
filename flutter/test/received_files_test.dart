import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/pages/received_files_page.dart';
import 'package:flutter_hbb/mobile/received_files.dart';
import 'package:flutter_hbb/models/file_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

class _LocalFiles extends Fake implements RustdeskImpl {
  _LocalFiles(this.root);
  final String root;
  String saved = '';

  @override
  Future<String> mainGetHomeDir({dynamic hint}) async => root;
  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => saved;
  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {
    await Future<void>.delayed(Duration.zero);
    saved = v;
  }

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  late Directory storage;
  late _LocalFiles local;
  final mobile = isMobile;

  setUp(() {
    storage = Directory.systemTemp.createTempSync('miaodesk-files-');
    local = _LocalFiles(
        (Directory(p.join(storage.path, 'data'))..createSync()).path);
    platformFFI.setBindingForTesting(local);
    isMobile = true;
  });
  tearDown(() {
    isMobile = mobile;
    storage.deleteSync(recursive: true);
  });

  test(
      'only successfully received items persist, including simultaneous downloads',
      () async {
    final jobs = JobController(
        () => UuidValue('00000000-0000-0000-0000-000000000001'), () => null);
    for (int i = 0; i < 6; i++) {
      final file = File(p.join(local.root, 'item-$i'))
        ..writeAsStringSync('hello');
      jobs.jobTable.add(JobProgress()
        ..id = i
        ..type = JobType.transfer
        ..isRemoteToLocal = i != 0
        ..to = file.path
        ..state = JobState.inProgress);
    }
    for (final i in [1, 2, 3]) {
      jobs.jobError({
        'id': '$i',
        'err': ['', 'cancel', 'skipped', 'failed'][i],
        'file_num': '0'
      });
    }
    await Future.wait([
      for (int i = 0; i < 6; i++) jobs.jobDone({'id': '$i', 'file_num': '0'})
    ]);
    expect((await ReceivedFiles.list()).map((item) => item.relative),
        ['item-5', 'item-4']);
    expect(local.saved, isNot(contains(storage.path)));
    File(p.join(local.root, 'item-5')).deleteSync();
    expect((await ReceivedFiles.list()).single.relative, 'item-4');
  });

  test('links, invalid paths and unrelated local files are excluded', () async {
    final outside = File(p.join(storage.path, 'private'))
      ..writeAsStringSync('unrelated');
    File(p.join(local.root, 'other')).createSync();
    Link(p.join(local.root, 'alias')).createSync(storage.path);
    if (!Platform.isWindows) {
      Link(p.join(local.root, 'shortcut')).createSync(outside.path);
    }
    local.saved = jsonEncode(
        ['../private', 'alias/private', 'shortcut', outside.path, '.', '']);
    expect(await ReceivedFiles.list(), isEmpty);
    expect(await ReceivedFiles.list('alias'), isEmpty);
  });

  test(
      'folders stay accessible across sessions and duplicate receipts move to the top',
      () async {
    final dir = Directory(p.join(local.root, 'Projects'))..createSync();
    File(p.join(dir.path, 'note.txt')).writeAsStringSync('hello');
    final second = File(p.join(local.root, 'notes'))..createSync();
    await ReceivedFiles.record(dir.path);
    await ReceivedFiles.record(second.path);
    await ReceivedFiles.record(dir.path);
    expect((await ReceivedFiles.list()).map((item) => item.relative),
        ['Projects', 'notes']);
    expect((await ReceivedFiles.list('Projects')).single.relative,
        p.join('Projects', 'note.txt'));
  });

  testWidgets('unavailable storage can be retried without losing the page',
      (tester) async {
    platformFFI.setBindingForTesting(_LocalFiles(''));
    await tester.pumpWidget(const MaterialApp(home: ReceivedFilesPage()));
    // The pending receipt writes were scheduled outside the widget test clock.
    await tester.runAsync(() async {});
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.runAsync(() async {});
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
  });
}
