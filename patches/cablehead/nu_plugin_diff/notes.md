# Windows build

Built commit `d3855303f894490433536519dc6ad0decd6c8bd7` for `x86_64-pc-windows-msvc`. The optional instructions requested the documented Nushell plugin build and binary upload. The patch file contained only a blank line, and there were no previous notes or staged source changes.

## Commands

From the source checkout root:

```powershell
$env:BUILD_OUTPUT = Join-Path (Resolve-Path ../work) 'trial-output'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ../work/build.ps1
```

The script uses the Rust version pinned in `rust-toolchain.toml` and runs the README's release build with the checked-in lockfile:

```powershell
rustup toolchain install 1.97.1-x86_64-pc-windows-msvc --profile minimal --no-self-update
rustup run 1.97.1-x86_64-pc-windows-msvc cargo build --release --locked --target x86_64-pc-windows-msvc --target-dir target
rustup run 1.97.1-x86_64-pc-windows-msvc cargo test --release --locked --target x86_64-pc-windows-msvc --target-dir target
& ./target/x86_64-pc-windows-msvc/release/nu_plugin_diff.exe --help
```

The script checks that help lists `diff open` and compares SHA-256 hashes before and after copying the executable. The parent workflow runs the script from a clean worktree and uploads its output as the `windows-build` artifact.

## Trial results

Windows PowerShell initially failed to evaluate `$PSScriptRoot` in the parameter default, so the build stopped before Cargo ran. The retry resolved the script location in the body. The final script defaults to the caller's checkout directory, matching the parent workflow's clean-worktree invocation.

Visual Studio C++ tools and rustup were already installed on this runner. The script selected the pinned Rust 1.97.1 toolchain and Cargo downloaded the locked crates. The Visual Studio and rustup installer branches were unexercised.

The corrected Windows PowerShell run and the final PowerShell 7 run both succeeded. The final run used `$PSNativeCommandUseErrorActionPreference = $true` and invoked `& ../work/build.ps1` from the checkout root.

Cargo reported 16 passing release tests. Executing the packaged file with `--help` reported the MessagePack encoder and listed `diff open`. A directory listing confirmed that the trial output contained only `nu_plugin_diff.exe` (13,361,152 bytes).

SHA-256

    94B68ABCF363809824BDC4829A7FCB306E5D6888F0B0D26335C91AFF7C0870F3

`git diff --cached --check`, `git diff --check`, and `git status --short --untracked-files=all` returned no output. There were no source changes to stage.
