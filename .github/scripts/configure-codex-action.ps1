param([Parameter(Mandatory)][string]$Definition)

$ErrorActionPreference = 'Stop'
$action = Get-Content -Raw -LiteralPath $Definition

# This action revision reads proxy info for every prompt, even with auth.json.
$condition = [regex]'(?m)(^      id: read_server_info\r?\n      if: )[^\r\n]+'
if ($condition.Matches($action).Count -ne 1) {
  throw 'Review the pinned Codex Action proxy check before changing revisions.'
}
$action = $condition.Replace($action, '$1false', 1)

# Node spawn('codex') on Windows needs the executable, not npm's cmd shim.
$launch = [regex]'(?m)^    - name: Run codex exec\r?$'
if ($launch.Matches($action).Count -ne 1) {
  throw 'Review the pinned Codex Action CLI launcher before changing revisions.'
}
$nativePathStep = @'
    - name: Add native Codex CLI to PATH
      shell: pwsh
      run: |
        $PSNativeCommandUseErrorActionPreference = $true
        $package = Join-Path (npm.cmd root -g) '@openai/codex'
        $manifest = node -p "require.resolve('@openai/codex-win32-x64/package.json', { paths: [process.argv[1]] })" $package
        $bin = Join-Path (Split-Path -Parent $manifest) 'vendor/x86_64-pc-windows-msvc/bin'
        if (-not (Test-Path -LiteralPath (Join-Path $bin codex.exe) -PathType Leaf)) {
          throw 'The Codex package did not install its native Windows executable.'
        }
        $bin >> $env:GITHUB_PATH
'@
$action.Insert($launch.Match($action).Index, $nativePathStep + [Environment]::NewLine) |
  Set-Content -LiteralPath $Definition -Encoding utf8 -NoNewline
