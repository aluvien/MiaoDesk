#!/usr/bin/env python3
"""Apply the native ID policy before Cargo compiles hbb_common."""

import os
from pathlib import Path
import subprocess
import tempfile


def prepare():
    res = Path(__file__).resolve().parent
    config = res.parent / "libs/hbb_common/src/config.rs"
    patch = (res / "miaodesk-nine-digit.patch").read_bytes().replace(b"\r\n", b"\n")
    original = config.read_bytes()
    # Work outside the index so this also works in a source archive. Stage the
    # change before replacing the file to preserve a locally edited checkout on failure.
    with tempfile.TemporaryDirectory(dir=config.parent) as temp:
        staged = Path(temp) / "src/config.rs"
        staged.parent.mkdir()
        staged.write_bytes(original.replace(b"\r\n", b"\n"))
        apply = ["git", "apply", "--no-index", "--whitespace=nowarn"]
        reverse = subprocess.run(
            apply + ["--reverse", "--check"],
            cwd=temp,
            input=patch,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if reverse.returncode:
            subprocess.run(apply, cwd=temp, input=patch, check=True)
            subprocess.run(apply + ["--reverse", "--check"], cwd=temp, input=patch, check=True)
        if staged.read_bytes() != original:
            staged.chmod(config.stat().st_mode)
            os.replace(staged, config)


if __name__ == "__main__":
    prepare()
