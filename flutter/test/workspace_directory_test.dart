import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/desktop/pages/workspace_directory.dart';
import 'package:flutter_hbb/models/miao_account.dart';
import 'package:flutter_hbb/models/peer_model.dart';

void main() {
  test('account devices exclude local and duplicates and do not cross accounts',
      () {
    final data = AccountDirectory.fromJson({
      'owner': 'demo',
      'revision': 1,
      'devices': [
        {'id': '1'},
        {'id': '2', 'os': 'ios'},
        {'id': '2', 'os': 'ios'}
      ],
      'favorites': [
        {'id': '3', 'alias': 'Work'}
      ]
    });
    expect(accountPeers(data, 'demo', '1').single.platform, 'iOS');
    expect(
        accountPeers(data, 'demo', '1', favorites: true).single.alias, 'Work');
    expect(accountPeers(data, 'another', '1', favorites: true), isEmpty);
    expect(maskedAccount('13800000000'), '138******00');
  });
  test('partner history keeps recent order without credentials or local device',
      () {
    final recent = ['3', '2', '3', '1', ''].map(
        (id) => Peer.fromJson({'id': id, 'password': 'test', 'hash': 'test'}));
    final rows = partnerHistory(recent, '1');
    expect(rows.map((p) => p.id), ['3', '2']);
    expect(rows.every((p) => p.password.isEmpty && p.hash.isEmpty), isTrue);
  });
}
