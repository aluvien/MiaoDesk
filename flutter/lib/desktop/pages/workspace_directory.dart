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
        _accountPeer(row, devices[row['id']]),
  ];
}

List<Peer> savedAccountPeers(
    AccountDirectory? data, String owner, String local) {
  return [
    for (final device in data?.savedDevices(owner, local) ?? const [])
      _accountPeer(device, device)..online = device['online'] == true,
  ];
}

bool isMobileAccountPeer(Peer peer) =>
    const [kPeerPlatformAndroid, 'iOS', 'iPadOS'].contains(peer.platform);

Peer _accountPeer(Map<String, dynamic> row, Map<String, dynamic>? device) =>
    Peer.fromJson({
      'id': row['id'],
      'hostname': device == null ? null : AccountDirectory.deviceName(device),
      'alias': row['alias'],
      'platform': switch ((device?['os'] ?? '').toString().toLowerCase()) {
        'ios' => 'iOS',
        'ipados' => 'iPadOS',
        'android' => kPeerPlatformAndroid,
        'macos' || 'mac os' || 'darwin' => kPeerPlatformMacOS,
        'windows' => kPeerPlatformWindows,
        'linux' => kPeerPlatformLinux,
        _ => '',
      },
    });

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
