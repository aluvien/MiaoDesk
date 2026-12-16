import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/desktop/widgets/miao_profile_menu.dart';
import 'package:flutter_hbb/models/miao_account.dart';

void main() {
  testWidgets('shows account status and invokes logout', (tester) async {
    var loggedOut = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MiaoProfileMenu(
      name: 'Lin',
      avatar: '',
      membership: AccountMembership.fromJson(
          {'state': 'permanent', 'expires_at': null}),
      onlineCount: 2,
      unavailableText: 'Unknown',
      onLogout: () => loggedOut = true,
    ))));
    expect(find.text('Lin'), findsOneWidget);
    expect(find.text('VIP'), findsOneWidget);
    expect(find.text('Permanent'), findsOneWidget);
    expect(find.textContaining('2'), findsOneWidget);
    await tester.tap(find.byTooltip('Log out'));
    expect(loggedOut, isTrue);
  });
}
