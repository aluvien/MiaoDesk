import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/mac_connection_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final calls = <String>[];
  setUp(calls.clear);

  Widget window(
      {bool connected = false, bool locked = false, bool ended = false}) {
    final height = (connected ? 158.0 : 215.0);
    return MaterialApp(
        home: Center(
            child: SizedBox(
      width: 298,
      height: height - 2,
      child: MacConnectionCard(
        name: 'iPhone Air',
        platform: 'iOS',
        peerId: '123456789',
        connected: connected,
        ended: ended,
        label: (key) => key.replaceAll(RegExp('[{}]'), ''),
        onAccept: locked ? null : () => calls.add('accept'),
        onEnd: () => calls.add('end'),
        onChat: () => calls.add('chat'),
        onDrag: () {},
        permissions: List.generate(
            7,
            (i) => (
                  id: const [
                    'keyboard',
                    'clipboard',
                    'audio',
                    'file',
                    'restart',
                    'recording',
                    'privacy_mode'
                  ][i],
                  label: 'Permission $i',
                  enabled: i != 6,
                  change:
                      locked ? null : (bool value) => calls.add('$i $value'),
                )),
      ),
    )));
  }

  testWidgets(
      'Compact approval keeps both decisions and all permissions visible',
      (tester) async {
    await tester.pumpWidget(window());
    expect(find.text('iPhone Air'), findsOneWidget);
    expect(find.text('ID 123 456 789'), findsOneWidget);
    expect(find.byType(IconButton), findsNWidgets(7));
    expect(find.byType(CupertinoSwitch), findsNothing);
    await tester.tap(find.text('Dismiss'));
    await tester.tap(find.byTooltip('Permission 6'));
    await tester.tap(find.byTooltip('Permission 0'));
    await tester.pump();
    await tester.tap(find.text('Accept'));
    expect(calls, ['end', '6 true', '0 false', 'accept']);
  });

  testWidgets('Password-only approval and locked permissions stay restricted',
      (tester) async {
    await tester.pumpWidget(window(locked: true));
    expect(find.text('Accept'), findsNothing);
    await tester.tap(find.byTooltip('Permission 0'));
    await tester.tap(find.text('Dismiss'));
    expect(calls, ['end']);
  });

  testWidgets('Connected and ended sessions fit without scrolling',
      (tester) async {
    await tester.pumpWidget(window(connected: true));
    expect(find.text('00:00:00'), findsOneWidget);
    await tester.tap(find.byTooltip('Chat'));
    await tester.tap(find.text('Disconnect'));
    await tester.pumpWidget(window(connected: true, ended: true));
    expect(find.text('Disconnected'), findsOneWidget);
    expect(find.byTooltip('Chat'), findsNothing);
    expect(find.byTooltip('Permission 0'), findsNothing);
    await tester.tap(find.text('Close'));
    expect(calls, ['chat', 'end', 'end']);
  });
}
