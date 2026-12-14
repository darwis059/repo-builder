# Windows repository builder

Only the repository owner can run or rerun the workflow. Open **Actions → Build a Windows repository → Run workflow** on the default branch. Use a trusted public GitHub repository. The Windows Codex action runs with full access to its runner, including the restored Codex session.

| Input | Use |
| --- | --- |
| `repository` | GitHub repository in `owner/repo` format |
| `ref` | Optional branch, tag, or commit. The default is the upstream default branch. |
| `runtime` | `auto` lets Codex choose from the repository. `rust` has Rustup select and prepare the checkout's toolchain before Codex starts. The default is `auto`. |
| `build_instructions` | Optional build commands, test requirements, or packaging instructions. Codex otherwise follows the project's documentation. |
| `custom_patch` | Optional description of the source changes you want. Leave it blank on later builds to reuse the saved changes. |
| `reuse_saved` | Apply the latest saved patch and reuse its build script. Enabled by default. A patch conflict stops the run so you can choose a compatible ref or start over with this option disabled. |
| `save_reference` | Update the saved patch, build script, notes, and upstream commit after a verified build. Enabled by default. Disable it for a one-off build. |

Wait for a run to finish before dispatching the next one. GitHub snapshots repository secrets when it queues a run, so a run queued during another build can receive the older Codex session.

Codex builds, diagnoses errors, and stages the fixes. The workflow then applies the staged changes to a fresh checkout of the same commit and runs the build script again. Download the verified deliverables from the `windows-build` artifact. The `build-reference` artifact contains the patch, script, notes, and source commit. Successful runs also commit those files under `patches/<owner>/<repo>/` when `save_reference` is enabled. Git history preserves earlier references.

Rust builds cache Cargo's downloaded dependencies across runs. In `auto` mode, the cache is enabled when the checkout contains a `Cargo.toml`.

The workflow restores the `CODEX_AUTH_JSON` repository secret into `CODEX_HOME/auth.json`. If Codex refreshes the file, a separate job runs `gh secret set` to update the secret. That job uses the `CODEX_AUTH_WRITE_TOKEN` repository secret, a fine-grained GitHub token with **Secrets: Read and write** access to this repository.

The workflow checks out a pinned revision of `openai/codex-action` and disables its proxy status check on the runner. It also adds the native Windows Codex executable to PATH because the action launches Codex directly. The pinned action otherwise waits for an API proxy even with file-based authentication.

The workflow sends the build result and run link to Telegram after the build, authentication write-back, and reference jobs finish. Set `TELEGRAM_TOKEN` to your bot token and `TELEGRAM_TO` to the destination chat ID.

## Build multiple Nushell plugins

Run **Build Nushell plugins on Windows** or dispatch it from the CLI:

```nu
gh workflow run nushell-plugins.yml -R darwis059/repo-builder --ref main -f 'repositories=fdncred/nu_plugin_regex,fdncred/nu_plugin_emoji' -f nushell_version=0.117.0
```

The owner-only workflow accepts a comma-separated list of trusted public Rust plugin repositories. Use `owner/repo@ref` for a specific branch, tag, or commit. Each repository may appear once. `nushell_version` selects the exact official Windows x64 Nushell release used to verify every packaged plugin.

Codex builds and repairs the plugins on one Windows runner with a shared Cargo target directory. Set `build_instructions` for extra build requirements or per-repository changes. In the clean checkout, the workflow verifies that the official Nushell crate dependencies are pinned exactly in Cargo manifests, for example `nu-plugin = "=0.117.0"`, and that the committed `Cargo.lock` resolves them to the requested release. It then rebuilds and checks that the selected Nushell can load the packaged executable.

The batch workflow also caches Cargo downloads and shares compiled outputs across repeated runs with the same sources, Rust toolchain configuration, and dependency inputs.

The `nushell-plugins-windows-x64` artifact groups executables and sidecar files by repository. The `nushell-plugin-references` artifact contains the corresponding patches, scripts, and notes. Successful references are saved under `patches/nushell/<version>/<owner>/<repo>/` unless `save_reference=false`. The workflow uses these references in later batches, with existing single-repository references as a fallback. Use `reuse_saved=false` to start from upstream. A failed plugin marks the batch as failed while preserving the verified plugins and their references. Telegram reports the batch result.
