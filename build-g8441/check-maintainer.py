"""Compare the checked-out Sony projects with the maintainer's live branch heads."""

from datetime import datetime, timezone
import os
from pathlib import Path
import subprocess
import sys
from xml.etree import ElementTree


def check(manifest):
    projects = [p for p in ElementTree.parse(manifest).findall("project")
                if p.attrib["name"].startswith("justinlin099/")]
    if not projects:
        raise SystemExit("The manifest contains no projects from justinlin099")

    timestamp = datetime.now(timezone.utc).isoformat(timespec="seconds")
    print(f"# Maintainer branches checked at {timestamp}")
    for project in projects:
        name = project.attrib["name"]
        path = project.attrib["path"]
        branch = project.attrib["upstream"]
        checkout = subprocess.check_output(["git", "-C", path, "rev-parse", "HEAD"], text=True).strip()
        if checkout != project.attrib["revision"]:
            raise SystemExit(f"{path}: checkout {checkout} differs from manifest {project.attrib['revision']}")
        remote = subprocess.check_output(
            ["git", "ls-remote", "--exit-code", f"https://github.com/{name}.git", branch],
            text=True, timeout=30, env={**os.environ, "GIT_TERMINAL_PROMPT": "0"},
        )
        head, ref = remote.strip().split()
        if ref != branch:
            raise SystemExit(f"{name}: expected {branch}, received {ref}")
        status = "current" if head == checkout else "different"
        print(f"# {name} {branch} {status} checkout={checkout} upstream={head}")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
