import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/miaodesk_release.dart';
import 'package:flutter_hbb/desktop/pages/desktop_message_center.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final post = <String, dynamic>{
    'id': 7,
    'draft': false,
    'prerelease': false,
    'published_at': '2026-12-12T17:00:00Z',
    'name': 'Build 4',
    'body': 'Windows support',
  };
  test('website feed drops withdrawn posts and orders unique IDs newest first', () {
    final row = {'title': 'Demo', 'body': 'Message', 'published': 10, 'id': 1};
    expect(MiaoAnnouncement.website([
      row, {...row, 'id': 2, 'published': 11}, row,
      {...row, 'id': 3, 'withdrawn': 12}
    ]).map((post) => post.id), [2, 1]);
  });

  final posts = MiaoAnnouncement.parse([
    post,
    {...post, 'id': 6, 'name': null, 'tag_name': 'Build 3'},
    {...post, 'id': 5, 'draft': true},
    {...post, 'id': 4, 'prerelease': true},
    {...post, 'published_at': null},
  ]);

  test('announcements show published releases and fall back to the tag', () {
    expect(posts.map((p) => p.title), ['Build 4', 'Build 3']);
    expect(posts.first.published.toUtc(), DateTime.utc(2026, 12, 12, 17));
  });

  testWidgets('read one, return, mark all and reopen the message center',
      (tester) async {
    var closed = false;
    var saved = <int>{};
    Widget center() => MaterialApp(
        home: DesktopMessageCenter(
            load: () async => posts,
            read: saved,
            save: (ids) async {
              saved = ids;
            },
            close: () => closed = true,
            drag: () {}));
    await tester.pumpWidget(center());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Build 4'));
    await tester.pumpAndSettle();
    expect(find.text('Windows support'), findsOneWidget);
    expect(saved, {7});
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(closed, isFalse);
    expect(find.text('Build 3'), findsOneWidget);
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    expect(saved, {6, 7});
    await tester.tap(find.byTooltip('Back'));
    expect(closed, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(center());
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<OutlinedButton>(find.bySubtype<OutlinedButton>())
            .onPressed,
        isNull);
  });

  testWidgets('a failed request can be retried separately from an empty feed',
      (tester) async {
    var offline = true;
    await tester.pumpWidget(MaterialApp(
        home: DesktopMessageCenter(
            load: () async {
              if (offline) throw const FormatException();
              return [];
            },
            read: {},
            save: (_) async {},
            close: () {},
            drag: () {})));
    await tester.pumpAndSettle();
    expect(find.text('No messages'), findsNothing);
    offline = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No messages'), findsOneWidget);
  });
}
