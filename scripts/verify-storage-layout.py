#!/usr/bin/env python3
"""Verify migration receipts without restoring recordings removed afterwards."""
import argparse
import hashlib
import json
import re
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

parser = argparse.ArgumentParser()
parser.add_argument("--cloud-root", type=Path, required=True)
parser.add_argument("--native-mac-playback-verified", action="store_true",
                    help="Record a separately completed native Mac playback check")
args = parser.parse_args()
workspace = Path(__file__).resolve().parents[1]
report = workspace / "build/storage-layout-migration"
receipt = json.loads((report / "receipt.json").read_text())
cloud = args.cloud_root
errors = []


def sha(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


for item in receipt["copies"]:
    destination = Path(item["destination"])
    if not destination.is_file() or sha(destination) != item["sha256"]:
        errors.append(str(destination))

current = {}
audio_bytes = 0
for marker in (cloud / "History").glob("*/record.json"):
    record = json.loads(marker.read_text())
    identifier = record["id"].lower()
    created = datetime.fromisoformat(record["createdAt"].replace("Z", "+00:00")).astimezone(ZoneInfo("Asia/Shanghai"))
    expected = created.strftime("%Y-%m-%d_%H-%M-%S_") + identifier
    if marker.parent.name != expected or identifier in current:
        errors.append(str(marker))
    current[identifier] = marker.parent
    audio = marker.parent / "audio.pcm"
    script = marker.parent / "script.txt"
    if not audio.is_file() or not script.is_file() or record["sampleRate"] <= 0:
        errors.append(str(marker.parent))
        continue
    size = audio.stat().st_size
    if size <= 0 or size % 2:
        errors.append(str(audio))
    audio_bytes += size

remaining = removed = backed_up = 0
original_ids = set()
for item in receipt["history"]:
    identifier = item["id"]
    original_ids.add(identifier)
    destination = current.get(identifier)
    if destination:
        remaining += 1
    else:
        removed += 1
        destination = report / "backup/history" / Path(item["destination"]).name
        backed_up += 1
    for name, expected in item["hashes"].items():
        target = destination / name
        if not target.is_file() or sha(target) != expected:
            errors.append(str(target))

config = json.loads((workspace / ".narrason/config.json").read_text())
ids = {person["id"] for person in config["personas"]}
if {path.name for path in (cloud / "Avatars").iterdir()} != ids:
    errors.append("Avatars immediate children differ from current persona IDs")
if any(path.is_dir() and re.fullmatch(r"\d{4}-\d{2}-\d{2}", path.name) for path in (cloud / "Avatars").rglob("*")):
    errors.append("Date directory remains under Avatars")
if (cloud / "History/v1").exists():
    errors.append("History/v1 still exists")

result = {
    "verified": not errors,
    "personaCount": len(ids),
    "assetCopiesVerified": len(receipt["copies"]),
    "currentHistoryCount": len(current),
    "originalHistoryStillPresentAndUnchanged": remaining,
    "removedSinceMigration": removed,
    "removedHistoryBackupsVerified": backed_up,
    "addedSinceMigration": len(current.keys() - original_ids),
    "currentAudioBytes": audio_bytes,
    "nativeMacPlaybackVerified": args.native_mac_playback_verified,
    "physicalIOSAndCrossDeviceSyncVerified": False,
    "errors": errors,
}
(report / "final-verification.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
print(json.dumps(result, ensure_ascii=False))
raise SystemExit(0 if not errors else 1)
