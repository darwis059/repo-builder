# Run from the checkout root, with BUILD_OUTPUT set to the artifact directory.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-CheckedCommand {
    param([string]$Command, [string[]]$Arguments)

    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command exited with code $LASTEXITCODE."
    }
}

if (-not $env:BUILD_OUTPUT) {
    throw 'Set BUILD_OUTPUT to the destination directory.'
}
if (-not (Test-Path -LiteralPath ./Cargo.toml -PathType Leaf)) {
    throw 'Run this script from the nu_plugin_web checkout root.'
}

$target = 'x86_64-pc-windows-msvc'
$toolchain = "stable-$target"
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$msvc = $null
if (Test-Path -LiteralPath $vswhere) {
    $msvc = Invoke-CheckedCommand $vswhere @(
        '-latest', '-products', '*', '-requires',
        'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', '-property', 'installationPath'
    )
}
if (-not $msvc) {
    Invoke-CheckedCommand choco.exe @(
        'install', 'visualstudio2022buildtools', 'visualstudio2022-workload-vctools',
        '--yes', '--no-progress', '--package-parameters', '--includeRecommended'
    )
}

if (-not (Get-Command rustup.exe -ErrorAction SilentlyContinue)) {
    $installer = Join-Path ([IO.Path]::GetTempPath()) ("rustup-init-{0}.exe" -f [guid]::NewGuid())
    try {
        Invoke-WebRequest -UseBasicParsing -Uri "https://static.rust-lang.org/rustup/dist/$target/rustup-init.exe" -OutFile $installer
        Invoke-CheckedCommand $installer @('-y', '--default-host', $target, '--default-toolchain', 'none', '--no-modify-path')
    }
    finally {
        if (Test-Path -LiteralPath $installer) {
            Remove-Item -LiteralPath $installer
        }
    }
    $cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
    $env:PATH = "$(Join-Path $cargoHome 'bin');$env:PATH"
}

Invoke-CheckedCommand rustup.exe @('toolchain', 'install', $toolchain, '--profile', 'minimal')
Invoke-CheckedCommand cargo.exe @("+$toolchain", 'fetch', '--locked', '--target', $target)
$installRoot = './target/windows-install'
Invoke-CheckedCommand cargo.exe @(
    "+$toolchain", 'install', '--path', '.', '--locked', '--target', $target,
    '--target-dir', './target', '--root', $installRoot, '--force'
)
Invoke-CheckedCommand cargo.exe @("+$toolchain", 'test', '--locked', '--release', '--target', $target, '--target-dir', './target')

$binary = Join-Path $installRoot 'bin/nu_plugin_web.exe'
Invoke-CheckedCommand $binary @('--help')

New-Item -ItemType Directory -Path $env:BUILD_OUTPUT -Force | Out-Null
Copy-Item -LiteralPath $binary -Destination (Join-Path $env:BUILD_OUTPUT 'nu_plugin_web.exe') -Force
