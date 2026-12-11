# Run from the source checkout root with BUILD_OUTPUT set.
[CmdletBinding()]
param(
    [string] $SourceRoot = '.'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-Checked {
    param([string] $Executable, [string[]] $Arguments)

    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable exited with code $LASTEXITCODE."
    }
}

if ([string]::IsNullOrWhiteSpace($env:BUILD_OUTPUT)) {
    throw 'Set BUILD_OUTPUT to the directory for the packaged plugin.'
}
$outputDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($env:BUILD_OUTPUT)
$target = 'x86_64-pc-windows-msvc'
$originalPath = $env:Path

Push-Location -LiteralPath $SourceRoot
try {
    $toolchainConfig = Get-Content -Raw -LiteralPath 'rust-toolchain.toml'
    if ($toolchainConfig -notmatch '(?m)^\s*channel\s*=\s*"([^"]+)"') {
        throw 'Could not read the pinned Rust channel from rust-toolchain.toml.'
    }
    $toolchain = "$($Matches[1])-$target"

    $installerDirectory = Join-Path ([IO.Path]::GetTempPath()) ("nu-plugin-diff-" + [guid]::NewGuid())
    try {
        $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
        $visualStudio = $null
        if (Test-Path -LiteralPath $vswhere) {
            $visualStudio = Invoke-Checked $vswhere @(
                '-latest', '-products', '*', '-requires',
                'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
                '-property', 'installationPath'
            )
        }
        if (-not $visualStudio) {
            New-Item -ItemType Directory -Path $installerDirectory -Force | Out-Null
            $installer = Join-Path $installerDirectory 'vs_buildtools.exe'
            Invoke-WebRequest -UseBasicParsing -Uri 'https://aka.ms/vs/17/release/vs_buildtools.exe' -OutFile $installer
            $process = Start-Process -FilePath $installer -ArgumentList @(
                '--quiet', '--wait', '--norestart',
                '--add', 'Microsoft.VisualStudio.Workload.VCTools', '--includeRecommended'
            ) -WindowStyle Hidden -Wait -PassThru
            if ($process.ExitCode -eq 3010) {
                Write-Host 'Visual Studio Build Tools installed and requested a restart. Continuing with build verification.'
            } elseif ($process.ExitCode -ne 0) {
                throw "Visual Studio Build Tools installer exited with code $($process.ExitCode)."
            }
        }

        $cargoHome = $env:CARGO_HOME
        if (-not $cargoHome) {
            $cargoHome = Join-Path $env:USERPROFILE '.cargo'
        }
        $env:Path = "$(Join-Path $cargoHome 'bin');$originalPath"
        if (-not (Get-Command rustup.exe -CommandType Application -ErrorAction SilentlyContinue)) {
            New-Item -ItemType Directory -Path $installerDirectory -Force | Out-Null
            $installer = Join-Path $installerDirectory 'rustup-init.exe'
            Invoke-WebRequest -UseBasicParsing -Uri "https://static.rust-lang.org/rustup/dist/$target/rustup-init.exe" -OutFile $installer
            Invoke-Checked $installer @('-y', '--profile', 'minimal', '--default-host', $target, '--default-toolchain', 'none', '--no-modify-path')
        }
    } finally {
        foreach ($installerName in 'vs_buildtools.exe', 'rustup-init.exe') {
            $installer = Join-Path $installerDirectory $installerName
            if (Test-Path -LiteralPath $installer) {
                [IO.File]::Delete($installer)
            }
        }
        if (Test-Path -LiteralPath $installerDirectory) {
            [IO.Directory]::Delete($installerDirectory)
        }
    }

    Invoke-Checked 'rustup.exe' @('toolchain', 'install', $toolchain, '--profile', 'minimal', '--no-self-update')
    $cargo = @('run', $toolchain, 'cargo')
    $buildOptions = @('--release', '--locked', '--target', $target, '--target-dir', 'target')
    Invoke-Checked 'rustup.exe' ($cargo + @('build') + $buildOptions)
    Invoke-Checked 'rustup.exe' ($cargo + @('test') + $buildOptions)

    $binary = Join-Path "target/$target/release" 'nu_plugin_diff.exe'
    $binaryPath = (Get-Item -LiteralPath $binary).FullName
    $helpText = Invoke-Checked $binaryPath @('--help')
    if (($helpText -join "`n") -notmatch 'diff open') {
        throw 'Plugin help did not list the diff open command.'
    }

    New-Item -ItemType Directory -Force -Path $outputDirectory | Out-Null
    $packagedBinary = Join-Path $outputDirectory 'nu_plugin_diff.exe'
    Copy-Item -LiteralPath $binaryPath -Destination $packagedBinary -Force
    if ((Get-FileHash -LiteralPath $binaryPath).Hash -ne (Get-FileHash -LiteralPath $packagedBinary).Hash) {
        throw 'Packaged plugin hash differs from the verified release binary.'
    }
    Write-Host "Packaged $packagedBinary"
} finally {
    $env:Path = $originalPath
    Pop-Location
}

