import 'dart:async';

import 'package:auto_size_text_field/auto_size_text_field.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoButton, CupertinoTextField, OverlayVisibilityMode;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/connection_page_title.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_hbb/models/peer_model.dart';

import '../../common.dart';
import '../../common/widgets/peer_tab_page.dart';
import '../../common/widgets/autocomplete.dart';
import '../../consts.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import '../../models/peer_tab_model.dart';
import 'devices_page.dart';
import 'home_page.dart';
import '../widgets/ios_workspace_style.dart';

/// Connection page for connecting to a remote peer.
class ConnectionPage extends StatefulWidget implements PageShape {
  ConnectionPage({
    Key? key,
    required this.appBarActions,
    this.assistanceOnly = false,
  })  : title = translate(assistanceOnly ? 'Remote assistance' : 'Connection'),
        super(key: key);

  final bool assistanceOnly;

  @override
  final icon = const Icon(Icons.connected_tv);

  @override
  final String title;

  @override
  final List<Widget> appBarActions;

  @override
  State<ConnectionPage> createState() => _ConnectionPageState();
}

/// State for the connection page.
class _ConnectionPageState extends State<ConnectionPage> {
  /// Controller for the id input bar.
  final _idController = IDTextEditingController();
  final RxBool _idEmpty = true.obs;
  bool _assistanceIdEdited = false;

  bool get _nativeAssistance =>
      (isIOS || isAndroid) && !isWeb && widget.assistanceOnly;

  final FocusNode _idFocusNode = FocusNode();
  final TextEditingController _idEditingController = TextEditingController();

  final AllPeersLoader _allPeersLoader = AllPeersLoader();

  StreamSubscription? _uniLinksSubscription;

  // https://github.com/flutter/flutter/issues/157244
  Iterable<Peer> _autocompleteOpts = [];

  _ConnectionPageState() {
    if (!isWeb) _uniLinksSubscription = listenUniLinks();
    _idController.addListener(() {
      if (_nativeAssistance) {
        _assistanceIdEdited = true;
        _idEmpty.value = _idController.id.isEmpty;
      } else {
        _idEmpty.value = _idController.text.isEmpty;
      }
    });
    Get.put<IDTextEditingController>(_idController);
  }

