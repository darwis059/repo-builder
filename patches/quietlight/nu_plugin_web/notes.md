# Windows build

- Source commit: `98ac9b2fba263a60218196fb35074fc85f8ee816`.
- The optional instructions requested the documented Nushell plugin build and binary upload. The patch file contained only a blank line. No previous notes or staged patch were present.
- The trial targets `x86_64-pc-windows-msvc` with Rust stable (rustc 1.100.1 on this runner). Visual Studio C++ tools and rustup were already installed, so the bootstrap branches were not exercised.

From the source checkout root:

```powershell
$env:BUILD_OUTPUT = Join-Path (Resolve-Path ../work) 'trial-output'
& ../work/build.ps1
```

The script sets up the Rust toolchain, fetches the locked dependencies, and uses the README's `cargo install --path . --locked` command with an explicit Windows target and a local install root:

```powershell
rustup toolchain install stable-x86_64-pc-windows-msvc --profile minimal
cargo +stable-x86_64-pc-windows-msvc fetch --locked --target x86_64-pc-windows-msvc
cargo +stable-x86_64-pc-windows-msvc install --path . --locked --target x86_64-pc-windows-msvc --target-dir ./target --root ./target/windows-install --force
cargo +stable-x86_64-pc-windows-msvc test --locked --release --target x86_64-pc-windows-msvc --target-dir ./target
& ./target/windows-install/bin/nu_plugin_web.exe --help
```

Only `nu_plugin_web.exe` is copied to `BUILD_OUTPUT`. The parent workflow runs the script on a clean worktree and uploads that output as the `windows-build` artifact.

## Trial results

Both runs of the script succeeded. All six unit tests passed, and the executable ran with `--help`, reporting the MessagePack encoder and listing `web`, `web search`, and `web extract`.

Cargo warned that the locked versions of `pin-project-lite`, `serde`, `serde_core`, and `serde_derive` were yanked. The locked install succeeded. Cargo also printed its standard PATH reminder for the local install root. The script invokes the executable by path. No build errors or source fixes were needed.

`Get-ChildItem -LiteralPath $env:BUILD_OUTPUT -Force` confirmed that the trial directory contained only `nu_plugin_web.exe` (13,443,072 bytes). `Get-FileHash` returned the same SHA-256 on both runs:

```text
046886C1DD02A89BD9FD784A20129B951E228FA563216BF36C64A0C06F6838A0
```

`git diff --cached --check`, `git diff --check`, and `git status --short --untracked-files=all` produced no output. There were no source changes to stage.
