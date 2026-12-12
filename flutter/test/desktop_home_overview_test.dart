import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/home_overview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('compact sidebar supports ${brightness.name}', (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(
          body: SizedBox(
            width: 200,
            child: Column(children: [
              DesktopHomeDeviceCard(
                label: 'ID',
                copyLabel: 'Copy',
                onCopy: () => actions.add('copy'),
                idField: const Text('123 456 789'),
              ),
              DesktopHomeNotice(
                title: 'Permissions',
                content: 'Allow screen recording to share your desktop.',
                onClose: () => actions.add('close'),
                closeLabel: 'Close',
                actions: [
                  TextButton(
                    onPressed: () => actions.add('configure'),
                    child: const Text('Configure'),
                  ),
                  TextButton(
                    onPressed: () => actions.add('help'),
                    child: const Text('Help'),
                  ),
                ],
              ),
            ]),
          ),
        ),
      ));

      expect(find.text('123 456 789'), findsOneWidget);
      expect(find.text('Allow screen recording to share your desktop.'),
          findsOneWidget);
      await tester.tap(find.byTooltip('Copy'));
      await tester.tap(find.text('Configure'));
      await tester.tap(find.text('Help'));
      await tester.tap(find.byTooltip('Close'));
      expect(actions, ['copy', 'configure', 'help', 'close']);
      expect(tester.takeException(), isNull);
    });
  }
}
