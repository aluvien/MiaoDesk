import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

// Run independently of the app so Windows can replace the running executable.
const _handoff = r'''
$ErrorActionPreference = 'Stop'
$ready = $false
function FullPath([string] $path) {
  return [IO.Path]::GetFullPath($path).TrimEnd('\')
}
function CheckInstall {
  $entry = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\me.aluvien.miaodesk_is1'
  if (!( $entry.InstallLocation ) -or !( $entry.DisplayIcon )) { throw 'MiaoDesk installation was not found.' }
  if ((FullPath $entry.InstallLocation) -ine $dir -or (FullPath $entry.DisplayIcon) -ine $exe) {
    throw 'The running application does not match the installed MiaoDesk path.'
  }
  return $entry
}
function CheckPackage {
  if ((Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash -ine $env:MIAO_UPDATE_SHA256) {
    throw 'The installer checksum does not match.'
  }
}
function CheckSignature {
  $parameters = New-Object System.Security.Cryptography.RSAParameters
  $parameters.Modulus = [Convert]::FromBase64String('oWBYEeSyRiGw/kefs8a9TZ1jBYbu5i0N1MMmQCayr7quyoa/jZVNxUYZ8cFNaPbi2QtxS0UfTIB6OkqW48kTZd+P7ayYSuaxD2TgRonv86YFEabOFeFi5lIb0Tx+qcnP1ZLADke+97lKgMsszPG/FapCtbiJeJUhnMNlS7DdEaN1s7qG5u4q3MbeVUo5wnnx3edC7wno+0nQADLaWrtnME3X4BUK32hiSqTL8SRAVhTKucue8NtVCZXaD1KDhGOgA9ppXcl/ZppB0ioQb6DnH+T77H08JYL+52LYp5SFm+O/Seq04V8hrS2d3jkD3afNYJI8MxbqLt7o68r868ZMidY0mj/CAcfJvFhTbwszKdqcJJMa12/xnziyyPdr+yfIkx+cvf2SMOzvg+KIVBfi8BLLxLbag4S2bqK9tKy9e1nL8UT98EdH7DIDqvs64sKWVkKzZa6oR6UBcga5qMYVyAPGVXFiF9ftpP5mCopqULvUJmuI8KtkyY4tW0HYKAr7')
  $parameters.Exponent = [byte[]]@(1, 0, 1)
  $rsa = [Security.Cryptography.RSA]::Create()
  try {
    $rsa.ImportParameters($parameters)
    $data = [Text.Encoding]::ASCII.GetBytes($env:MIAO_UPDATE_VERSION + ':' + $env:MIAO_UPDATE_SHA256)
    $signature = [Convert]::FromBase64String($env:MIAO_UPDATE_SIGNATURE)
    if (!$rsa.VerifyData($data, $signature, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)) {
      throw 'The release signature is invalid.'
    }
  } finally {
    $rsa.Dispose()
  }
}
function CheckOtherInstances {
  foreach ($process in @(Get-Process -Name 'MiaoDesk' -ErrorAction SilentlyContinue)) {
    if ($process.Id -eq $parentId) { continue }
    if ($process.Path -and (FullPath $process.Path) -ieq $exe) {
      throw 'Another MiaoDesk instance is still running. Close it and try again.'
    }
  }
}
try {
  $exe = FullPath $env:MIAO_UPDATE_EXE
  $dir = FullPath ([IO.Path]::GetDirectoryName($exe))
  $installer = $env:MIAO_UPDATE_PACKAGE
  $parentId = [int]$env:MIAO_UPDATE_PID
  $parentProcess = [Diagnostics.Process]::GetProcessById($parentId)
  $null = $parentProcess.Handle
  if ((FullPath $parentProcess.MainModule.FileName) -ine $exe) { throw 'The application process does not match.' }
  $entry = CheckInstall
  if ([version]$env:MIAO_UPDATE_VERSION -le [version]$entry.DisplayVersion) { throw 'The installer is not newer than the installed version.' }
  CheckSignature
  CheckPackage
  CheckOtherInstances
  [Console]::WriteLine('READY')
  [Console]::Out.Flush()
  $ready = $true
  $parentProcess.WaitForExit()
  $null = CheckInstall
  CheckOtherInstances
  CheckPackage
  $setup = Start-Process -FilePath $installer -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/NOCLOSEAPPLICATIONS', '/NORESTARTAPPLICATIONS', ('/DIR="' + $dir + '"')) -Wait -PassThru
  if ($setup.ExitCode -ne 0) { throw ('The installer failed with exit code ' + $setup.ExitCode + '.') }
  $installed = CheckInstall
  if ([version]$installed.DisplayVersion -ne [version]$env:MIAO_UPDATE_VERSION -or !(Test-Path -LiteralPath $exe -PathType Leaf)) {
    throw 'The installed version could not be confirmed. Open MiaoDesk manually after checking the installation.'
  }
  Start-Process -FilePath $exe -WorkingDirectory $dir
} catch {
  if ($ready) {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'MiaoDesk update') | Out-Null
  } else {
    [Console]::WriteLine('ERROR: ' + $_.Exception.Message)
  }
  exit 1
}
''';

String _encodedCommand(String command) {
  final bytes = <int>[];
  for (final unit in command.codeUnits) {
    bytes.add(unit & 0xff);
    bytes.add(unit >> 8);
  }
  return base64Encode(bytes);
}

Future<void> installMiaoWindows(
    File file, String sha256Hex, String version, String signature) async {
  if (!Platform.isWindows ||
      !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256Hex) ||
      !RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(version) ||
      signature.length != 512 ||
      !RegExp(r'^[A-Za-z0-9+/]{512}$').hasMatch(signature) ||
      p.windows.basename(file.path).toLowerCase() !=
          'miaodesk-windows-x64.exe') {
    throw const FormatException('Invalid Windows update package');
  }
  final executable =
      await File(Platform.resolvedExecutable).resolveSymbolicLinks();
  if (p.windows.basename(executable).toLowerCase() != 'miaodesk.exe') {
    throw const FormatException(
        'MiaoDesk is not running from an installed copy');
  }
  final installer = await file.resolveSymbolicLinks();
  final handle = await File(installer).open();
  try {
    final header = await handle.read(2);
    if (header.length != 2 || header[0] != 0x4d || header[1] != 0x5a) {
      throw const FormatException('Invalid Windows executable');
    }
  } finally {
    await handle.close();
  }
  final root = Platform.environment['SystemRoot'];
  if (root == null || !p.windows.isAbsolute(root)) {
    throw StateError('Windows system directory is unavailable');
  }
  final powershell = p.windows
      .join(root, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  final helper = await Process.start(
    powershell,
    [
      '-NoProfile',
      '-NonInteractive',
      '-EncodedCommand',
      _encodedCommand(_handoff)
    ],
    workingDirectory: Directory.systemTemp.path,
    environment: {
      'MIAO_UPDATE_EXE': executable,
      'MIAO_UPDATE_PACKAGE': installer,
      'MIAO_UPDATE_SHA256': sha256Hex.toLowerCase(),
      'MIAO_UPDATE_SIGNATURE': signature,
      'MIAO_UPDATE_VERSION': version,
      'MIAO_UPDATE_PID': '$pid',
    },
    mode: ProcessStartMode.detachedWithStdio,
  );
  unawaited(helper.stderr.drain<void>());
  String response;
  try {
    response = await helper.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(seconds: 60));
  } catch (_) {
    helper.kill();
    rethrow;
  }
  if (response != 'READY') {
    helper.kill();
    throw StateError(response);
  }
  exit(0);
}
