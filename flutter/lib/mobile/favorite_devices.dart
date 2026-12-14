import 'dart:convert';

import '../common/formatter/id_formatter.dart';
import '../models/peer_model.dart';
import '../models/platform_model.dart';

String mobileFavoriteAlias(String id) =>
    bind.mainGetLocalOption(key: 'mobile-favorite-alias-$id');

Future<void> setMobileFavoriteAlias(String id, String name) =>
    bind.mainSetLocalOption(key: 'mobile-favorite-alias-$id', value: name);

// The core returns only favorites with a recent profile or LAN information.
// A saved ID remains usable even when neither source has a device description.
List<Peer> mobileFavoritePeers(List<Peer> profiles, List<String> ids) {
  final missing = ids.toSet()..remove('');
  final peers = <Peer>[];
  for (final peer in profiles) {
    if (!missing.remove(peer.id)) continue;
    if (peer.alias.isEmpty) peer.alias = mobileFavoriteAlias(peer.id);
    peers.add(peer);
  }
  for (final id in missing) {
    peers.add(Peer.fromJson({'id': id, 'alias': mobileFavoriteAlias(id)}));
  }
  return peers;
}

Future<void> renameMobileFavorite(String id, String name) async {
  final profile = bind.mainGetPeerSync(id: id);
  final known = profile.isNotEmpty &&
      (jsonDecode(profile)['info']?['platform'] as String? ?? '').isNotEmpty;
  // A profile without platform information is discarded on the next scan.
  if (known) await bind.mainSetPeerAlias(id: id, alias: name);
  await setMobileFavoriteAlias(id, known ? '' : name);
}

Future<String?> addMobileFavorite(String id, String name) async {
  if (id == trimID(await bind.mainGetMyId())) return 'Local device ID';
  final ids = await bind.mainGetFav();
  if (ids.contains(id)) return 'Already exists';
  if (name.isNotEmpty) {
    await renameMobileFavorite(id, name);
  } else {
    await setMobileFavoriteAlias(id, '');
  }
  await bind.mainStoreFav(favs: [...ids, id]);
  await bind.mainLoadFavPeers();
  if (name.isNotEmpty) await bind.mainLoadRecentPeers();
  return null;
}
