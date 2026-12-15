import '../../models/peer_model.dart';
import '../../models/miao_account.dart';
import '../../consts.dart';

String maskedAccount(String name) => name.replaceAllMapped(
    RegExp(r'(\d{3})\d{6}(\d{2})'), (m) => '${m[1]}******${m[2]}');

List<Peer> accountPeers(AccountDirectory? data, String owner, String local,
    {bool favorites = false}) {
  if (data == null || owner.isEmpty || data.owner != owner) return [];
  final seen = {local, ''};
  final devices = {for (final d in data.devices) d['id']: d};
  return [
    for (final row in favorites ? data.favorites : data.devices)
      if (row['id'] is String && seen.add(row['id']))
        Peer.fromJson({
          'id': row['id'],
          'hostname': devices[row['id']]?['name'],
          'alias': row['alias'],
          'platform': switch (
              (devices[row['id']]?['os'] ?? '').toString().toLowerCase()) {
            'ios' => 'iOS',
            'ipados' => 'iPadOS',
            'android' => kPeerPlatformAndroid,
            'macos' || 'mac os' || 'darwin' => kPeerPlatformMacOS,
            'windows' => kPeerPlatformWindows,
            'linux' => kPeerPlatformLinux,
            _ => '',
          },
        }),
  ];
}

List<Peer> partnerHistory(Iterable<Peer> recent, String local) {
  final seen = {local, ''};
  return [
    for (final peer in recent)
      if (RegExp(r'^[a-zA-Z0-9_.-]{1,64}$').hasMatch(peer.id) &&
          seen.add(peer.id))
        Peer.fromJson({
          'id': peer.id,
          'platform': peer.platform,
          'alias': peer.alias,
          'hostname': peer.hostname
        }),
  ];
}
