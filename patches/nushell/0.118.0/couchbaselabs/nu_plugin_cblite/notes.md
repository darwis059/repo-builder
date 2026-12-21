# Windows x64 build for Nushell 0.118.0

Source commit `1bdd0f9124d4da5f2df28fba0b29a806750437dd`. The recipe uses the README's default release feature set and its documented Windows GNU target, `x86_64-pc-windows-gnu`. The Cargo workspace starts at the checkout root. The OpenAPI macro is a workspace member.

From the checkout root, set `BUILD_OUTPUT` to a separate destination and run the work directory's `build.ps1`. The batch supplies `CARGO_TARGET_DIR`, `NU_VERSION`, and `NUSHELL_EXE`.

## Dependency update

- Pinned `nu-plugin`, `nu-protocol`, and `nu-json` to `=0.118.0` and ran `cargo update -p nu-plugin -p nu-protocol -p nu-json`.
- Parsed both manifests and confirmed the three exact pins account for all dependencies named in the batch crate list. Checked all 13 Nushell release crates in the lockfile, including `nu-glob` and `nu-path`, at `0.118.0`.
- Updated the repository's integration CI Nushell version to match the locked plugin crates.

## Build and checks

```powershell
rustup run stable-x86_64-pc-windows-gnu cargo build --message-format=json-render-diagnostics --locked --release --target x86_64-pc-windows-gnu --target-dir $env:CARGO_TARGET_DIR
rustup run stable-x86_64-pc-windows-gnu cargo test --locked --release --target x86_64-pc-windows-gnu --target-dir $env:CARGO_TARGET_DIR
rustup run stable-x86_64-pc-windows-gnu cargo fmt --all -- --check
```

The script locates or installs Rust, rustfmt, MinGW GCC, LLVM/libclang, and the Visual C++ x64 runtime. The trial uses Rust 1.100.1. The Couchbase binding needs `MINGW64_DIR` to point to the directory containing `include/windows.h`. Cargo's build-script messages identify the binding output that supplies the matching `cblite.dll`. The DLL belongs beside the executable on Windows.

The trial uses `trial-nu-0.118.0` under the work directory. With only Windows system directories on PATH, the script checks the packaged executable's help and registers it with `plugin add --plugin-config` in a temporary registry. A second Nushell process reads that registry and checks the `cbl doc get` command. The script deletes the registry afterward.

The first build waited for lockfile resolution to release the Cargo cache lock. A registration probe with the bundled inc plugin showed that Nushell 0.118.0 with `-n` requires an explicit `--plugin-config` on `plugin use` as well as on `plugin add`. The recipe passes the same temporary registry to both commands.

The first locked release linked. The test build then failed because Nushell 0.118.0 changed `Value::date` to accept `nu_protocol::DateTime`. Updated the Fleece round-trip test fixture to parse the same RFC 3339 timestamp with `nu_protocol::DateTime::parse_rfc3339` and restarted the recipe.

## Verification

The final run with `BUILD_OUTPUT` set to `trial-nu-0.118.0` exited successfully. Formatting passed, the locked release build succeeded, and all 56 Rust unit tests passed. Nushell 0.118.0 registered the packaged executable with `plugin add --plugin-config`, loaded it through the temporary registry, and displayed help for `cbl doc get`. The executable's standalone help check also passed. See `trial-retry.log` for the full run.

Both files were verified as x86-64 Windows PE images.

| File | Bytes | SHA-256 |
| --- | ---: | --- |
| `nu_plugin_cbl.exe` | 52,173,175 | `04DCF3022B44CFEA5C0CA0FFD7C7606CA75984674D89978D2D95EA7E2B2FB8A6` |
| `cblite.dll` | 5,344,768 | `8D8782D8BF509112820D58124585A51064D334E7CA42BA2ACB63BED3DF0D9BE5` |

The Cargo manifest, lockfile, date fixture, and integration CI version are staged. `git diff --cached --check` passed. Build products and trial files are outside the source checkout.
