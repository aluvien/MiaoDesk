import '../common/widgets/dialog.dart' show confirmMobileSessionAction;
import '../models/model.dart' show FFI;

enum MobileRelayState {
  unavailable,
  address,
  direct,
  encryptedRelay,
  unencryptedRelay,
}

MobileRelayState mobileRelayState(FFI session) {
  final model = session.ffiModel;
  if (session.closed ||
      session.id.isEmpty ||
      model.waitForFirstImage.value ||
      model.direct == null ||
      model.secure == null) {
    return MobileRelayState.unavailable;
  }
  if (!model.direct!) {
    return model.secure!
        ? MobileRelayState.encryptedRelay
        : MobileRelayState.unencryptedRelay;
  }
  // IP and host:port destinations bypass rendezvous even with forceRelay.
  final peer = session.id.split('@').first;
  if (peer.contains(':') || RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(peer)) {
    return MobileRelayState.address;
  }
  return MobileRelayState.direct;
}

Future<bool> requestMobileRelay(FFI session) async {
  if (mobileRelayState(session) != MobileRelayState.direct) return false;
  final confirmed = await confirmMobileSessionAction(
      session, 'Requires reconnection', 'Reconnect');
  if (!confirmed || mobileRelayState(session) != MobileRelayState.direct) {
    return false;
  }
  session.ffiModel.reconnect(session.dialogManager, session.sessionId, true);
  return true;
}
