# Windows repository builder

Only the repository owner can run or rerun the workflow. Open **Actions → Build a Windows repository → Run workflow** on the default branch. Use a trusted public GitHub repository. The Windows Codex action runs with full access to its runner, including the restored Codex session.

| Input | Use |
| --- | --- |
| `repository` | GitHub repository in `owner/repo` format |
| `ref` | Optional branch, tag, or commit. The default is the upstream default branch. |
| `build_instructions` | Optional build commands, test requirements, or packaging instructions. Codex otherwise follows the project's documentation. |
| `custom_patch` | Optional description of the source changes you want. Leave it blank on later builds to reuse the saved changes. |
| `reuse_saved` | Apply the latest saved patch and reuse its build script. Enabled by default. A patch conflict stops the run so you can choose a compatible ref or start over with this option disabled. |
| `save_reference` | Update the saved patch, build script, notes, and upstream commit after a verified build. Enabled by default. Disable it for a one-off build. |

Wait for a run to finish before dispatching the next one. GitHub snapshots repository secrets when it queues a run, so a run queued during another build can receive the older Codex session.

Codex builds, diagnoses errors, and stages the fixes. The workflow then applies the staged changes to a fresh checkout of the same commit and runs the build script again. Download the verified deliverables from the `windows-build` artifact. The `build-reference` artifact contains the patch, script, notes, and source commit. Successful runs also commit those files under `patches/<owner>/<repo>/` when `save_reference` is enabled. Git history preserves earlier references.

The workflow restores the `CODEX_AUTH_JSON` repository secret into `CODEX_HOME/auth.json`. If Codex refreshes the file, a separate job runs `gh secret set` to update the secret. That job uses the `CODEX_AUTH_WRITE_TOKEN` repository secret, a fine-grained GitHub token with **Secrets: Read and write** access to this repository.

The workflow checks out a pinned revision of `openai/codex-action` and disables its proxy status check on the runner. It also adds the native Windows Codex executable to PATH because the action launches Codex directly. The pinned action otherwise waits for an API proxy even with file-based authentication.

The workflow sends the build result and run link to Telegram after the build, authentication write-back, and reference jobs finish. Set `TELEGRAM_TOKEN` to your bot token and `TELEGRAM_TO` to the destination chat ID.
