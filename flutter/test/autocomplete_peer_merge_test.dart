import 'package:flutter_hbb/common.dart' show isMobile;
import 'package:flutter_hbb/common/widgets/autocomplete.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_test/flutter_test.dart';

Peer _peer({
  required String id,
  String alias = '',
  String username = '',
  String hostname = '',
  bool online = false,
}) {
  final peer = Peer(
    id: id,
    username: username,
    hostname: hostname,
    alias: alias,
    platform: '',
    tags: [],
    hash: '',
    password: '',
    forceAlwaysRelay: false,
    rdpPort: '',
    rdpUsername: '',
    loginName: '',
    device_group_name: '',
    note: '',
  );
  peer.online = online;
  return peer;
}

void main() {
  test('mobile suggestions fill missing device labels from duplicate IDs', () {
    final mobile = isMobile;
    addTearDown(() => isMobile = mobile);
    isMobile = true;
    final peers = mergeAutocompletePeers(
      addressBookPeers: [_peer(id: '1', alias: 'Office')],
      lanPeers: [_peer(id: '2', hostname: 'Phone')..platform = 'Android'],
      recentPeers: [
        _peer(id: '1', alias: 'Home', hostname: 'Studio')..platform = 'Windows',
        _peer(id: '2', alias: 'Nova', hostname: 'Old name')..platform = 'Linux',
      ],
    );

    expect(peers.map((p) => p.alias), ['Office', 'Nova']);
    expect(peers.map((p) => p.platform), ['Windows', 'Android']);
    expect(peers.map((p) => p.hostname), ['Studio', 'Phone']);
  });

  test('merged autocomplete peers keep address book metadata and online state',
      () {
    final peers = mergeAutocompletePeers(
      addressBookPeers: [
        _peer(id: '123456789', alias: 'Office PC', username: 'ab-user'),
      ],
      lanPeers: [
        _peer(id: '123456789', username: 'lan-user', online: true),
      ],
    );

    expect(peers, hasLength(1));
    expect(peers.single.id, '123456789');
    expect(peers.single.alias, 'Office PC');
    expect(peers.single.username, 'ab-user');
    expect(peers.single.online, isTrue);
  });

  test('online callback updates currently displayed options', () async {
    final loader = AllPeersLoader(
      queryOnlines: (ids) async {},
      queryOnlineDebounce: Duration(milliseconds: 1),
    );
    final displayedOptions = [_peer(id: '123456789')];

    loader.queryOnlines(displayedOptions);
    loader.updateOnlineStateForTesting({
      'onlines': '123456789',
      'offlines': '',
    });

    expect(displayedOptions.single.online, isTrue);
    await Future.delayed(Duration(milliseconds: 2));
  });
}
