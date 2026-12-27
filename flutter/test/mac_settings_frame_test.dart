import 'dart:ui';

import 'package:flutter_hbb/desktop/pages/desktop_home_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('installed MiaoDesk receives the Mac settings protections only in Applications', () {
    const binary = 'MiaoDesk.app/Contents/MacOS/RustDesk';
    expect(MacSettingsWindow.isInstalledBundle('/Applications/$binary'), isTrue);
    expect(MacSettingsWindow.isInstalledBundle('/Volumes/Test/$binary'), isFalse);
    expect(MacSettingsWindow.isInstalledBundle('/Applications/$binary-copy'), isFalse);
  });

  test('Mac hides by default only when the menu can restore the workspace', () {
    String action(String saved, {bool menu = true}) =>
        workspaceCloseAction(saved, windows: false, hasStatusMenu: menu);
    expect(action(''), '');
    expect(action('quit'), 'quit');
    expect(action('minimize'), '');
    expect(action('', menu: false), 'quit');
  });

  test('Windows only minimizes the main window by explicit choice', () {
    String action(String saved) =>
        workspaceCloseAction(saved, windows: true, hasStatusMenu: false);
    expect(action('minimize'), 'minimize');
    expect(action(''), '');
    expect(action('quit'), '');
  });

  test('workspace settings starts on the first visible compact tab', () {
    Iterable<String> tabs(List<SettingsTabKey> visible) =>
        MacSettingsWindow.compactTabs(visible, settingsDisabled: false).keys;
    expect(tabs(SettingsTabKey.values).first, 'general');
    expect(tabs([SettingsTabKey.network, SettingsTabKey.safety]).first, 'safety');
    expect(tabs([SettingsTabKey.network, SettingsTabKey.about]),
        ['keyboard', 'network']);
    expect(tabs([SettingsTabKey.display, SettingsTabKey.about]), ['keyboard']);
  });

  test('fixed keep-awake settings never offer an ineffective unlock', () {
    for (final locked in [true, false]) {
      expect(desktopKeepAwakeSubtitle(locked: locked, fixed: true), 'Read-only');
    }
    expect(desktopKeepAwakeSubtitle(locked: true, fixed: false),
        'Unlock Security Settings');
    expect(desktopKeepAwakeSubtitle(locked: false, fixed: false),
        'Prevent sleep from interrupting an incoming remote session.');
  });

  test('client PIN only suggests unlocking when that permits changes', () {
    String? reason(
            {bool available = true, bool locked = false, bool fixed = false}) =>
        desktopPinRestriction(
            available: available, locked: locked, fixed: fixed);
    expect(reason(available: false, locked: true),
        'Not available in this version');
    expect(reason(fixed: true, locked: true), 'Read-only');
    expect(reason(fixed: true), 'Read-only');
    expect(reason(locked: true), 'Unlock Security Settings');
    expect(reason(), isNull);
  });

  test('file transfer explains the effective permission and security lock', () {
    String? reason(String mode, {bool locked = false, bool fixed = false}) =>
        desktopFileTransferRestriction(mode, locked: locked, fixed: fixed);
    expect(reason('full'), 'Full Access');
    expect(reason('view', locked: true), 'Screen Share');
    expect(reason('', fixed: true), 'Read-only');
    expect(reason('', locked: true), 'Unlock Security Settings');
    expect(reason(''), isNull);
  });

  test('keyboard fits above the taskbar after opening general settings', () {
    const work = Rect.fromLTWH(0, 0, 1366, 728);
    const general = Rect.fromLTWH(363, 183, 640, 402);
    expect(desktopSettingsFrame(general, const Size(640, 628), [work]),
        const Rect.fromLTWH(363, 100, 640, 628));
  });

  test('network editor and return stay on the scaled left monitor', () {
    const areas = [
      Rect.fromLTWH(0, 0, 1920, 1040),
      Rect.fromLTWH(-1600, 0, 1600, 840),
    ];
    const network = Rect.fromLTWH(-1200, 600, 800, 210);
    final editor =
        desktopSettingsFrame(network, const Size(640, 438) * 1.25, areas);
    expect(editor, const Rect.fromLTWH(-1200, 292.5, 800, 547.5));
    expect(desktopSettingsFrame(editor, network.size, areas),
        const Rect.fromLTWH(-1200, 292.5, 800, 210));
  });

  test('advanced security keeps the compact width and clears the menu bar', () {
    const work = Rect.fromLTWH(0, -740, 1024, 600);
    const safety = Rect.fromLTWH(4, -730, 640, 388);
    final detail =
        desktopSettingsFrame(safety, MacSettingsWindow.detailSize, [work]);
    expect(detail, const Rect.fromLTWH(4, -740, 640, 600));
    expect(desktopSettingsFrame(detail, safety.size, [work]),
        const Rect.fromLTWH(4, -740, 640, 388));
  });
}
