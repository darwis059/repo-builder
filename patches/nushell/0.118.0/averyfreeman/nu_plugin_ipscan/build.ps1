Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-CheckedCommand {
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command exited with code $LASTEXITCODE."
    }
}

if (-not $env:BUILD_OUTPUT -or -not $env:CARGO_TARGET_DIR) {
    throw 'Set BUILD_OUTPUT and CARGO_TARGET_DIR.'
}

$target = 'x86_64-pc-windows-msvc'
$toolchain = "+stable-$target"
$sdk = Join-Path $PSScriptRoot 'npcap-sdk-1.17'
$packetLib = Join-Path $sdk 'Lib/x64/Packet.lib'
if (-not (Test-Path -LiteralPath $packetLib -PathType Leaf)) {
    $archive = Join-Path $PSScriptRoot 'npcap-sdk-1.17.zip'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://npcap.com/dist/npcap-sdk-1.17.zip' -OutFile $archive
    Expand-Archive -LiteralPath $archive -DestinationPath $sdk -Force
}
if (-not (Test-Path -LiteralPath $packetLib -PathType Leaf)) {
    throw "Missing x64 Npcap import library at $packetLib."
}

$oldLib = $env:LIB
try {
    $env:LIB = "$(Split-Path -Parent $packetLib);$oldLib"
    Invoke-CheckedCommand cargo.exe @($toolchain, 'build', '--workspace', '--release', '--locked', '--target', $target)
    # These tests do not load the backend or require a packet capture driver.
    Invoke-CheckedCommand cargo.exe @($toolchain, 'test', '-p', 'nu-plugin-ipscan', '--release', '--locked', '--target', $target)
}
finally {
    $env:LIB = $oldLib
}

$release = Join-Path $env:CARGO_TARGET_DIR "$target/release"
$plugin = Join-Path $release 'nu_plugin_ipscan.exe'
Invoke-CheckedCommand $plugin @('--help')
New-Item -ItemType Directory -Path $env:BUILD_OUTPUT -Force | Out-Null
Copy-Item -LiteralPath $plugin, (Join-Path $release 'ipscan.exe') -Destination $env:BUILD_OUTPUT -Force
