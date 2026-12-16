import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_test/flutter_test.dart' hide isMacOS;

const _peerId = '123456789';
const _peerKey = '$_peerId/${kWindowPrefix}RemoteDesktop';

// A fullscreen window that is 1920x1053 and sits at (288, 169). The position is
// deliberately different from the size, so a frame saved from the offset is
// distinguishable from one saved from the window size.
const _globalFrame =
    '{"width":1920.0,"height":1053.0,"offsetWidth":288.0,"offsetHeight":169.0,"isMaximized":false,"isFullscreen":true}';

class _Binding extends Fake implements RustdeskImpl {
  _Binding(this.localOptions, this.peerFrames);

  final Map<String, String> localOptions;
  final Map<String, String> peerFrames;

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) =>
      localOptions[k] ?? '';

  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {
    localOptions[k] = v;
  }

  @override
  String mainGetPeerFlutterOptionSync(
          {required String id, required String k, dynamic hint}) =>
      peerFrames['$id/$k'] ?? '';

  @override
  void mainSetPeerFlutterOptionSync(
      {required String id,
      required String k,
      required String v,
      dynamic hint}) {
    peerFrames['$id/$k'] = v;
  }

  @override
  String mainGetLocalOption({required String key, dynamic hint}) => 'Y';

  @override
  String mainGetPeerOptionSync(
          {required String id, required String key, dynamic hint}) => '';

  @override
  String mainGetAppNameSync({dynamic hint}) => 'MiaoDesk';

  @override
  String mainGetPeerSync({required String id, dynamic hint}) => '{"info":{}}';

  @override
  bool isIncomingOnly({dynamic hint}) => false;

  @override
  bool isOutgoingOnly({dynamic hint}) => false;
}

void main() {
  testWidgets(
      'a peer without a saved frame keeps the window size, not its offset',
      (tester) async {
    final peerFrames = <String, String>{};
    final localOptions = <String, String>{
      '${kWindowPrefix}RemoteDesktop': _globalFrame,
    };
    platformFFI.setBindingForTesting(_Binding(localOptions, peerFrames));

    final messenger = tester.binding.defaultBinaryMessenger;
    const multiWindowChannel = MethodChannel('mixin.one/flutter_multi_window');
    const windowEventChannel =
        MethodChannel('mixin.one/flutter_multi_window_channel');
    messenger.setMockMethodCallHandler(multiWindowChannel, (call) async {
      if (call.method == 'isMaximized') return false;
      return null;
    });
    messenger.setMockMethodCallHandler(windowEventChannel, (call) async {
      if (call.method == kWindowEventGetRemoteList) return _peerId;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(multiWindowChannel, null);
      messenger.setMockMethodCallHandler(windowEventChannel, null);
      stateGlobal.fullscreen.value = false;
    });

    stateGlobal.fullscreen.value = true;

    await saveWindowPosition(WindowType.RemoteDesktop, windowId: 1, flush: true);

    final saved = LastWindowPosition.loadFromString(peerFrames[_peerKey] ?? '');
    expect(saved, isNotNull);
    expect(saved!.width, 1920);
    expect(saved.height, 1053);
    expect(saved.offsetWidth, 288);
    expect(saved.offsetHeight, 169);
    expect(saved.isMaximized, isFalse);
    expect(saved.isFullscreen, isTrue);
  });

  testWidgets('reconnect replaces a Mac window closed before its first frame',
      (tester) async {
    platformFFI.setBindingForTesting(_Binding({}, {}));
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('mixin.one/flutter_multi_window');
    const events = MethodChannel('mixin.one/flutter_multi_window_channel');
    messenger.setMockMethodCallHandler(events, (call) async {
      throw PlatformException(code: '-1', message: 'Window already closed');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(events, null));
    var nextId = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'createWindow') return ++nextId;
      if (call.method == 'getAllSubWindowIds') return <int>[];
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final first = await rustDeskWinManager.newRemoteDesktop(_peerId);
    final retry = await rustDeskWinManager.newRemoteDesktop(_peerId);
    expect(retry.windowId, isNot(first.windowId));
    expect(rustDeskWinManager.getActiveWindows(), {retry.windowId});
  }, skip: !isMacOS);
}
