import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/mac_connection_card.dart';
import 'package:flutter_hbb/desktop/pages/server_page.dart'
    show connectionWindowHost;
import 'package:flutter_hbb/models/server_model.dart' show Client;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final calls = <String>[];
  setUp(calls.clear);

  Widget window(
      {bool connected = false,
      bool locked = false,
      bool ended = false,
      bool file = false,
      bool ringing = false,
      bool inCall = false,
      Duration elapsed = Duration.zero}) {
    final height = connected && (ringing || inCall)
        ? MacConnectionCard.callHeight
        : (connected ? 158.0 : 215.0);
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
        fileTransfer: file,
        onAnswerCall: ringing ? (accept) => calls.add('voice $accept') : null,
        activeCall: inCall
            ? (input: const Text('Audio Input'), stop: () => calls.add('hang up'))
            : null,
        elapsed: elapsed,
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
    await tester.tap(find.byTooltip('Permission 6 · Off'));
    await tester.tap(find.byTooltip('Permission 0 · On'));
    await tester.pump();
    await tester.tap(find.text('Accept'));
    expect(calls, ['end', '6 true', '0 false', 'accept']);
  });

  test('A transfer has its own window alongside remote desktops', () {
    Client client(int id, {bool file = false}) =>
        Client(id, true, file, false, 'Office', '123', false, false, false);
    final first = client(1),
        second = client(2),
        transfer = client(3, file: true);
    expect(connectionWindowHost([first, second]), same(first));
    expect(connectionWindowHost([first, second, transfer]), same(transfer));
    expect(connectionWindowHost([transfer, first, second]), same(transfer));
    expect(connectionWindowHost([second]), same(second));
    expect(connectionWindowHost([]), isNull);
  });

  test('A voice request or active call keeps other desktops in their own windows', () {
    final first = Client(1, true, false, false, 'Mac', '123', false, false, false);
    final caller = Client(2, true, false, false, 'Phone', '456', false, false, false)
      ..incomingVoiceCall = true;
    expect(connectionWindowHost([first, caller]), same(first));
    caller
      ..incomingVoiceCall = false
      ..inVoiceCall = true;
    expect(connectionWindowHost([first, caller]), same(first));
    expect(connectionWindowHost([caller]), same(caller));
    caller.fromSwitch = true;
    expect(connectionWindowHost([first, caller]), isNull);
  });

  testWidgets('File requests identify access and never offer remote control',
      (tester) async {
    await tester.pumpWidget(window(file: true));
    expect(find.text('File transfer'), findsOneWidget);
    expect(find.byTooltip('Permission 0 · On'), findsNothing);
    await tester.tap(find.text('Accept'));
    await tester.pumpWidget(window(file: true, connected: true));
    expect(find.byTooltip('Chat'), findsNothing);
    await tester.tap(find.byTooltip('File transfer'));
    await tester.tap(find.text('Disconnect'));
    expect(calls, ['accept', 'chat', 'end']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Voice decisions never close the desktop or accept a login',
      (tester) async {
    await tester.pumpWidget(window(connected: true, ringing: true));
    expect(find.text('Voice call'), findsOneWidget);
    expect(find.text('Disconnect'), findsOneWidget);
    await tester.tap(find.text('Dismiss'));
    await tester.tap(find.text('Accept'));
    await tester.pumpWidget(window(connected: true, inCall: true));
    expect(find.text('Audio Input'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
    await tester.tap(find.text('Stop voice call'));
    await tester.pumpWidget(window(connected: true));
    expect(find.text('Stop voice call'), findsNothing);
    await tester.tap(find.byTooltip('Chat'));
    await tester.tap(find.byTooltip('Permission 0 · On'));
    expect(calls, ['voice false', 'voice true', 'hang up', 'chat', '0 false']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Password-only approval and locked permissions stay restricted',
      (tester) async {
    await tester.pumpWidget(window(locked: true));
    expect(find.text('Accept'), findsNothing);
    final permission = find.byTooltip('Permission 0 · On · Read-only');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(permission));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('Permission 0 · On · Read-only'), findsOneWidget);
    await tester.tap(permission);
    await tester.tap(find.text('Dismiss'));
    expect(calls, ['end']);
  });

  testWidgets('A transferred session keeps its connection time',
      (tester) async {
    await tester.pumpWidget(
        window(connected: true, elapsed: const Duration(seconds: 57)));
    expect(find.text('00:00:57'), findsOneWidget);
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
    expect(find.byTooltip('Permission 0 · On'), findsNothing);
    await tester.tap(find.text('Close'));
    expect(calls, ['chat', 'end', 'end']);
  });
}
