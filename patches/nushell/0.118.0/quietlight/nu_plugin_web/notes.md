# Windows x64 build

From the checkout root, run this entry's `build.ps1` with `BUILD_OUTPUT` set to the artifact directory and `CARGO_TARGET_DIR` set to the batch's shared Cargo target directory. The trial used Rust stable (1.100.1), `x86_64-pc-windows-msvc`, and the repository's release profile with stripping enabled.

- Pinned `nu-plugin` and `nu-protocol` to `=0.118.0` and updated the lockfile with `cargo +stable update -p nu-plugin -p nu-protocol`.
- Used the README's local-install recipe with `cargo +stable-x86_64-pc-windows-msvc install --path . --locked --target x86_64-pc-windows-msvc --root <temporary-directory>`. Removed the temporary Cargo install after copying `nu_plugin_web.exe` to the output.
- Checked the plugin with `cargo +stable-x86_64-pc-windows-msvc test --release --locked --target x86_64-pc-windows-msvc` and `nu_plugin_web.exe --help`.

## Trial results

- `BUILD_OUTPUT` was set to this entry's `trial-output` directory. The script exited successfully, and all six unit tests passed.
- With `NUSHELL_EXE` reporting 0.118.0, ran `plugin add --plugin-config <temporary-registry> <trial-output>/nu_plugin_web.exe`, then `plugin use --plugin-config <temporary-registry> web`. Confirmed that the `web` command was available and removed the registry.
- Cargo warned about yanked non-Nushell packages in the lockfile (`pin-project-lite`, `serde`, `serde_core`, and `serde_derive`). The locked install and checks succeeded.
- The dependency audit found 12 Nushell release crates at 0.118.0. Staged `Cargo.toml` and `Cargo.lock`. `git diff --cached --check` passed.
