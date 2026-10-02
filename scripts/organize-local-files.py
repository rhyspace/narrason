#!/usr/bin/env python3
"""Back up and verify the requested ID-based artwork / dated history migration."""
import argparse
import hashlib
import json
import re
import shutil
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

parser = argparse.ArgumentParser()
parser.add_argument("--cloud-root", type=Path, required=True)
parser.add_argument("--apply", action="store_true")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
cloud = args.cloud_root.resolve()
report = root / "build/storage-layout-migration"
backup = report / "backup"
config = json.loads((root / ".narrason/config.json").read_text())
ids = {person["id"] for person in config["personas"]}
receipt = {"copies": [], "history": [], "personas": sorted(ids)}


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def verified_copy(source, target):
    before = digest(source)
    if target.exists() and digest(target) != before:
        target = target.with_name(target.stem + "-" + before[:12] + target.suffix)
    if args.apply:
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.exists():
            shutil.copy2(source, target)
        assert digest(target) == before, str(target)
    receipt["copies"].append({"source": str(source), "destination": str(target), "sha256": before})


def map_artwork(relative):
    parts = list(relative.parts)
    parts = [part for part in parts if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", part)]
    if parts[0] in ids:
        return Path(parts[0], "artwork", *parts[1:])
    if parts[0] == "liyi-refined-2026-10-01":
        return Path("liyi", "artwork", "approved-candidates", *parts[1:])
    name = parts[-1]
    for person in sorted(ids, key=len, reverse=True):
        if name.startswith(person + "-"):
            return Path(person, "artwork", *parts)
    return None


def map_voice(relative):
    parts = [part for part in relative.parts if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", part)]
    if parts[0] in ids:
        return Path(parts[0], "voice-sources", *parts[1:])
    for person in ids:
        if parts[-1].startswith(person + "-"):
            return Path(person, "voices", "verification", parts[-1])
    return None


sources = [(root / "avatars", "workspace-artwork", map_artwork),
           (root / "voices", "workspace-voices", map_voice),
           (cloud / "Avatars", "cloud-artwork", map_artwork),
           (cloud / "VoiceSources", "cloud-voices", map_voice)]
if args.apply:
    if backup.exists():
        raise SystemExit("A backup already exists; review the existing receipt before rerunning.")
    backup.mkdir(parents=True)
    for source, label, _ in sources:
        if source.exists():
            shutil.copytree(source, backup / label)
    shutil.copytree(cloud / "History", backup / "history")
    shutil.copytree(root / ".narrason/voice-masters", backup / "voice-masters")
    shutil.copy2(root / ".narrason/config.json", backup / "config.json")
    # Most Macs use a case-insensitive volume: avatars and Avatars can be the
    # same directory. Move the old tree aside before constructing the new one.
    old_artwork = root / "avatars"
    if old_artwork.exists():
        retired = report / "retired-workspace-artwork"
        old_artwork.rename(retired)
        sources[0] = (retired, "workspace-artwork", map_artwork)

inventories = {label: sorted(source.rglob("*")) for source, label, _ in sources if source.exists()}

for source, label, mapping in sources:
    if not source.exists():
        continue
    # Enumerate first: the cloud destination is inside its old Avatars directory.
    for file in inventories[label]:
        if not file.is_file() or file.name == ".DS_Store":
            continue
        relative = file.relative_to(source)
        mapped = mapping(relative)
        if mapped:
            for destination in [root / "Avatars", cloud / "Avatars"]:
                verified_copy(file, destination / mapped)
        else:
            verified_copy(file, report / "reports" / label / relative)

for file in (root / ".narrason/voice-masters").iterdir():
    if not file.is_file():
        continue
    person = next((item for item in ids if file.name.startswith(item + "-")), None)
    if file.name.startswith("maoxiaotong-"):
        person = "maoxt"
    identity = re.search(r"-(voice_[A-Za-z0-9]+)-", file.name)
    sound = identity.group(1) if identity else "voice_1"
    if person:
        relative = Path(person, "voices", sound, "masters", digest(file) + file.suffix)
        for destination in [root / "Avatars", cloud / "Avatars"]:
            verified_copy(file, destination / relative)
    else:
        verified_copy(file, report / "reports/retired-masters" / file.name)

history = cloud / "History"
for marker in sorted(history.glob("*/record.json")) + sorted(history.glob("v1/*/record.json")):
    data = json.loads(marker.read_text())
    created = datetime.fromisoformat(data["createdAt"].replace("Z", "+00:00")).astimezone(ZoneInfo("Asia/Shanghai"))
    identifier = data["id"].lower()
    name = created.strftime("%Y-%m-%d_%H-%M-%S_") + identifier
    source = marker.parent
    target = history / name
    hashes = {file.name: digest(file) for file in source.iterdir() if file.is_file() and file.name != ".DS_Store"}
    assert {"record.json", "audio.pcm", "script.txt"} <= hashes.keys(), source
    if args.apply and source != target:
        if target.exists():
            assert hashes == {file.name: digest(file) for file in target.iterdir() if file.is_file() and file.name != ".DS_Store"}
            # The identical legacy copy is preserved in the verified backup.
            shutil.rmtree(source)
        else:
            source.rename(target)
    if args.apply:
        assert all(digest(target / name) == value for name, value in hashes.items())
    receipt["history"].append({"id": identifier, "source": str(source), "destination": str(target), "hashes": hashes})

if args.apply:
    # Verify source bytes again before removing the old layouts.
    for item in receipt["copies"]:
        assert digest(Path(item["source"])) == item["sha256"]
    for source, label, _ in sources:
        if source == cloud / "Avatars":
            for child in list(source.iterdir()):
                if child.name in ids:
                    # Only xiaolinshuo's old dated child remains inside an ID folder.
                    for dated in list(child.iterdir()):
                        if re.fullmatch(r"\d{4}-\d{2}-\d{2}", dated.name):
                            shutil.rmtree(dated)
                elif child.is_dir():
                    shutil.rmtree(child)
                else:
                    child.unlink()
        elif source.exists():
            shutil.rmtree(source)
    legacy = history / "v1"
    if legacy.exists():
        old_origins = legacy / ".terminal-origins.json"
        if old_origins.exists():
            current = history / ".terminal-origins.json"
            merged = json.loads(old_origins.read_text())
            if current.exists():
                merged.update(json.loads(current.read_text()))
            current.write_text(json.dumps(merged, ensure_ascii=False, indent=2) + "\n")
            old_origins.unlink()
        if (legacy / ".DS_Store").exists():
            (legacy / ".DS_Store").unlink()
        if not list(legacy.iterdir()):
            legacy.rmdir()
    report.mkdir(parents=True, exist_ok=True)
    (report / "receipt.json").write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n")
print(json.dumps({"apply": args.apply, "copies": len(receipt["copies"]), "history": len(receipt["history"]), "personas": receipt["personas"]}))
