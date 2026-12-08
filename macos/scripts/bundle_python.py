#!/usr/bin/env python3
"""Packages a standalone, relocatable Python runtime + anime_dlp site-packages into AnimeDlp.app.

Apple-compliant bundle layout:
  - Contents/Frameworks/libpython3.X.dylib + flat relocated lib*.dylib dependencies
  - Contents/Resources/python/lib/python3.X/ (pruned stdlib + lib-dynload/*.so)
  - Contents/Resources/site-packages/ (anime_dlp + runtime dependencies + dist-info)
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import stat
import subprocess
from pathlib import Path

PRUNE_STDLIB_DIRS = {
    "test",
    "tests",
    "idlelib",
    "tkinter",
    "turtledemo",
    "ensurepip",
    "venv",
    "pydoc_data",
    "__pycache__",
    "site-packages",
}

RUNTIME_SITE_PREFIXES = (
    "anime_parsers_ru",
    "bs4",
    "beautifulsoup4",
    "soupsieve",
    "requests",
    "urllib3",
    "certifi",
    "charset_normalizer",
    "idna",
    "socks.py",
    "sockshandler.py",
    "PySocks",
    "pysocks",
    "typing_extensions",
    "rich",
    "markdown_it",
    "mdurl",
    "pygments",
    "Pygments",
)


def make_writable(path: Path) -> None:
    mode = path.stat().st_mode
    path.chmod(mode | stat.S_IWUSR)


def otool_deps(binary: Path) -> list[str]:
    out = subprocess.check_output(["otool", "-L", str(binary)], text=True)
    lines = out.splitlines()[1:]
    deps: list[str] = []
    for line in lines:
        stripped = line.strip()
        if not stripped:
            continue
        dep = stripped.split(" (", 1)[0].strip()
        deps.append(dep)
    return deps


def is_external_homebrew_or_local(dep: str) -> bool:
    return dep.startswith("/opt/homebrew/") or dep.startswith("/usr/local/")


def copy_runtime(src_ver_dir: Path, contents_dir: Path, py_ver: str) -> Path:
    frameworks_dir = contents_dir / "Frameworks"
    frameworks_dir.mkdir(parents=True, exist_ok=True)

    py_dylib_name = f"libpython{py_ver}.dylib"
    src_dylib = src_ver_dir / "Python"
    dst_dylib = frameworks_dir / py_dylib_name
    shutil.copy2(src_dylib, dst_dylib)
    make_writable(dst_dylib)
    dst_dylib.chmod(0o755)

    src_lib = src_ver_dir / "lib" / f"python{py_ver}"
    dst_lib = contents_dir / "Resources" / "python" / "lib" / f"python{py_ver}"
    dst_lib.parent.mkdir(parents=True, exist_ok=True)

    def _ignore(dirpath: str, names: list[str]) -> set[str]:
        ignored: set[str] = set()
        rel = Path(dirpath).relative_to(src_lib) if Path(dirpath) != src_lib else Path(".")
        for name in names:
            if name in PRUNE_STDLIB_DIRS or name.endswith(".pyc") or name.endswith(".a"):
                ignored.add(name)
            elif rel == Path(".") and name.startswith("config-"):
                ignored.add(name)
        return ignored

    shutil.copytree(src_lib, dst_lib, symlinks=False, ignore=_ignore)
    return dst_dylib


def copy_site_packages(
    repo_root: Path,
    venv_site_packages: Path,
    dst_site_packages: Path,
    version: str,
) -> None:
    dst_site_packages.mkdir(parents=True, exist_ok=True)

    for entry in sorted(venv_site_packages.iterdir()):
        name = entry.name
        if any(name == p or name.startswith(p + "-") or name.startswith(p + ".") for p in RUNTIME_SITE_PREFIXES):
            target = dst_site_packages / name
            if entry.is_dir():
                shutil.copytree(
                    entry,
                    target,
                    ignore=shutil.ignore_patterns("__pycache__", "*.pyc"),
                )
            else:
                shutil.copy2(entry, target)

    src_pkg = repo_root / "src" / "anime_dlp"
    dst_pkg = dst_site_packages / "anime_dlp"
    if dst_pkg.exists():
        shutil.rmtree(dst_pkg)
    shutil.copytree(
        src_pkg,
        dst_pkg,
        ignore=shutil.ignore_patterns(
            "__pycache__",
            "*.pyc",
            ".kodik_token",
            "downloads",
            "favorites.json",
            "translations.json",
            "settings.json",
        ),
    )

    dist_info = dst_site_packages / f"anime_dlp-{version}.dist-info"
    dist_info.mkdir(parents=True, exist_ok=True)
    (dist_info / "METADATA").write_text(
        f"Metadata-Version: 2.1\nName: anime-dlp\nVersion: {version}\n",
        encoding="utf-8",
    )
    (dist_info / "INSTALLER").write_text("macos-build-script\n", encoding="utf-8")


def relocate_macho_tree(contents_dir: Path, py_dylib: Path, py_ver: str) -> None:
    frameworks_dir = contents_dir / "Frameworks"

    make_writable(py_dylib)
    subprocess.check_call(
        ["install_name_tool", "-id", f"@rpath/{py_dylib.name}", str(py_dylib)]
    )

    def collect_binaries() -> list[Path]:
        bins: list[Path] = [py_dylib]
        macos_bin = contents_dir / "MacOS" / "AnimeDlp"
        if macos_bin.exists():
            bins.append(macos_bin)
        for root_dir in (frameworks_dir, contents_dir / "Resources"):
            for p in root_dir.rglob("*"):
                if p.is_file() and p.suffix in (".so", ".dylib"):
                    if p not in bins:
                        bins.append(p)
        return bins

    processed_rewrites: set[tuple[Path, str]] = set()

    while True:
        changed_any = False
        for binary in collect_binaries():
            deps = otool_deps(binary)
            for idx, dep in enumerate(deps):
                if idx == 0 and binary.suffix == ".dylib" and (
                    dep.endswith(binary.name) or dep.endswith("/Python")
                ):
                    continue
                if not is_external_homebrew_or_local(dep):
                    continue
                if (binary, dep) in processed_rewrites:
                    continue

                make_writable(binary)
                if dep.endswith(f"/Python.framework/Versions/{py_ver}/Python") or dep.endswith("/Python"):
                    rel_to_py = os.path.relpath(py_dylib, binary.parent)
                    new_ref = f"@loader_path/{rel_to_py}"
                else:
                    dep_src = Path(dep).resolve()
                    dep_name = Path(dep).name
                    bundled_dep = frameworks_dir / dep_name
                    if not bundled_dep.exists():
                        shutil.copy2(dep_src, bundled_dep)
                        make_writable(bundled_dep)
                        bundled_dep.chmod(0o755)
                        subprocess.check_call(
                            ["install_name_tool", "-id", f"@rpath/{dep_name}", str(bundled_dep)]
                        )
                    rel_to_dep = os.path.relpath(bundled_dep, binary.parent)
                    new_ref = f"@loader_path/{rel_to_dep}"

                subprocess.check_call(
                    ["install_name_tool", "-change", dep, new_ref, str(binary)]
                )
                processed_rewrites.add((binary, dep))
                changed_any = True

        if not changed_any:
            break

    leaks: list[str] = []
    all_bins = collect_binaries()
    for binary in all_bins:
        for dep in otool_deps(binary):
            if is_external_homebrew_or_local(dep):
                leaks.append(f"{binary}: {dep}")
    if leaks:
        raise RuntimeError("Found un-relocated external dylib references:\n" + "\n".join(leaks))

    # Ad-hoc sign every .so and .dylib inside Resources and Frameworks
    for binary in sorted(all_bins, key=lambda p: len(p.parts), reverse=True):
        if binary.name == "AnimeDlp":
            continue
        subprocess.check_call(["codesign", "--force", "--sign", "-", str(binary)])


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True, help="Path to AnimeDlp.app")
    parser.add_argument("--repo-root", required=True, help="Repository root")
    parser.add_argument("--venv", required=True, help="Path to .venv")
    parser.add_argument("--version", required=True, help="Package version from pyproject.toml")
    args = parser.parse_args()

    app_dir = Path(args.app).resolve()
    contents_dir = app_dir / "Contents"
    repo_root = Path(args.repo_root).resolve()
    venv_dir = Path(args.venv).resolve()

    py_bin = (venv_dir / "bin" / "python").resolve()
    src_ver_dir = py_bin.parent.parent
    py_ver_match = re.search(r"(\d+\.\d+)", src_ver_dir.name)
    if not py_ver_match:
        raise RuntimeError(f"Cannot determine Python X.Y version from {src_ver_dir}")
    py_ver = py_ver_match.group(1)

    venv_sp = venv_dir / "lib" / f"python{py_ver}" / "site-packages"
    if not venv_sp.exists():
        raise RuntimeError(f"venv site-packages not found at {venv_sp}")

    dst_sp = contents_dir / "Resources" / "site-packages"

    print(f"=== Embedding Python {py_ver} from {src_ver_dir} ===")
    py_dylib = copy_runtime(src_ver_dir, contents_dir, py_ver)

    print(f"=== Copying anime_dlp v{args.version} + dependencies into site-packages ===")
    copy_site_packages(repo_root, venv_sp, dst_sp, args.version)

    print("=== Relocating Mach-O load commands and dylibs ===")
    relocate_macho_tree(contents_dir, py_dylib, py_ver)
    print("=== Standalone Python relocation verified (0 external dylibs) ===")


if __name__ == "__main__":
    main()
