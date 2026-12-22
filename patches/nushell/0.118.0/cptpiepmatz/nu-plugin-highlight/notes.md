# Windows x64 build

From the checkout root, run this entry's `build.ps1` with `BUILD_OUTPUT` set to the artifact directory and `CARGO_TARGET_DIR` set to the batch's shared Cargo target directory. The trial used Rust stable (1.100.1), `x86_64-pc-windows-msvc`, and the default release profile.

- Pinned `nu-plugin`, `nu-protocol`, and `nu-path` to `=0.118.0` and updated the lockfile with `cargo +stable update -p nu-plugin -p nu-protocol -p nu-path`. Updated the package's version suffix from `+0.117.0` to `+0.118.0` to follow the README's version convention.
- Initialized the pinned Nushell syntax submodule with `git submodule update --init -- syntaxes/nushell`. The build embeds the syntax assets in the executable.
- Adapted the README's Cargo install recipe to the checkout with `cargo +stable-x86_64-pc-windows-msvc install --path . --locked --target x86_64-pc-windows-msvc --root <temporary-directory>`. Removed the temporary Cargo install after copying `nu_plugin_highlight.exe` to the output.
- Checked the plugin with `cargo +stable-x86_64-pc-windows-msvc test --release --locked --target x86_64-pc-windows-msvc` and `nu_plugin_highlight.exe --help`.

## Trial results

- The final Cargo install script exited successfully with `BUILD_OUTPUT` set to this entry's `trial-final` directory. The release test harness ran successfully and reported zero tests.
- With `NUSHELL_EXE` reporting 0.118.0, ran `plugin add --plugin-config <temporary-registry> <trial-final>/nu_plugin_highlight.exe`, then `plugin use --plugin-config <temporary-registry> highlight`. Ran `"let answer = 42" | highlight nu` and verified that it added ANSI styling while preserving the source text. Removed the registry.
- Cargo warned about yanked non-Nushell packages in the lockfile (`pin-project-lite`, `serde`, `serde_core`, and `serde_derive`). The locked install and checks succeeded.
- The dependency audit found 12 Nushell release crates at 0.118.0. Staged `Cargo.toml` and `Cargo.lock`. `git diff --cached --check` passed.