  @override
  void initState() {
    super.initState();
    _allPeersLoader.init(setState);
    _idFocusNode.addListener(onFocusChanged);
    if (_idController.text.isEmpty) {
      final nativeAssistance = _nativeAssistance;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final lastRemoteId = await bind.mainGetLastRemoteId();
        if (nativeAssistance && (!mounted || _assistanceIdEdited)) return;
        if (lastRemoteId != _idController.id) {
          setState(() {
            _idController.id = lastRemoteId;
          });
        }
      });
    }
    Get.put<TextEditingController>(_idEditingController);
  }

  @override
  Widget build(BuildContext context) {
    Provider.of<FfiModel>(context);
    if (widget.assistanceOnly) {
      return _buildAssistancePage();
    }
    return CustomScrollView(
      slivers: [
        SliverList(
            delegate: SliverChildListDelegate([
          if (!bind.isCustomClient() && !isIOS)
            Obx(() => _buildUpdateUI(stateGlobal.updateUrl.value)),
          _buildRemoteIDTextField(),
        ])),
        SliverFillRemaining(
          hasScrollBody: true,
          child: PeerTabPage(),
        )
      ],
    ).marginOnly(top: 2, left: 10, right: 10);
  }

  Widget _buildAssistancePage() {
    if (_nativeAssistance) {
      return LayoutBuilder(
          builder: (_, viewport) => _buildIosAssistancePage(viewport.maxHeight));
    }

    final theme = Theme.of(context);
    final visibleTabs = Provider.of<PeerTabModel>(context).isVisibleEnabled;
    final showRecent = visibleTabs[PeerTabIndex.recent.index];
    final showFavorites = visibleTabs[PeerTabIndex.fav.index];
    final hasShortcuts = showRecent || showFavorites;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          constraints: kMobilePageConstraints,
          child: Material(
            color: theme.brightness == Brightness.dark
                ? theme.cardColor
                : Colors.white,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!bind.isCustomClient() && !isIOS)
                    Obx(() => _buildUpdateUI(stateGlobal.updateUrl.value)),
                  Text(
                      translate(
                          'Enter the remote device ID. You may be asked for a password or approval.'),
                      style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 8),
                  _buildRemoteIDTextField(showConnectButton: false),
                  Obx(
                    () => ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 52),
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xff2468df),
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              theme.brightness == Brightness.dark
                                  ? theme.colorScheme.surfaceContainerHighest
                                  : const Color(0xffadcafe),
                          disabledForegroundColor:
                              theme.brightness == Brightness.dark
                                  ? theme.colorScheme.onSurfaceVariant
                                  : const Color(0xff344e76),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _idEmpty.value ? null : onConnect,
                        icon: const Icon(Icons.arrow_forward),
                        label: Text(translate('Start remote control')),
                      ),
                    ),
                  ),
                  if (hasShortcuts) ...[
                    const SizedBox(height: 20),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        if (showRecent)
                          _buildPeerListShortcut(
                            label: translate('Recent sessions'),
                            tab: PeerTabIndex.recent,
                          ),
                        if (showFavorites)
                          _buildPeerListShortcut(
                            label: translate('Favorites'),
                            tab: PeerTabIndex.fav,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIosAssistancePage(double viewportHeight) {
    final theme = Theme.of(context);
    final visibleTabs = Provider.of<PeerTabModel>(context).isVisibleEnabled;
    final showRecent = visibleTabs[PeerTabIndex.recent.index];
    final showFavorites = visibleTabs[PeerTabIndex.fav.index];
    final hasShortcuts = showRecent || showFavorites;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
          IosWorkspaceStyle.gutter, 24, IosWorkspaceStyle.gutter, 32),
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          constraints: kMobilePageConstraints,
          child: Material(
            color: IosWorkspaceStyle.surface(context),
            borderRadius: BorderRadius.circular(IosWorkspaceStyle.radius),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22,20,22,30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    translate('Control a partner device'),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    translate(
                        'Enter the partner device ID and use a verification code or request approval to start remote control.'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: IosWorkspaceStyle.secondaryText(context),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    translate('Partner device ID'),
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 8),
                  _buildAssistanceField(viewportHeight),
                  const SizedBox(height: 36),
                  Obx(
                    () => ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 52),
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xff2468df),
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              theme.brightness == Brightness.dark
                                  ? const Color(0xff253e64)
                                  : const Color(0xff9fbdff),
                          disabledForegroundColor:
                              theme.brightness == Brightness.dark
                                  ? const Color(0xffa9bad5)
                                  : const Color(0xffffffff),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _idEmpty.value ? null : onConnect,
                        child: Text(
                          translate('Start remote control'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: Colors.white, fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (hasShortcuts) ...[
                    const SizedBox(height: 20),
                    _buildIosPeerShortcuts(
                      showRecent: showRecent,
                      showFavorites: showFavorites,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIosPeerShortcuts({
    required bool showRecent,
    required bool showFavorites,
  }) {
    if (showRecent && showFavorites) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: _buildPeerListShortcut(
                label: translate('Recent connections'),
                tab: PeerTabIndex.recent,
              ),
            ),
            Container(
                width: 1,
                height: 20,
                color: IosWorkspaceStyle.divider(context)),
            Flexible(
              child: _buildPeerListShortcut(
                label: translate('Favorite devices'),
                tab: PeerTabIndex.fav,
              ),
            ),
          ],
        ),
      );
    }

    return Center(
      child: _buildPeerListShortcut(
        label:
            translate(showRecent ? 'Recent connections' : 'Favorite devices'),
        tab: showRecent ? PeerTabIndex.recent : PeerTabIndex.fav,
      ),
    );
  }

  Widget _buildPeerListShortcut({
    required String label,
    required PeerTabIndex tab,
  }) {
    if (_nativeAssistance &&
        isOptionFixed(kOptionPeerTabIndex) &&
        gFFI.peerTabModel.currentTab != tab.index) {
      return Tooltip(
        message: "${translate('Settings')} · ${translate('Read-only')}",
        child: TextButton.icon(
          onPressed: null,
          icon: const Icon(Icons.lock_outline, size: 14),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    return TextButton(
      onPressed: () {
        if ((isIOS || isAndroid) && !isWeb && widget.assistanceOnly) {
          final focusManager = FocusManager.instance;
          focusManager.primaryFocus?.unfocus();
          focusManager.applyFocusChangesIfNeeded();
        }
        openMobilePeerList(context, tab);
      },
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  /// Callback for the connect button.
  /// Connects to the selected peer.
  void onConnect() {
    var id = _idController.id;
    if (_nativeAssistance && id.isEmpty) return;
    if (_nativeAssistance && _idFocusNode.hasFocus) {
      _idFocusNode.unfocus();
      FocusManager.instance.applyFocusChangesIfNeeded();
    }
    connect(context, id);
  }

  void onFocusChanged() {
    _idEmpty.value = _nativeAssistance
        ? _idController.id.isEmpty
        : _idEditingController.text.isEmpty;
    if (_idFocusNode.hasFocus) {
      if (_allPeersLoader.needLoad) {
        _allPeersLoader.getAllPeers();
      }

      final field = _nativeAssistance ? _idController : _idEditingController;
      final textLength = field.text.length;
      // Select all to facilitate removing text, just following the behavior of address input of chrome.
      field.selection =
          TextSelection(baseOffset: 0, extentOffset: textLength);
    }
  }

  /// UI for software update.
  /// If _updateUrl] is not empty, shows a button to update the software.
  Widget _buildUpdateUI(String updateUrl) {
    return updateUrl.isEmpty
        ? const SizedBox(height: 0)
        : InkWell(
            onTap: () async {
              final url = 'https://rustdesk.com/download';
              // https://pub.dev/packages/url_launcher#configuration
              // https://developer.android.com/training/package-visibility/use-cases#open-urls-custom-tabs
              //
              // `await launchUrl(Uri.parse(url))` can also run if skip
              // 1. The following check
              // 2. `<action android:name="android.support.customtabs.action.CustomTabsService" />` in AndroidManifest.xml
              //
              // But it is better to add the check.
              await launchUrl(Uri.parse(url));
            },
            child: Container(
                alignment: AlignmentDirectional.center,
                width: double.infinity,
                color: Colors.pinkAccent,
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(translate('Download new version'),
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold))));
  }

  Widget _buildAssistanceField(double viewportHeight) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CupertinoTextField(
        controller: _idController,
        focusNode: _idFocusNode,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          color: IosWorkspaceStyle.controlFill(context),
          borderRadius: BorderRadius.circular(12),
        ),
        placeholder: translate('Enter device ID'),
        placeholderStyle: TextStyle(
            color: IosWorkspaceStyle.secondaryText(context), fontSize: 16),
        style: TextStyle(fontSize: 18, color: theme.colorScheme.onSurface),
        keyboardType: TextInputType.visiblePassword,
        autocorrect: false,
        enableSuggestions: false,
        inputFormatters: [IDTextInputFormatter()],
        onSubmitted: (_) => onConnect(),
        suffixMode: OverlayVisibilityMode.editing,
        suffix: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _idController.clear,
          child: Icon(Icons.cancel,
              size: 19,
              color: IosWorkspaceStyle.secondaryText(context),
              semanticLabel: translate('Clear')),
        ),
      ),
      // Keep the label and the explicit start button clear of search results.
      ListenableBuilder(
        listenable: Listenable.merge([_idFocusNode, _idController]),
        builder: (context, _) {
          if (!_idFocusNode.hasFocus || _idController.id.isEmpty) {
            return const SizedBox.shrink();
          }
          if (_allPeersLoader.peers.isEmpty && !_allPeersLoader.isPeersLoaded) {
            return const Padding(
                padding: EdgeInsets.all(12),
                child: CupertinoActivityIndicator());
          }
          final query = int.tryParse(_idController.id) == null
              ? _idController.text.toLowerCase()
              : _idController.id;
          final matches = _allPeersLoader.peers
              .where((peer) =>
                  peer.id.toLowerCase().contains(query) ||
                  peer.username.toLowerCase().contains(query) ||
                  peer.hostname.toLowerCase().contains(query) ||
                  peer.alias.toLowerCase().contains(query))
              .toList();
          _allPeersLoader.queryOnlines(matches);
          if (matches.isEmpty) return const SizedBox.shrink();
          return TextFieldTapRegion(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: (viewportHeight * .30).clamp(78.0, 192.0)),
              child: ListView.separated(
                primary: false,
                shrinkWrap: true,
                padding: const EdgeInsets.only(top: 4),
                itemCount: matches.length,
                separatorBuilder: (_, __) => Divider(
                    height: 1,
                    indent: 12,
                    color: IosWorkspaceStyle.divider(context)),
                itemBuilder: (context, i) {
                  final peer = matches[i];
                  return AutocompletePeerTile(
                    peer: peer,
                    onSelect: () {
                      _idFocusNode.unfocus();
                      _idController.id = peer.id;
                    },
                  );
                },
              ),
            ),
          );
        },
      ),
    ]);
  }

  /// UI for the remote ID TextField.
  /// Search for a peer and connect to it if the id exists.
  Widget _buildRemoteIDTextField({bool showConnectButton = true}) {
    final w = Container(
      height: widget.assistanceOnly ? null : 84,
      constraints: widget.assistanceOnly
          ? const BoxConstraints(minHeight: 84)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Ink(
          decoration: BoxDecoration(
            color: widget.assistanceOnly
                ? (Theme.of(context).brightness == Brightness.dark
                    ? Theme.of(context).colorScheme.surface
                    : const Color(0xfff0f5ff))
                : Theme.of(context).cardColor,
            borderRadius: const BorderRadius.all(Radius.circular(13)),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Container(
                  padding: const EdgeInsets.only(left: 16, right: 16),
                  child: RawAutocomplete<Peer>(
                    optionsBuilder: (TextEditingValue textEditingValue) {
                      if (textEditingValue.text.isEmpty) {
                        _autocompleteOpts = const Iterable<Peer>.empty();
                      } else if (_allPeersLoader.peers.isEmpty &&
                          !_allPeersLoader.isPeersLoaded) {
                        Peer emptyPeer = Peer(
                          id: '',
                          username: '',
                          hostname: '',
                          alias: '',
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
                        _autocompleteOpts = [emptyPeer];
                      } else {
                        String textWithoutSpaces =
                            textEditingValue.text.replaceAll(" ", "");
                        if (int.tryParse(textWithoutSpaces) != null) {
                          textEditingValue = TextEditingValue(
                            text: textWithoutSpaces,
                            selection: textEditingValue.selection,
                          );
                        }
                        String textToFind = textEditingValue.text.toLowerCase();

                        _autocompleteOpts = _allPeersLoader.peers
                            .where((peer) =>
                                peer.id.toLowerCase().contains(textToFind) ||
                                peer.username
                                    .toLowerCase()
                                    .contains(textToFind) ||
                                peer.hostname
                                    .toLowerCase()
                                    .contains(textToFind) ||
                                peer.alias.toLowerCase().contains(textToFind))
                            .toList();
                        _allPeersLoader.queryOnlines(_autocompleteOpts);
                      }
                      return _autocompleteOpts;
                    },
                    focusNode: _idFocusNode,
                    textEditingController: _idEditingController,
                    fieldViewBuilder: (BuildContext context,
                        TextEditingController fieldTextEditingController,
                        FocusNode fieldFocusNode,
                        VoidCallback onFieldSubmitted) {
                      updateTextAndPreserveSelection(
                          fieldTextEditingController, _idController.text);
                      return AutoSizeTextField(
                        controller: fieldTextEditingController,
                        focusNode: fieldFocusNode,
                        minFontSize: 18,
                        autocorrect: false,
                        enableSuggestions: false,
                        keyboardType: TextInputType.visiblePassword,
                        // keyboardType: TextInputType.number,
                        onChanged: (String text) {
                          _idController.id = text;
                        },
                        style: const TextStyle(
                          fontFamily: 'WorkSans',
                          fontWeight: FontWeight.bold,
                          fontSize: 30,
                          color: MyTheme.idColor,
                        ),
                        decoration: InputDecoration(
                          labelText: translate('Remote ID'),
                          border: InputBorder.none,
                          helperStyle: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: MyTheme.darkGray,
                          ),
                          labelStyle: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                            letterSpacing: 0.2,
                            color: MyTheme.darkGray,
                          ),
                        ),
                        inputFormatters: [IDTextInputFormatter()],
                        onSubmitted: (_) {
                          onConnect();
                        },
                      );
                    },
                    onSelected: (option) {
                      setState(() {
                        _idController.id = option.id;
                        FocusScope.of(context).unfocus();
                      });
                    },
                    optionsViewBuilder: (BuildContext context,
                        AutocompleteOnSelected<Peer> onSelected,
                        Iterable<Peer> options) {
                      options = _autocompleteOpts;
                      double maxHeight = options.length * 50;
                      if (options.length == 1) {
                        maxHeight = 52;
                      } else if (options.length == 3) {
                        maxHeight = 146;
                      } else if (options.length == 4) {
                        maxHeight = 193;
                      }
                      maxHeight = maxHeight.clamp(0, 200);
                      return Align(
                          alignment: Alignment.topLeft,
                          child: Container(
                              decoration: BoxDecoration(
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.3),
                                    blurRadius: 5,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                  borderRadius: BorderRadius.circular(5),
                                  child: Material(
                                      elevation: 4,
                                      child: ConstrainedBox(
                                          constraints: BoxConstraints(
                                            maxHeight: maxHeight,
                                            maxWidth: 320,
                                          ),
                                          child: _allPeersLoader
                                                      .peers.isEmpty &&
                                                  !_allPeersLoader.isPeersLoaded
                                              ? Container(
                                                  height: 80,
                                                  child: Center(
                                                      child:
                                                          CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                  )))
                                              : ListView(
                                                  padding:
                                                      EdgeInsets.only(top: 5),
                                                  children: options
                                                      .map((peer) =>
                                                          AutocompletePeerTile(
                                                              onSelect: () =>
                                                                  onSelected(
                                                                      peer),
                                                              peer: peer))
                                                      .toList(),
                                                ))))));
                    },
                  ),
                ),
              ),
              Obx(() => Offstage(
                      offstage: _idEmpty.value,
                      child: IconButton(
                          onPressed: () {
                            setState(() {
                              _idController.clear();
                            });
                          },
                          icon: Icon(Icons.clear, color: MyTheme.darkGray)),
                    )),
              if (showConnectButton)
                SizedBox(
                  width: 60,
                  height: 60,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_forward,
                        color: MyTheme.darkGray, size: 45),
                    onPressed: onConnect,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final child = Column(children: [
      if (isWebDesktop)
        getConnectionPageTitle(context, true)
            .marginOnly(bottom: 10, top: 15, left: 12),
      w
    ]);
    return Align(
        alignment: Alignment.topCenter,
        child: Container(constraints: kMobilePageConstraints, child: child));
  }

  @override
  void dispose() {
    _uniLinksSubscription?.cancel();
    _idController.dispose();
    _idFocusNode.removeListener(onFocusChanged);
    _allPeersLoader.clear();
    _idFocusNode.dispose();
    _idEditingController.dispose();
    if (Get.isRegistered<IDTextEditingController>()) {
      Get.delete<IDTextEditingController>();
    }
    if (Get.isRegistered<TextEditingController>()) {
      Get.delete<TextEditingController>();
    }
    super.dispose();
  }
}
