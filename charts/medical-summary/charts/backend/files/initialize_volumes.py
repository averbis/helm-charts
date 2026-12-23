"""Seed image defaults on fresh persistent volumes without replacing customer data."""

import os
import shutil
from pathlib import Path


def seed(source: Path, destination: Path, marker: Path) -> None:
    if marker.exists():
        return
    if not source.is_dir():
        raise RuntimeError("Image defaults directory is missing")
    destination.mkdir(parents=True, exist_ok=True, mode=0o770)
    pending = marker.with_name(marker.name + ".pending")
    if pending.exists() or not any(
        entry.name != "lost+found" for entry in destination.iterdir()
    ):
        pending.touch(exist_ok=True)
        for source_path in source.rglob("*"):
            target = destination / source_path.relative_to(source)
            if source_path.is_dir():
                target.mkdir(parents=True, exist_ok=True, mode=0o770)
            elif not target.exists():
                target.parent.mkdir(parents=True, exist_ok=True, mode=0o770)
                temporary = target.with_name("." + target.name + ".seed-tmp")
                shutil.copyfile(source_path, temporary)
                temporary.chmod(0o660)
                temporary.replace(target)
    marker.touch(exist_ok=True)
    pending.unlink(missing_ok=True)


if os.environ.get("INITIALIZE_DATA") == "true":
    seed(
        Path("/code/data/pdf_templates"),
        Path("/seed/data/pdf_templates"),
        Path("/seed/data/.pdf-templates-initialized"),
    )

if os.environ.get("INITIALIZE_EVALUATION_CONFIG") == "true":
    seed(
        Path("/code/evaluation-config"),
        Path("/seed/evaluation-config"),
        Path("/seed/evaluation-config/.defaults-initialized"),
    )
