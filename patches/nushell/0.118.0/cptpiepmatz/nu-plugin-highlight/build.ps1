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
New-Item -ItemType Directory -Path $env:BUILD_OUTPUT -Force | Out-Null
# Install the checkout using the README's Cargo install workflow.
Invoke-CheckedCommand git.exe @('submodule', 'update', '--init', '--', 'syntaxes/nushell')
$installRoot = Join-Path ([IO.Path]::GetTempPath()) ("nu-plugin-highlight-" + [guid]::NewGuid())
try {
    Invoke-CheckedCommand cargo.exe @($toolchain, 'install', '--path', '.', '--locked', '--target', $target, '--root', $installRoot)
    Invoke-CheckedCommand cargo.exe @($toolchain, 'test', '--locked', '--release', '--target', $target)
    $binary = Join-Path $installRoot 'bin/nu_plugin_highlight.exe'
    Invoke-CheckedCommand $binary @('--help')
    Copy-Item -LiteralPath $binary -Destination $env:BUILD_OUTPUT -Force
}
finally {
    # Remove only the files Cargo creates for this single-package install.
    foreach ($file in 'bin/nu_plugin_highlight.exe', '.crates.toml', '.crates2.json', 'bin', '.') {
        $path = Join-Path $installRoot $file
        if (Test-Path -LiteralPath $path) {
            Remove-Item -LiteralPath $path -Force
        }
    }
}
