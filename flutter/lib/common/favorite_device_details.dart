import '../models/peer_model.dart';

// A favorite can arrive before its profile. Keep the saved order and alias,
// and never copy credentials or connection options from a discovery result.
List<Peer> withFavoriteDeviceDetails(
    List<Peer> devices, Iterable<Peer> visiblePeers) {
  if (devices.isEmpty) return devices;
  final result = devices.toList();
  final positions = {
    for (var i = 0; i < devices.length; i++) devices[i].id: i,
  };
  for (final known in visiblePeers) {
    final i = positions[known.id];
    if (i == null) continue;
    final saved = result[i];
    final name = saved.hostname.isEmpty && known.hostname.isNotEmpty;
    final platform = saved.platform.isEmpty && known.platform.isNotEmpty;
    final status = !saved.hasOnlineStatus && known.hasOnlineStatus;
    if (!name && !platform && !status) continue;
    final merged = Peer.copy(saved);
    if (name) merged.hostname = known.hostname;
    if (platform) merged.platform = known.platform;
    if (status) merged.online = known.online;
    result[i] = merged;
  }
  return result;
}
