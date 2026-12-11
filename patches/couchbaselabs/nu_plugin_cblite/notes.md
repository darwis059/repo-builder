# Windows build

Source commit: f0aaf11fa81a761c63bb02b9b3b4435ecb4f23b2

The optional instructions requested the documented Nushell plugin build and an executable artifact. The patch file was empty and there were no previous notes. The recipe uses the README's default release feature set and the documented x86_64 Windows GNU target.

Run from the checkout root:

```powershell
$env:BUILD_OUTPUT = '../work/trial'
& ../work/build.ps1
```

The recipe detects or installs Rust, MinGW GCC, LLVM/libclang, and the Visual C++ runtime on a Windows runner. It invokes Cargo through the GNU host toolchain:

```powershell
rustup run stable-x86_64-pc-windows-gnu cargo build --message-format=json-render-diagnostics --locked --release --target x86_64-pc-windows-gnu --target-dir target
rustup run stable-x86_64-pc-windows-gnu cargo test --locked --release --target x86_64-pc-windows-gnu --target-dir target
```

## Diagnosis

- The first script run found both MinGW and Strawberry Perl copies of GCC and tried to invoke both paths as one command. The recipe now selects one application and validates its target.
- A preliminary `cargo fetch --locked --target x86_64-pc-windows-gnu` stalled fetching the Git dependencies and held Cargo's cache lock. Stopped that fetch and the waiting build, then reran with `CARGO_NET_GIT_FETCH_WITH_CLI=true`. Cargo proceeded to download and compile the locked dependencies.
- The first compilation failed with a `MINGW64_DIR: NotPresent` panic. The pinned Couchbase binding's build script requires `MINGW64_DIR` to point to a directory containing `include/windows.h`. The runner's MinGW headers live under its x86_64 target subdirectory. The recipe checks both supported layouts.
- The Couchbase DLL imports the Microsoft Visual C++ x64 runtime. The recipe checks for it on the runner. End users need the runtime installed and must keep `cblite.dll` beside `nu_plugin_cbl.exe`.

- The plugin build script warned that it could not find the native DLL while Cargo was building dependencies concurrently. The packaging recipe now reads the binding's exact output directory from Cargo's completed build and stages that DLL beside the executable.
- The first help assertion expected a bare `cbl` command. The packaged plugin exposes subcommands, so the corrected smoke check looks for `cbl doc get`.

## Verification

The final script run exited successfully with `BUILD_OUTPUT=../work/trial`. The locked GNU release build succeeded, all 56 Rust unit tests passed, and the packaged executable launched with only Windows system directories on PATH and listed `cbl doc get`.

The trial directory contained exactly these files:

| File | Bytes | SHA-256 |
| --- | ---: | --- |
| nu_plugin_cbl.exe | 50785615 | 11BF3D31D8B5908E5A15A5696508C1FB53CB7F10EAD3DCC1BD5806E9AB3F4CE2 |
| cblite.dll | 5344768 | 8D8782D8BF509112820D58124585A51064D334E7CA42BA2ACB63BED3DF0D9BE5 |

`git status --short` was empty and `git diff --cached --check` passed. All build fixes were in the packaging recipe, so the empty source patch required no staging. The enclosing workflow uploads the deliverables from its own BUILD_OUTPUT after replaying the recipe in a fresh worktree.
