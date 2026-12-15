part of 'remote_toolbar.dart';

List<Widget> _controlCenterQualityChoices(BuildContext context, FFI ffi, String id) {
  final session = ffi.sessionId;
  final peer = ffi.id;
  final model = ffi.ffiModel;
  final lang = bind.mainGetLocalOption(key: kCommConfKeyLang);
  final zh =
      (lang.isEmpty || lang == 'default' ? localeName : lang).startsWith('zh');
  bool ready() =>
      context.mounted &&
      !ffi.closed &&
      ffi.id == peer &&
      ffi.sessionId == session &&
      model.pi.isSet.value &&
      !model.waitForFirstImage.value &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarDisplaySettings) != 'Y';

  if (!ready()) return [];
  final connection = ConnectionTypeState.find(id);
  return [
    FutureBuilder(
      future: (
        bind.sessionGetImageQuality(sessionId: session),
        bind.sessionGetCommon(
            sessionId: session, key: 'session-fps-limit', param: ''),
        bind.mainIsUsingPublicServer(),
      ).wait,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null || !ready()) {
          return Text(
              translate(snapshot.hasError ? 'Not available' : 'Waiting'));
        }
        final (quality, configured, publicServer) = data;
        final limit = int.tryParse(configured ?? '');
        bool restricted() =>
            publicServer && connection.direct.value != ConnectionType.strDirect;
        bool supported() => versionCmp(model.pi.version, '1.2.0') >= 0;
        String reason(int fps) {
          if (fps > kMaxFps) {
            return zh
                ? '最高支持 ${kMaxFps.toInt()} 帧'
                : 'Maximum ${kMaxFps.toInt()} FPS';
          }
          if (!supported()) return translate('Unsupported on this device');
          if (restricted()) return translate('Relay Connection');
          return '';
        }

        return Obx(() {
          final secureRelay =
              connection.direct.value == ConnectionType.strIndirect &&
                  connection.secure.value == ConnectionType.strSecure;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RdoMenuButton<String>(
                  ffi: ffi,
                  value: kRemoteImageQualityBalanced,
                  groupValue: quality,
                  onChanged: quality == null
                      ? null
                      : (_) {
                          if (ready() &&
                              quality != kRemoteImageQualityBalanced) {
                            bind.sessionSetImageQuality(
                                sessionId: session,
                                value: kRemoteImageQualityBalanced);
                          }
                        },
                  child: Text('${translate("Auto")}（${translate("Balanced")}）'),
                ),
                // Restore when fixed bitrate presets can be applied.
                // for (final label in [
                //   '${translate("Original quality")} 30M',
                //   '${translate("Ultra HD")} 14M',
                //   '${translate("High definition")} 8M',
                // ])
                //   Tooltip(
                //     message: zh ? '暂不支持固定码率' : 'Fixed bitrate is unavailable',
                //     child: _controlCenterChoice(
                //         selected: false, onPressed: null, child: Text(label)),
                //   ),
                const Divider(height: 8),
                for (final fps in [/* 144, restore when kMaxFps supports it. */ 90, 60, 30])
                  Tooltip(
                    message: reason(fps),
                    child: RdoMenuButton<int>(
                      ffi: ffi,
                      value: fps,
                      groupValue: reason(fps).isEmpty ? limit : null,
                      onChanged: reason(fps).isNotEmpty
                          ? null
                          : (_) {
                              if (ready() &&
                                  supported() &&
                                  !restricted() &&
                                  fps <= kMaxFps) {
                                bind.sessionSetCustomFps(
                                    sessionId: session, fps: fps);
                              }
                            },
                      child: Text(translate('$fps FPS')),
                    ),
                  ),
                const Divider(height: 8),
                Tooltip(
                  message: zh ? '仅显示当前连接状态' : 'Current connection status only',
                  child: _controlCenterChoice(
                    selected: secureRelay,
                    onPressed: null,
                    child: Text(translate('Use a secure relay')),
                  ),
                ),
                const Divider(height: 8),
              ]);
        });
      },
    ),
  ];
}
