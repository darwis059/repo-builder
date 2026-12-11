import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request
import zipfile
from pathlib import Path


REPOSITORY = r"[a-zA-Z0-9][a-zA-Z0-9-]{0,38}/[a-zA-Z0-9_.-]{1,100}"
VERSION = r"[0-9]+\.[0-9]+\.[0-9]+"
REFERENCE_FILES = ("changes.patch", "build.ps1", "notes.md", "source.json")


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def git_output(repo, *args):
    return run("git", "-C", repo, *args, capture_output=True, text=True).stdout.strip()


def output(name, value):
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as stream:
        stream.write(f"{name}={value}\n")


def targets(spec):
    found = {}
    for entry in spec.split(","):
        repository, separator, ref = entry.strip().partition("@")
        if (not re.fullmatch(REPOSITORY, repository)
                or repository.split("/")[1] in (".", "..")
                or (separator and (not ref or any(c.isspace() for c in ref)))):
            raise ValueError("Use a comma-separated list of owner/repo or owner/repo@ref entries.")
        repository = repository.lower()
        if repository in found:
            raise ValueError(f"List {repository} only once per batch.")
        found[repository] = ref
    return found


def setup_nushell(root, version):
    with urllib.request.urlopen(
        f"https://api.github.com/repos/nushell/nushell/releases/tags/{version}", timeout=30
    ) as response:
        release = json.load(response)
    asset_name = f"nu-{version}-x86_64-pc-windows-msvc.zip"
    asset = next((item for item in release["assets"] if item["name"] == asset_name), None)
    if not asset:
        raise ValueError(f"Nushell {version} has no official Windows x64 ZIP.")
    archive = root / asset_name
    url = f"https://github.com/nushell/nushell/releases/download/{version}/{asset_name}"
    with urllib.request.urlopen(url, timeout=60) as response, archive.open("wb") as stream:
        shutil.copyfileobj(response, stream)
    if asset.get("digest"):
        with archive.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        if f"sha256:{digest}" != asset["digest"]:
            raise ValueError("Nushell download did not match the release asset digest.")
    with zipfile.ZipFile(archive) as bundle:
        bundle.extractall(root / "nu")
    (exe,) = (root / "nu").rglob("nu.exe")
    actual = run(exe, "--version", capture_output=True, text=True).stdout.strip()
    if actual != version:
        raise ValueError(f"Expected Nushell {version}, got {actual}.")
    return exe


def prepare(root):
    version = os.environ["NUSHELL_VERSION"].strip()
    if not re.fullmatch(VERSION, version):
        raise ValueError("Specify an exact Nushell release such as 0.117.0.")
    repositories = targets(os.environ["PLUGIN_REPOSITORIES"])
    root.mkdir()
    exe = setup_nushell(root, version)
    cargo_target = root / "cargo-target"
    with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as stream:
        stream.write(f"NUSHELL_EXE={exe}\nNU_VERSION={version}\nCARGO_TARGET_DIR={cargo_target}\n")
    with open(os.environ["GITHUB_PATH"], "a", encoding="utf-8") as stream:
        stream.write(f"{exe.parent}\n")

    plugins = []
    for repository, ref in repositories.items():
        source = root / "source" / repository
        work = root / "work" / repository
        work.mkdir(parents=True)
        source.parent.mkdir(parents=True, exist_ok=True)
        plugin = {"repository": repository, "ref": ref, "source": str(source), "work": str(work)}
        plugins.append(plugin)
        try:
            run("git", "clone", "--no-checkout", "--", f"https://github.com/{repository}.git", source)
            revision = ref or "HEAD"
            # A branch name may exist only as a remote-tracking ref.
            commit = subprocess.run(
                ["git", "-C", source, "rev-parse", "--verify", "--end-of-options", f"{revision}^{{commit}}"],
                capture_output=True, text=True,
            )
            plugin["commit"] = (commit.stdout.strip() if commit.returncode == 0 else
                                git_output(source, "rev-parse", "--verify", "--end-of-options",
                                           f"refs/remotes/origin/{revision}^{{commit}}"))
            run("git", "-C", source, "checkout", "--detach", plugin["commit"])
            if os.environ["REUSE_SAVED"] == "true":
                saved = Path("builder/patches/nushell") / version / repository
                if not saved.is_dir():
                    saved = Path("builder/patches") / repository
                patch = saved / "changes.patch"
                if patch.is_file() and patch.stat().st_size:
                    run("git", "-C", source, "apply", "--index", "--3way", patch.resolve())
                for name in ("build.ps1", "notes.md"):
                    if (saved / name).is_file():
                        shutil.copyfile(saved / name, work / name)
        except (OSError, subprocess.CalledProcessError) as error:
            print(f"{repository}: preparation failed ({error}).", flush=True)
            plugin["error"] = "checkout or saved patch failed"

    (root / "batch.json").write_text(json.dumps(plugins, indent=2), encoding="utf-8")
    (root / "build-instructions.txt").write_text(os.environ["BUILD_INSTRUCTIONS"], encoding="utf-8")
    output("ready", str(any("error" not in plugin for plugin in plugins)).lower())


