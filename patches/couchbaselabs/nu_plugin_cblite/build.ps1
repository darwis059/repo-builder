[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Invoke-BuildCommand {
    param([string] $Program, [string[]] $Arguments)

    Write-Host "> $Program $($Arguments -join ' ')"
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Program exited with code $LASTEXITCODE."
    }
}

function Find-Tool {
    param([string] $Name, [string[]] $Locations)

    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    foreach ($location in $Locations) {
        if (Test-Path -LiteralPath $location -PathType Leaf) { return $location }
    }
}

if ([string]::IsNullOrWhiteSpace($env:BUILD_OUTPUT)) {
    throw 'Set BUILD_OUTPUT to the deliverable directory.'
}
$outputDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($env:BUILD_OUTPUT)
$target = 'x86_64-pc-windows-gnu'
$previousPath = $env:Path
$previousMingw = $env:MINGW64_DIR
$previousLibclang = $env:LIBCLANG_PATH
$previousGitFetch = $env:CARGO_NET_GIT_FETCH_WITH_CLI
$previousLinker = $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER

if (!(Test-Path -LiteralPath 'Cargo.toml' -PathType Leaf)) {
    throw 'Run build.ps1 from the source checkout root.'
}
Push-Location .
try {
    $rustup = Find-Tool rustup.exe @("$env:USERPROFILE/.cargo/bin/rustup.exe")
    if (!$rustup) {
        $installer = Join-Path $env:TEMP 'rustup-init-x86_64-pc-windows-gnu.exe'
        Invoke-WebRequest 'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-gnu/rustup-init.exe' -OutFile $installer
        Invoke-BuildCommand $installer @('-y', '--profile', 'minimal', '--default-toolchain', "stable-$target")
        $rustup = Find-Tool rustup.exe @("$env:USERPROFILE/.cargo/bin/rustup.exe")
    }
    $installedToolchains = Invoke-BuildCommand $rustup @('toolchain', 'list', '--quiet')
    if ("stable-$target" -notin $installedToolchains) {
        Invoke-BuildCommand $rustup @('toolchain', 'install', "stable-$target", '--profile', 'minimal')
    }
    $gccLocations = @('C:/mingw64/bin/gcc.exe', 'C:/msys64/mingw64/bin/gcc.exe', "$env:ProgramData/chocolatey/lib/mingw/tools/install/mingw64/bin/gcc.exe")
    $gcc = Find-Tool gcc.exe $gccLocations
    if (!$gcc) {
        Invoke-BuildCommand choco.exe @('install', 'mingw', '-y', '--no-progress')
        $gcc = Find-Tool gcc.exe $gccLocations
    }
    if (!$gcc) { throw 'MinGW GCC was not found.' }
    $machine = & $gcc -dumpmachine
    if ($LASTEXITCODE -ne 0 -or $machine -ne 'x86_64-w64-mingw32') {
        throw "Expected x86_64 MinGW GCC. Found $machine."
    }
    $gccDirectory = Split-Path -Parent $gcc
    $gccRoot = Split-Path -Parent $gccDirectory
    $mingwHeaders = Join-Path $gccRoot $machine
    if (!(Test-Path -LiteralPath (Join-Path $mingwHeaders 'include/windows.h'))) {
        $mingwHeaders = $gccRoot
    }
    if (!(Test-Path -LiteralPath (Join-Path $mingwHeaders 'include/windows.h'))) {
        throw "MinGW headers were not found under $gccRoot."
    }
    $env:MINGW64_DIR = $mingwHeaders

    if (!$env:LIBCLANG_PATH) {
        $clangDirectory = Join-Path $env:ProgramFiles 'LLVM/bin'
        if (!(Test-Path -LiteralPath (Join-Path $clangDirectory 'libclang.dll'))) {
            Invoke-BuildCommand choco.exe @('install', 'llvm', '-y', '--no-progress')
        }
        $env:LIBCLANG_PATH = $clangDirectory
    }
    # The vendor's cblite.dll imports the x64 Visual C++ runtime.
    $vcRuntime = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
    $missingRuntime = $vcRuntime | Where-Object {
        !(Test-Path -LiteralPath (Join-Path "$env:SystemRoot/System32" $_) -PathType Leaf)
    }
    if ($missingRuntime) {
        Invoke-BuildCommand choco.exe @('install', 'vcredist140', '-y', '--no-progress')
    }

    $env:Path = "$gccDirectory;$env:Path"
    $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER = $gcc

    $env:CARGO_NET_GIT_FETCH_WITH_CLI = 'true'
    $cargo = @('run', "stable-$target", 'cargo')
    $release = @('--locked', '--release', '--target', $target, '--target-dir', 'target')
    # Get the native DLL from the build-script output for the dependency Cargo actually used.
    $bindingOutput = Invoke-BuildCommand $rustup ($cargo + @('build', '--message-format=json-render-diagnostics') + $release) |
        ForEach-Object {
            $message = ConvertFrom-Json -InputObject $_
            if ($message.reason -eq 'build-script-executed' -and $message.package_id -match '#couchbase_lite@') {
                $message.out_dir
            }
        }
    if (@($bindingOutput).Count -ne 1) {
        throw 'Expected one Couchbase Lite binding build output from Cargo.'
    }
    $releaseDirectory = (Resolve-Path "target/$target/release").Path
    Copy-Item -LiteralPath (Join-Path $bindingOutput 'cblite.dll') -Destination $releaseDirectory -Force
    $deliverables = @('nu_plugin_cbl.exe', 'cblite.dll')
    foreach ($name in $deliverables) {
        if (!(Test-Path -LiteralPath (Join-Path $releaseDirectory $name) -PathType Leaf)) {
            throw "Missing build deliverable $name."
        }
    }
    $env:Path = "$releaseDirectory;$env:Path"
    Invoke-BuildCommand $rustup ($cargo + @('test') + $release)

    # Run the plugin with its DLL beside it, without the build toolchain on PATH.
    $env:Path = "$env:SystemRoot/System32;$env:SystemRoot"

    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
    foreach ($name in $deliverables) {
        Copy-Item -LiteralPath (Join-Path $releaseDirectory $name) -Destination $outputDirectory -Force
    }
    $helpOutput = Invoke-BuildCommand (Join-Path $outputDirectory 'nu_plugin_cbl.exe') @('--help')
    if ($helpOutput -notcontains 'Command: cbl doc get') {
        throw 'Packaged plugin help did not list the cbl doc get command.'
    }
    Write-Host 'Packaged plugin loaded and listed the cbl doc get command.'
}
finally {
    $env:Path = $previousPath
    $env:MINGW64_DIR = $previousMingw
    $env:LIBCLANG_PATH = $previousLibclang
    $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER = $previousLinker
    $env:CARGO_NET_GIT_FETCH_WITH_CLI = $previousGitFetch
    Pop-Location
}
