param(
  [string]$EngineRoot = 'D:/kanon-engine',
  # Release compiles Mozc with -O2 -DNDEBUG. The older unconfigured build
  # directory compiled it without optimization: engine startup took about
  # 0.65 s on the phone instead of about 0.03 s, and conversions were several
  # times slower.
  [string]$BuildDirectory = '',
  [int]$Parallel = 8
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$source = Join-Path $repoRoot 'native/bridge'
$destination = Join-Path $EngineRoot 'bridge'
if (!$BuildDirectory) { $BuildDirectory = Join-Path $EngineRoot 'build-ohos-release' }
$builtLibrary = Join-Path $EngineRoot 'libs/arm64-v8a/libkanon_bridge.so'
$appLibrary = Join-Path $repoRoot 'entry/libs/arm64-v8a/libkanon_bridge.so'
$cmakeDirectory = 'C:/Program Files/Microsoft Visual Studio/2022/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin'
$cmake = Join-Path $cmakeDirectory 'cmake.exe'
$ninjaDirectory = 'C:/Program Files/Microsoft Visual Studio/2022/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/Ninja'
$ohosSdk = 'C:/Program Files/Huawei/DevEco Studio/sdk/default/openharmony'
$env:PATH = "$ninjaDirectory;$cmakeDirectory;C:/Program Files/Git/bin;$env:PATH"

# Mozc's code generators need Python 3.8 or newer (they use assignment
# expressions). Put a suitable interpreter first on PATH for the build.
$python = $null
foreach ($candidate in @(Get-Command python -All -ErrorAction SilentlyContinue)) {
  if ($candidate.Source -notmatch '\.exe$') { continue }
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { $reported = (& $candidate.Source --version 2>&1 | Out-String) } catch { $reported = '' }
  finally { $ErrorActionPreference = $previous }
  if ($reported -match 'Python (\d+\.\d+)' -and [version]$Matches[1] -ge [version]'3.8') {
    $python = $candidate.Source
    break
  }
}
if (!$python) { throw 'Python 3.8 or newer is required to build Mozc.' }
$env:PATH = "$(Split-Path -Parent $python);$env:PATH"

if (!(Test-Path -LiteralPath (Join-Path $BuildDirectory 'CMakeCache.txt'))) {
  & $cmake -S $EngineRoot -B $BuildDirectory -G Ninja `
    "-DCMAKE_TOOLCHAIN_FILE=$ohosSdk/native/build/cmake/ohos.toolchain.cmake" `
    -DOHOS_ARCH=arm64-v8a -DCMAKE_MAKE_PROGRAM=ninja -DCMAKE_BUILD_TYPE=Release
  if ($LASTEXITCODE -ne 0) { throw "Configuring the engine build failed: $LASTEXITCODE" }
}
$buildType = (Select-String -LiteralPath (Join-Path $BuildDirectory 'CMakeCache.txt') -Pattern '^CMAKE_BUILD_TYPE:STRING=(.*)$').Matches.Groups[1].Value
if ($buildType -ne 'Release') { throw "The engine build in $BuildDirectory is '$buildType', not Release." }

# kanon_bridge.cc includes the headers and generated tables next to it.
Get-ChildItem -LiteralPath $source -File | Copy-Item -Destination $destination
& $cmake --build $BuildDirectory --target kanon_bridge --parallel $Parallel
if ($LASTEXITCODE -ne 0) { throw "Native bridge build failed: $LASTEXITCODE" }
Copy-Item -LiteralPath $builtLibrary -Destination $appLibrary
# The HAP build does not notice a replaced library and can package the old
# one; remove its outputs so the next build packages this library.
$hapBuild = Join-Path $repoRoot 'entry/build'
if (Test-Path -LiteralPath $hapBuild) { Remove-Item -LiteralPath $hapBuild -Recurse -Force }
Write-Output "Native bridge built ($buildType) and copied into entry/libs/arm64-v8a. Removed entry/build so the next HAP build packages it."
