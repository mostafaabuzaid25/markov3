#!/usr/bin/env python3
"""Build modules.yml from `module spider` for the COPS Code Server app.

Run this any time the software stack changes to refresh the list of tools and
dependencies shown in the launch form and info panel.
"""
import re
import subprocess
import sys
import yaml
from pathlib import Path

APP_DIR = Path(__file__).resolve().parent.parent
MODULES_FILE = APP_DIR / "modules.yml"

# Curated tool/dependency names that make sense in a VS Code: development session.
TOOL_NAMES = [
    "Python", "R", "Go", "Rust", "Java", "MATLAB",
    "GCC", "CUDA", "cuDNN", "OpenMPI",
    "CMake", "Ninja", "FFTW", "HDF5", "OpenBLAS", "BLIS",
    "ScaLAPACK", "Boost", "GSL", "Eigen", "Arrow",
    "SQLite", "PostgreSQL", "zlib", "bzip2", "OpenSSL",
    "ncurses", "libxml2", "libpng", "freetype", "fontconfig", "tbb",
]


def spider_versions(name: str):
    """Return a list of full module names (e.g. Python/3.12.3-...) for `name`."""
    try:
        result = subprocess.run(
            ["bash", "-lc", f"module -t spider {name}"],
            capture_output=True,
            text=True,
            timeout=60,
        )
    except subprocess.TimeoutExpired:
        return []

    output = result.stdout + result.stderr
    versions = set()

    # Exact-match terse output: "  Name: Name/Version"
    exact_re = re.compile(rf"^\s*{re.escape(name)}:\s*(\S+)", re.IGNORECASE)
    # Plain terse version lines: "Name/Version"
    plain_re = re.compile(rf"^{re.escape(name)}/(\S+)$")

    for line in output.splitlines():
        line = line.strip()
        m = exact_re.match(line)
        if m:
            versions.add(m.group(1))
            continue
        m = plain_re.match(line)
        if m:
            versions.add(f"{name}/{m.group(1)}")

    return sorted(versions)


def main():
    modules = {}
    for name in TOOL_NAMES:
        versions = spider_versions(name)
        if versions:
            modules[name] = versions

    with MODULES_FILE.open("w") as f:
        yaml.safe_dump(modules, f, default_flow_style=False, sort_keys=True)

    print(f"Wrote {len(modules)} modules to {MODULES_FILE}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
