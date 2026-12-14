import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons, MaterialApp, Scaffold;
import 'package:flutter_hbb/common.dart' show isMobile, matchPeer;
import 'package:flutter_hbb/common/widgets/autocomplete.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart' show LoadEvent;
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/widgets/add_favorite_device_dialog.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart' show PeerTabIndex;
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Labels extends Fake implements RustdeskImpl {
  List<String> favorites = [];

  @override
  Future<List<String>> mainGetFav({dynamic hint}) async => favorites;

  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      key == 'mobile-favorite-alias-100002' ? 'Studio' : '';

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  final fields = find.byType(CupertinoTextField);
  final add = find.widgetWithText(CupertinoDialogAction, 'Add');

  testWidgets('Mobile favorites survive missing profiles and respect removal',
      (tester) async {
    final mobile = isMobile;
    addTearDown(() => isMobile = mobile);
    isMobile = true;
    final labels = _Labels()..favorites = ['100001', '100002', '100002'];
    platformFFI.setBindingForTesting(labels);
    final favorites = Peers(
        name: 'favorites', getInitPeers: null, loadEvent: LoadEvent.favorite);
    addTearDown(favorites.dispose);
    Future<void> reload() async {
      await platformFFI.tryHandle({
        'name': LoadEvent.favorite,
        'peers': '[{"id":"100001","hostname":"Office","platform":"Windows"}]'
      });
    }

    await reload();
    expect(favorites.peers.map((p) => p.id), ['100001', '100002']);
    expect(favorites.peers.first.hostname, 'Office');
    expect(favorites.peers.last.alias, 'Studio');
    expect(favorites.peers.last.platform, isEmpty);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AutocompletePeerTile(
                onSelect: () {}, peer: favorites.peers.last))));
    expect(find.text('Studio'), findsOneWidget);
    final system = find.byIcon(Icons.devices_other_outlined);
    expect(system, findsOneWidget);
    expect(tester.getTopLeft(system).dy,
        greaterThan(tester.getBottomLeft(find.text('Studio')).dy));
    expect(find.text('100 002'), findsOneWidget);
    final recent = Peers(
        name: 'recent', getInitPeers: null, loadEvent: LoadEvent.recent);
    addTearDown(recent.dispose);
    Future<void> connect(String alias) async {
      await platformFFI.tryHandle({
        'name': LoadEvent.recent,
        'peers': '[{"id":"100002","hostname":"Office","platform":"Windows",'
            '"alias":"$alias"}]'
      });
    }

    await connect('');
    expect(recent.peers.single.alias, 'Studio');
    expect(await matchPeer('studio', recent.peers.single, PeerTabIndex.recent),
        isTrue);
    await connect('Work');
    expect(recent.peers.single.alias, 'Work');
    labels.favorites = ['100001'];
    await connect('');
    expect(recent.peers.single.alias, isEmpty);
    await reload();
    expect(favorites.peers.single.id, '100001');
  });

  Future<void> open(WidgetTester tester,
      Future<String?> Function(String id, String alias) save) async {
    platformFFI.setBindingForTesting(_Labels());
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    showCupertinoDialog<void>(
      context: tester.element(find.byType(Scaffold)),
      builder: (_) => AddFavoriteDeviceDialog(
        localId: '111 222 333',
        favorites: const ['222333444'],
        save: save,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Rejects self, duplicate and invalid IDs, cancel discards draft',
      (tester) async {
    var calls = 0;
    await open(tester, (_, __) async {
      calls++;
      return null;
    });
    expect(tester.widget<CupertinoDialogAction>(add).onPressed, isNull);
    for (final entry in {
      '111222333': 'Local device ID',
      '222 333 444': 'Already exists',
      'bad/id': 'Invalid ID',
    }.entries) {
      await tester.enterText(fields.first, entry.key);
      await tester.pump();
      expect(find.text(entry.value), findsOneWidget);
      expect(tester.widget<CupertinoDialogAction>(add).onPressed, isNull);
    }
    await tester.enterText(fields.first, 'office-mini');
    await tester.pump();
    expect(tester.widget<CupertinoDialogAction>(add).onPressed, isNotNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.byType(CupertinoAlertDialog), findsNothing);
  });

  testWidgets('Keyboard save preserves ten digits and submits only once',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    addTearDown(tester.view.reset);
    final saved = <String>[];
    final result = Completer<String?>();
    await open(tester, (id, alias) {
      saved.addAll([id, alias]);
      return result.future;
    });
    await tester.enterText(fields.first, '1 234 567 890');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('  Desk  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.tap(add);
    expect(saved, ['1234567890', 'Desk']);
    result.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsNothing);
  });

  testWidgets('Late duplicate keeps the ID available for correction',
      (tester) async {
    await open(tester, (_, __) async => 'Already exists');
    await tester.enterText(fields.first, 'office-mini');
    await tester.pump();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Already exists'), findsOneWidget);
    expect(find.text('office-mini'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.cancel));
    await tester.pump();
    expect(find.text('Already exists'), findsNothing);
    expect(tester.widget<CupertinoDialogAction>(add).onPressed, isNull);
    await tester.enterText(fields.first, 'office-2');
    await tester.pump();
    expect(tester.widget<CupertinoDialogAction>(add).onPressed, isNotNull);
  });
}