def verify_plugin(root, plugin):
    key = plugin["repository"]
    source = Path(plugin["source"])
    work = Path(plugin["work"])
    recipe = work / "build.ps1"
    if not recipe.is_file() or not (work / "notes.md").is_file():
        raise ValueError("Codex did not produce a build script and notes.")
    patch = work / "changes.patch"
    commit = plugin["commit"]
    run("git", "-C", source, "diff", "--cached", "--binary", "--full-index", f"--output={patch}", commit)
    clean = root / "clean" / key
    clean.parent.mkdir(parents=True, exist_ok=True)
    run("git", "-C", source, "worktree", "add", "--detach", clean, commit)
    if patch.stat().st_size:
        run("git", "-C", clean, "apply", "--index", "--", patch)
    candidate = root / "candidates" / key
    candidate.mkdir(parents=True)
    env = os.environ | {"BUILD_OUTPUT": str(candidate), "BATCH_RECIPE": str(recipe)}
    run("pwsh", "-NoProfile", "-NonInteractive", "-Command",
        "$ErrorActionPreference='Stop'; $PSNativeCommandUseErrorActionPreference=$true; & $env:BATCH_RECIPE",
        cwd=clean, env=env)
    executables = sorted(candidate.rglob("nu_plugin_*.exe"))
    if not executables:
        raise ValueError("The build did not package any nu_plugin_*.exe files.")
    for index, plugin_exe in enumerate(executables):
        registry = work / f"registry-{index}.msgpackz"
        run(os.environ["NUSHELL_EXE"], "--no-config-file", "-c",
            "plugin add --plugin-config $env.BATCH_PLUGIN_REGISTRY $env.BATCH_PLUGIN_EXE",
            cwd=plugin_exe.parent,
            env=env | {"BATCH_PLUGIN_EXE": str(plugin_exe), "BATCH_PLUGIN_REGISTRY": str(registry)})

    shutil.copytree(candidate, root / "artifacts" / key)
    reference = root / "reference" / key
    reference.mkdir(parents=True)
    for name in REFERENCE_FILES[:-1]:
        shutil.copyfile(work / name, reference / name)
    record = {"repository": key, "commit": commit, "ref": plugin["ref"],
              "nushell": os.environ["NU_VERSION"], "run": os.environ["GITHUB_SERVER_URL"] + "/"
              + os.environ["GITHUB_REPOSITORY"] + "/actions/runs/" + os.environ["GITHUB_RUN_ID"]}
    (reference / "source.json").write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")


def verify(root):
    plugins = json.loads((root / "batch.json").read_text(encoding="utf-8"))
    succeeded = []
    failed = []
    for plugin in plugins:
        key = plugin["repository"]
        if "error" in plugin:
            failed.append(key)
            continue
        print(f"Verifying {key}", flush=True)
        try:
            verify_plugin(root, plugin)
            succeeded.append(key)
        except (ValueError, OSError, subprocess.CalledProcessError) as error:
            print(f"{key}: verification failed ({error}).", flush=True)
            failed.append(key)
    status = f"{len(succeeded)} succeeded, {len(failed)} failed"
    if failed:
        status += ". Failed: " + ", ".join(failed)
    output("summary", status[:1800])
    output("verified", str(bool(succeeded)).lower())
    output("failed", str(bool(failed)).lower())
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as stream:
        stream.write(f"## Nushell {os.environ['NU_VERSION']}\n\n")
        for label, keys in (("Verified", succeeded), ("Failed", failed)):
            stream.write(f"- **{label}** — {', '.join(keys) if keys else 'none'}\n")


def publish(root):
    version = os.environ["NUSHELL_VERSION"].strip()
    if not re.fullmatch(VERSION, version):
        raise ValueError("Invalid Nushell version.")
    for record in sorted(root.glob("*/*/source.json")):
        key = record.parent.relative_to(root).as_posix()
        targets(key)
        destination = Path("patches/nushell") / version / key
        destination.mkdir(parents=True, exist_ok=True)
        files = []
        for name in REFERENCE_FILES:
            path = destination / name
            shutil.copyfile(record.parent / name, path)
            files.append(path)
        run("git", "add", "--", *files)
    if subprocess.run(["git", "diff", "--cached", "--quiet"]).returncode == 0:
        return
    run("git", "-c", "user.name=github-actions[bot]",
        "-c", "user.email=41898282+github-actions[bot]@users.noreply.github.com",
        "commit", "-m", f"Save Nushell {version} plugin build references")
    run("git", "push", "origin", f"HEAD:refs/heads/{os.environ['DEFAULT_BRANCH']}")


if __name__ == "__main__":
    operations = {"prepare": prepare, "verify": verify, "publish": publish}
    operations[sys.argv[1]](Path(sys.argv[2]).resolve())
