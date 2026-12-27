import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/miaodesk_release.dart';
import 'package:flutter_hbb/desktop/widgets/miao_profile_menu.dart';
import 'package:flutter_hbb/models/miao_account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('macOS profile keeps account details and logout in compact panel', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: MiaoProfileMenu(
      name: 'Lin', avatar: '', membership: AccountMembership.fromJson({'state': 'permanent'}),
      onlineCount: 2, unavailableText: 'Unknown', onLogout: () {},
    )))));
    expect(tester.getSize(find.byType(MiaoProfileMenu)).width, 240);
    expect(find.text('Lin'), findsOneWidget);
    expect(find.text('Permanent'), findsOneWidget);
    expect(find.byTooltip('Log out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: !Platform.isMacOS);

  testWidgets('update indicator reports availability after its existing check', (tester) async {
    PackageInfo.setMockInitialValues(appName: 'MiaoDesk', packageName: 'test',
        version: '0.0.1', buildNumber: '4', buildSignature: '');
    var requests = 0;
    final reports = <String?>[];
    final arch = Platform.version.contains('macos_x64') ? 'x64' : 'arm64';
    final name = 'MiaoDesk-macOS-$arch.dmg';
    const tag = 'v0.0.1-build.12';
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: MiaoUpdateIndicator(
          enabled: () => true, onAvailable: reports.add))));
      await tester.pumpAndSettle();
      expect(reports, ['0.0.1 (12)']);
      await tester.pump(const Duration(hours: 4));
      await tester.pumpAndSettle();
      expect(reports, ['0.0.1 (12)', null]);
      expect(requests, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((_) async => http.Response(jsonEncode({
      'draft': false, 'prerelease': false,
      'tag_name': ++requests == 1 ? tag : 'v0.0.1-build.4',
      'assets': [{'name': name, 'state': 'uploaded', 'size': 123,
        'browser_download_url': 'https://github.com/aluvien/MiaoDesk/releases/download/$tag/$name',
        'digest': 'sha256:${'a' * 64}'}],
    }), 200)));
  }, skip: !Platform.isMacOS);
}
