$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$folder = Join-Path $env:RUNNER_TEMP "MiaoDeskDriver"
New-Item -ItemType Directory -Force -Path $folder | Out-Null
Push-Location $folder
try {
  Invoke-WebRequest 'https://github.com/VirtualDrivers/Virtual-Display-Driver/releases/download/26.12.3/VirtualDisplayDriver-x64.Driver.Only.zip' -OutFile driver.zip
  if ((Get-FileHash driver.zip).Hash -ne '9238068c6288e05445381e7bfb111d71e1a554d44f5f9293d5156d181c83c066') { throw 'Driver digest mismatch' }
  Expand-Archive driver.zip -DestinationPath . -Force
  if ((Get-AuthenticodeSignature MttVDD.cat).Status -ne 'Valid') { throw 'Invalid driver catalog' }
  $vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -property installationPath
  Copy-Item "$root\miaodesk-display.*" .
  cmd /c "`"$vs\Common7\Tools\VsDevCmd.bat`" -arch=x64 && rc miaodesk-display.rc && cl /EHsc /std:c++17 /MT /O2 miaodesk-display.cpp miaodesk-display.res /link /SUBSYSTEM:WINDOWS /OUT:MiaoDeskDisplay.exe /MANIFEST:EMBED /MANIFESTUAC:`"level='requireAdministrator' uiAccess='false'`""
  if ($LASTEXITCODE) { throw 'Display helper build failed' }
} finally { Pop-Location }
Copy-Item "$folder\MiaoDeskDisplay.exe" "flutter/build/windows/x64/runner/Release/"
