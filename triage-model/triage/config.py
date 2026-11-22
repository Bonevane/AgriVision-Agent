"""Loads classes.yaml and sources.yaml and maps a source's folder names to class ids."""

from __future__ import annotations

import os
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Optional

import yaml

# TRIAGE_ROOT lets the smoke test run the whole pipeline in a temp folder.
ROOT = Path(os.environ.get("TRIAGE_ROOT", Path(__file__).resolve().parent.parent))
ROUTES = {"rust_pipeline", "advice_card", "reject"}
SKIP = "__skip__"


@dataclass
class TriageClass:
    id: str
    crop: str
    en: str
    ur: str
    route: str
    patterns: list[str] = field(default_factory=list)


@dataclass
class Source:
    id: str
    name: str
    url: str
    licence: str
    fetch: str
    crop: Optional[str]
    field: bool
    split: str  # both | train | test
    map: dict[str, str]
    raw: dict  # the whole yaml entry, for fetch-specific keys

    @property
    def only_crops(self) -> Optional[list[str]]:
        return self.raw.get("only_crops")

    @property
    def whole_source_class(self) -> Optional[str]:
        return self.raw.get("whole_source_class")


def load_classes(path: Path = ROOT / "classes.yaml") -> tuple[list[TriageClass], dict[str, str]]:
    doc = yaml.safe_load(path.read_text(encoding="utf-8"))
    classes = [TriageClass(**c) for c in doc["classes"]]
    ids = [c.id for c in classes]
    if len(ids) != len(set(ids)):
        raise ValueError("duplicate class id in classes.yaml")
    for c in classes:
        if c.route not in ROUTES:
            raise ValueError(f"{c.id}: route must be one of {sorted(ROUTES)}")
        if not c.id.startswith(c.crop + "__"):
            raise ValueError(f"{c.id}: id must start with its crop ('{c.crop}__')")
    return classes, doc.get("crop_patterns", {})


def load_sources(path: Path = ROOT / "sources.yaml") -> list[Source]:
    doc = yaml.safe_load(path.read_text(encoding="utf-8"))
    out = []
    for s in doc["sources"]:
        if s.get("split", "both") not in {"both", "train", "test"}:
            raise ValueError(f"{s['id']}: split must be both, train or test")
        out.append(Source(
            id=s["id"], name=s["name"], url=s["url"], licence=s["licence"],
            fetch=s["fetch"], crop=s.get("crop"), field=bool(s.get("field", False)),
            split=s.get("split", "both"), map=s.get("map") or {}, raw=s,
        ))
    return out


def normalise(label: str) -> str:
    """'Yellow_Rust-2' -> 'yellow rust 2'."""
    return re.sub(r"\s+", " ", re.sub(r"[_\-.]+", " ", label)).strip().lower()


class Mapper:
    """Maps (source, folder label) to a class id, or None when unmapped."""

    def __init__(self, classes: list[TriageClass], crop_patterns: dict[str, str]):
        self.classes = classes
        self.by_id = {c.id: c for c in classes}
        self.crop_patterns = {k: re.compile(v) for k, v in crop_patterns.items()}
        self.compiled = [(c, [re.compile(p) for p in c.patterns]) for c in classes]

    def crop_of(self, label: str) -> Optional[str]:
        text = normalise(label)
        for crop, pat in self.crop_patterns.items():
            if pat.search(text):
                return crop
        return None

    def map(self, source: Source, label: str, path_text: str = "") -> Optional[str]:
        if source.whole_source_class:
            return source.whole_source_class
        if label in source.map:
            target = source.map[label]
            if target is None:
                return SKIP  # an explicit null in `map:` means "skip this folder on purpose"
            if target not in self.by_id:
                raise ValueError(f"{source.id}: map target '{target}' is not in classes.yaml")
            return target
        crop = source.crop or self.crop_of(label) or self.crop_of(path_text)
        if source.only_crops:
            if crop is None or crop not in source.only_crops:
                return SKIP  # a crop we don't cover (tomato, grape, ...): not an error
        if crop is None:
            return None
        text = normalise(label)
        for c, pats in self.compiled:
            if c.crop == crop and any(p.search(text) for p in pats):
                return c.id
        return None
