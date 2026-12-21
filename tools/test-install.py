#!/usr/bin/env python3
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
app = root / ".build/RemoveMacAI.app"
assert app.is_dir(), "Run tools/build-app.sh first"

with tempfile.TemporaryDirectory(prefix="removemacai-installer-") as directory:
    scratch = Path(directory)
    release = scratch / "release"
    release.mkdir()
    archive = release / "RemoveMacAI.zip"
    subprocess.run(["/usr/bin/ditto", "-c", "-k", "--keepParent", str(app), str(archive)], check=True)
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    checksum_file = release / "RemoveMacAI.zip.sha256"
    cases = ["fresh", "replace", "checksum", "signature", "running", "process-error", "move", "rollback", "symlink"]
    for case in cases:
        area = scratch / case
        dest = area / "Applications"
        stubs = area / "bin"
        dest.mkdir(parents=True)
        stubs.mkdir()
        old = dest / "RemoveMacAI.app"
        if case != "fresh":
            if case == "symlink":
                target = area / "old-app"
                target.mkdir()
                (target / "old").write_text("previous app")
                old.symlink_to(target, target_is_directory=True)
            else:
                old.mkdir()
                (old / "old").write_text("previous app")
        checksum_file.write_text(("0" * 64 if case == "checksum" else checksum) + "  RemoveMacAI.zip\n")
        scripts = {
            "sysctl": 'test "$*" = "-n hw.optional.arm64" || exit 1\nprintf "1\\n"\n',
            "open": 'printf "%s\\n" "$@" > "$TEST_AREA/opened"\n',
            "osascript": 'printf "quit\\n" >> "$TEST_AREA/quit"\n',
            "sleep": "exit 0\n",
            "pgrep": "exit " + ("0" if case == "running" else "2" if case == "process-error" else "1") + "\n",
        }
        if case == "signature":
            scripts["codesign"] = "exit 1\n"
        if case in ["move", "rollback", "symlink"]:
            scripts["mv"] = '''case "${1##*/}" in
  .RemoveMacAI.*.app) exit 1 ;;
esac
if [ "$TEST_CASE" = rollback ]; then
  case "$1" in */.RemoveMacAI.*/RemoveMacAI.app) exit 1 ;; esac
fi
exec /bin/mv "$@"
'''
        for name, script in scripts.items():
            executable = stubs / name
            executable.write_text("#!/bin/bash\n" + script)
            executable.chmod(0o755)
        env = dict(os.environ, PATH=str(stubs) + os.pathsep + os.environ["PATH"],
                   REMOVEMACAI_DEST=str(dest), REMOVEMACAI_URL=release.as_uri(),
                   TEST_AREA=str(area), TEST_CASE=case)
        result = subprocess.run(["/bin/bash", str(root / "install.sh"), "app"], env=env,
                                capture_output=True, text=True, timeout=45)
        success = case in ["fresh", "replace"]
        assert (result.returncode == 0) == success, (case, result.stdout, result.stderr)
        assert (area / "opened").exists() == success, case
        if success:
            assert not (old / "old").exists(), case
            subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(old)], check=True)
        elif case == "rollback":
            backups = list(dest.glob(".RemoveMacAI.*/RemoveMacAI.app/old"))
            assert len(backups) == 1 and backups[0].read_text() == "previous app", case
            assert "Could not restore the old app" in result.stderr, case
        else:
            assert (old / "old").read_text() == "previous app", case
            assert not list(dest.glob(".RemoveMacAI.*")), case
        if case == "symlink":
            assert old.is_symlink(), case
        assert (area / "quit").exists() == (case == "running"), case
        print("pass installer " + case)
print("9 installer tests passed")
