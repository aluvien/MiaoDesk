import 'dart:io';
import 'package:path/path.dart' as p;

// Stage beside the installed app, never in its preferences or support directory.
const _prepare = r'''
set -eu
app=$1; disk=$2; stage=$3; version=$4; build=$5; arch=$6; hash=$7
test -w "${app%/*}"
test "$(shasum -a 256 "$disk" | cut -d ' ' -f1)" = "$hash"
team=$(codesign -dv --verbose=4 "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[[ "$team" =~ ^[A-Z0-9]{10}$ ]]
req="anchor apple generic and identifier \"com.carriez.rustdesk\" and certificate leaf[subject.OU] = \"$team\""
codesign --verify --strict -R="$req" "$app"
mkdir "$stage/mount"
hdiutil attach -nobrowse -readonly -mountpoint "$stage/mount" "$disk" >/dev/null
trap 'hdiutil detach "$stage/mount" >/dev/null' EXIT
next="$stage/MiaoDesk.app"
test ! -L "$stage/mount/MiaoDesk.app"
ditto "$stage/mount/MiaoDesk.app" "$next"
codesign --verify --deep --strict -R="$req" "$next"
plist="$next/Contents/Info.plist"
test "$(plutil -extract CFBundleVersion raw "$plist")" = "$build"
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$version"
test "$(plutil -extract CFBundleExecutable raw "$plist")" = RustDesk
/usr/bin/file -b "$next/Contents/MacOS/RustDesk" | grep -qw "$arch"
''';

const _replace = r'''
set -eu
app=$1; stage=$2; oldpid=$3; cache=$4
for ((i=0; i<300; i++)); do
  if ! kill -0 "$oldpid" 2>/dev/null; then break; fi
  sleep 0.1
done
if kill -0 "$oldpid" 2>/dev/null; then exit 1; fi
if ! mv "$app" "$stage/previous.app"; then
  /usr/bin/open "$app"
  exit 1
fi
if mv "$stage/MiaoDesk.app" "$app" && /usr/bin/open "$app"; then
  rm -rf "$stage" "$cache"
else
  if test -e "$app"; then mv "$app" "$stage/failed.app"; fi
  mv "$stage/previous.app" "$app"
  /usr/bin/open "$app"
  /usr/bin/osascript -e 'display alert "MiaoDesk" message "Update failed. The previous version was restored."'
fi
''';

Future<void> installMiaoMac(File file, String digest, String version) async {
  final executable = Platform.resolvedExecutable;
  final app = p.dirname(p.dirname(p.dirname(executable)));
  if (p.basename(app) != 'MiaoDesk.app' ||
      executable != p.join(app, 'Contents', 'MacOS', 'RustDesk') ||
      app.startsWith('/Volumes/') ||
      app.contains('/AppTranslocation/')) {
    throw const FileSystemException('Install MiaoDesk in Applications first');
  }
  final stage = await Directory(p.dirname(app)).createTemp('.MiaoDesk-');
  const env = {'PATH': '/usr/bin:/bin:/usr/sbin:/sbin'};
  try {
    final parts = version.split('.');
    final result = await Process.run(
        '/bin/bash',
        [
          '-c',
          _prepare,
          'MiaoDesk',
          app,
          file.path,
          stage.path,
          parts.take(3).join('.'),
          parts.last,
          Platform.version.contains('macos_x64') ? 'x86_64' : 'arm64',
          digest
        ],
        environment: env,
        includeParentEnvironment: false);
    if (result.exitCode != 0) {
      throw const FormatException('Mac package verification failed');
    }
    await Process.start('/bin/bash',
        ['-c', _replace, 'MiaoDesk', app, stage.path, '$pid', file.parent.path],
        environment: env,
        includeParentEnvironment: false,
        mode: ProcessStartMode.detached);
    exit(0);
  } catch (_) {
    // A failed detach must never lead to recursively deleting a mounted image.
    if (!await Directory(p.join(stage.path, 'mount', 'MiaoDesk.app'))
        .exists()) {
      await stage.delete(recursive: true);
    }
    rethrow;
  }
}
