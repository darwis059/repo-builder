# Windows x64 build

From the checkout root, run this entry's `build.ps1` with `BUILD_OUTPUT` set to the artifact directory and `CARGO_TARGET_DIR` set to the batch's shared Cargo target directory. The trial used Rust stable (1.100.1), `x86_64-pc-windows-msvc`, and the workspace's release profile.

- Pinned the workspace's `nu-plugin` and `nu-protocol` dependencies to `=0.118.0` and updated the lockfile with `cargo +stable update -p nu-plugin -p nu-protocol`. The plugin inherits the workspace pins. Updated the plugin's release description and README.
- Downloaded Npcap SDK 1.17 and added its x64 import-library directory to `LIB` during the build. The SDK stays in the entry's work directory. The backend requires a separately installed Npcap runtime in WinPcap-compatible mode. [Npcap](https://npcap.com/#download) · [libpnet Windows instructions](https://github.com/libpnet/libpnet#windows)
- Used the README's workspace release build with `cargo +stable-x86_64-pc-windows-msvc build --workspace --release --locked --target x86_64-pc-windows-msvc`.
- Checked the plugin with `cargo +stable-x86_64-pc-windows-msvc test -p nu-plugin-ipscan --release --locked --target x86_64-pc-windows-msvc` and `nu_plugin_ipscan.exe --help`.
- The output contains `nu_plugin_ipscan.exe` and its sibling backend `ipscan.exe`.

## Trial results

- `BUILD_OUTPUT` was set to this entry's `trial-output` directory. The workspace release build succeeded, the plugin's six unit tests passed, and both executables were copied.
- With `NUSHELL_EXE` reporting 0.118.0, ran `plugin add --plugin-config <temporary-registry> <trial-output>/nu_plugin_ipscan.exe`, then `plugin use --plugin-config <temporary-registry> ipscan`. Confirmed that the `ipscan` command was available and removed the registry.
- `dumpbin /dependents ipscan.exe` confirmed the `packet.dll` import. The runner had no Npcap driver or runtime installed. A live ARP scan was outside the trial.
- The dependency audit found 12 Nushell release crates at 0.118.0. Staged both changed manifests, `Cargo.lock`, and the plugin README and source header. `git diff --cached --check` passed.
