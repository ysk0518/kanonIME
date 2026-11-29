param(
  [switch]$Build,
  [switch]$Install,
  [switch]$SelectKanon,
  [switch]$OpenPreview,
  [string]$Tap = '',
  [string]$Screenshot = '',
  [string]$Target = '',
  [ValidateSet('release', 'debug')][string]$BuildMode = 'release',
  [switch]$Status
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$deviceHdc = 'C:/Program Files/Huawei/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe'
$devEcoNode = 'C:/Program Files/Huawei/DevEco Studio/tools/node/node.exe'
$devEcoHvigor = 'C:/Program Files/Huawei/DevEco Studio/tools/hvigor/bin/hvigorw.js'
$hapPath = Join-Path $projectRoot 'entry/build/default/outputs/default/entry-default-signed.hap'
$localDir = Join-Path $projectRoot '.local'

if (!(Test-Path -LiteralPath $deviceHdc)) { throw "HDC not found: $deviceHdc" }
if (!$Build -and !$Install -and !$SelectKanon -and !$OpenPreview -and
    !$Tap -and !$Screenshot -and !$Status) {
  $Build = $true
  $Install = $true
}

function Invoke-Device([string[]]$Arguments) {
  $output = & $deviceHdc -t $Target @Arguments 2>&1
  if ($LASTEXITCODE -ne 0) {
    throw "HDC failed: $($Arguments -join ' ')`n$($output -join "`n")"
  }
  return $output
}

if ($Build) {
  if (!(Test-Path -LiteralPath $devEcoNode) -or !(Test-Path -LiteralPath $devEcoHvigor)) {
    throw 'DevEco Studio build tools not found.'
  }
  New-Item -ItemType Directory -Path $localDir -Force | Out-Null
  # An incremental build can keep packaging an old native library after
  # entry/libs changes (a git checkout or a rebuilt bridge). Rebuild from
  # scratch when any library is newer than the last signed HAP.
  if (Test-Path -LiteralPath $hapPath) {
    $hapTime = (Get-Item -LiteralPath $hapPath).LastWriteTimeUtc
    $newerLibrary = @(Get-ChildItem -LiteralPath (Join-Path $projectRoot 'entry/libs') -Recurse -File -ErrorAction SilentlyContinue |
      Where-Object { $_.LastWriteTimeUtc -gt $hapTime })
    if ($newerLibrary.Count -gt 0) {
      Remove-Item -LiteralPath (Join-Path $projectRoot 'entry/build') -Recurse -Force -ErrorAction SilentlyContinue
      Write-Output "Native library changed ($($newerLibrary[0].Name)); rebuilding the HAP from scratch."
    }
  }
  $env:DEVECO_SDK_HOME = 'C:/Program Files/Huawei/DevEco Studio/sdk'
  $env:JAVA_HOME = 'C:/Program Files/Huawei/DevEco Studio/jbr'
  $buildLog = Join-Path $localDir 'fast-device-build.log'
  $watch = [System.Diagnostics.Stopwatch]::StartNew()
  $previousErrorAction = $ErrorActionPreference
  try {
    $ErrorActionPreference = 'Continue'
    # --no-daemon: a hvigor daemon left behind can keep the output handle open,
    # so this call never returned after BUILD SUCCESSFUL.
    & $devEcoNode $devEcoHvigor assembleHap --mode module -p product=default -p module=entry@default -p "buildMode=$BuildMode" --no-daemon *> $buildLog
    $buildExitCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previousErrorAction
  }
  $watch.Stop()
  if ($buildExitCode -ne 0) {
    Get-Content -LiteralPath $buildLog -Tail 45
    throw "Build failed. Full log: $buildLog"
  }
  Write-Output ('Build ({0}): {1:N1}s' -f $BuildMode, $watch.Elapsed.TotalSeconds)
}

if ($Install -or $SelectKanon -or $OpenPreview -or $Tap -or $Screenshot -or $Status) {
  Import-Module (Join-Path $PSScriptRoot 'device/KanonDevice.psm1') -ErrorAction Stop
  if (!$Target) {
    $targets = @(& $deviceHdc list targets -v)
    if ($LASTEXITCODE -ne 0) { throw 'Could not list HDC targets.' }
    $usb = @($targets | Where-Object { $_ -match '\sUSB\s+Connected\s' } |
      ForEach-Object { ($_ -split '\s+')[0] })
    $tcp = @($targets | Where-Object { $_ -match '\sTCP\s+Connected\s' } |
      ForEach-Object { ($_ -split '\s+')[0] })
    if ($usb.Count -eq 1) { $Target = $usb[0] }
    elseif ($usb.Count -gt 1) { throw "Multiple USB devices connected: $($usb -join ', '). Pass -Target." }
    elseif ($tcp.Count -eq 1) { $Target = $tcp[0] }
    elseif ($tcp.Count -gt 1) { throw "Multiple TCP devices connected: $($tcp -join ', '). Pass -Target." }
    else { throw 'No connected HDC device found. Check the USB connection and try again.' }
  }
  Write-Output "Device: $Target"
}

if ($Install) {
  Assert-KanonDeviceReady -Target $Target
  if (!(Test-Path -LiteralPath $hapPath)) { throw "Signed HAP not found: $hapPath" }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $hapArchive = [IO.Compression.ZipFile]::OpenRead($hapPath)
  try {
    $manifestEntry = $hapArchive.GetEntry('module.json')
    if ($null -eq $manifestEntry) { throw 'HAP module.json not found.' }
    $manifestReader = [IO.StreamReader]::new($manifestEntry.Open())
    try { $hapManifest = $manifestReader.ReadToEnd() | ConvertFrom-Json }
    finally { $manifestReader.Dispose() }
    if ($hapManifest.app.debug -isnot [bool]) { throw 'HAP debug attribute is missing or invalid.' }
    $expectedDebug = $BuildMode -eq 'debug'
    if ($hapManifest.app.debug -ne $expectedDebug) {
      throw "HAP build mode differs from $BuildMode. Rebuild with -Build -Install -BuildMode $BuildMode."
    }
  } finally { $hapArchive.Dispose() }
  $watch = [System.Diagnostics.Stopwatch]::StartNew()
  # hdc exits 0 even when the bundle manager rejects the HAP (for example,
  # code 9568332 after the signing certificate changes). Treat it as a failure.
  $installOutput = (Invoke-Device @('install', '-r', $hapPath)) -join "`n"
  if ($installOutput -notmatch '\binstall bundle successfully\b' -or
      $installOutput -match '(?m)^[ \t]*\[(?:Fail|Error)\]|\b(?:error\s*:|failed\b)') {
    throw "Install failed: $installOutput"
  }
  $watch.Stop()
  Write-Output ('Install: {0:N1}s' -f $watch.Elapsed.TotalSeconds)
}
if ($SelectKanon) {
  Assert-KanonDeviceReady -Target $Target
  Invoke-Device @('shell', 'ime', '-s', 'local.yplic.kanon') | Out-Null
  Write-Output 'IME: kanon'
}
if ($OpenPreview) {
  Assert-KanonDeviceReady -Target $Target
  Invoke-Device @('shell', 'aa', 'start', '-a', 'EntryAbility', '-b', 'local.yplic.kanon',
    '--pb', 'kanonPreview', 'true', '--pb', 'kanonKeepAwake', 'true') | Out-Null
  Start-Sleep -Milliseconds 650
  Write-Output 'Preview: opened (keyboard chooser may appear)'
}
$tapCount = 0
foreach ($point in ($Tap -split ';' | Where-Object { $_ })) {
  if ($point -notmatch '^(\d+),(\d+)$') { throw "Invalid tap '$point'; use x,y." }
  $x, $y = $Matches[1], $Matches[2]
  Assert-KanonDeviceReady -Target $Target
  Invoke-Device @('shell', 'uinput', '-T', '-c', $x, $y) | Out-Null
  $tapCount++
}
if ($tapCount -gt 0) { Write-Output "Taps: $tapCount" }
if ($Screenshot) {
  if ($Screenshot -notmatch '^[a-zA-Z0-9_-]+$') {
    throw 'Screenshot must be a simple name without a path or extension.'
  }
  $shotDir = Join-Path $localDir 'screenshots'
  $localShot = Join-Path $shotDir "$Screenshot.jpeg"
  Save-KanonScreenshot -Target $Target -Path $localShot | Out-Null
  Write-Output "Screenshot: $localShot"
}
if ($Status) {
  $currentIme = @(Invoke-Device @('shell', 'ime', '-g')) -join ' '
  Write-Output "Current IME: $currentIme"
}
