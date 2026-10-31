#!/usr/bin/env python3
"""Build a verified, offline cutover staging copy; never modify live libraries.

Sources are library roots containing History/ and Favorites/. The output MUST
be a new directory. Conflicting immutable UUID packages stop the entire plan.
This tool does not change app identities, credentials, bookmarks or Git refs.
"""
import argparse
import hashlib
import json
import shutil
import uuid
from pathlib import Path


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()


def fingerprints(package):
    files = sorted(package.rglob('*'))
    if any(p.is_symlink() for p in files):
        raise ValueError('Package contains a symbolic link')
    return {str(p.relative_to(package)): digest(p) for p in files if p.is_file()}


def plan(roots):
    packages, later = {}, {}
    incomplete = 0
    for root in roots:
        for scope in ['History', 'History/History', 'Favorites']:
            folder = root / scope
            if not folder.is_dir():
                continue
            for package in sorted(folder.iterdir()):
                if not package.is_dir() or package.is_symlink():
                    continue
                if not all((package / name).is_file() for name in ['record.json', 'audio.pcm', 'script.txt']):
                    incomplete += 1
                    continue
                metadata = json.loads((package / 'record.json').read_text())
                identity = str(uuid.UUID(metadata['id']))
                hashes = fingerprints(package)
                if (package / 'audio.pcm').stat().st_size % 2:
                    raise ValueError('Invalid PCM package: ' + identity)
                entry = packages.get(identity)
                if entry and entry['hashes'] != hashes:
                    raise ValueError('Conflicting immutable recording UUID: ' + identity)
                if entry:
                    entry['favorite'] |= scope == 'Favorites'
                else:
                    packages[identity] = dict(source=package, hashes=hashes, favorite=scope == 'Favorites')
        for folder in ['History', 'History/History']:
            path = root / folder / '.listen-later.json'
            if not path.is_file():
                continue
            for entry in json.loads(path.read_text()):
                identity = str(uuid.UUID(entry['id']))
                if identity in later and later[identity] != entry:
                    raise ValueError('Conflicting listen-later UUID: ' + identity)
                later[identity] = entry
    return packages, later, incomplete


def stage(roots, destination):
    # Plan and detect ALL conflicts before writing any destination data.
    packages, later, incomplete = plan(roots)
    if destination.exists():
        raise ValueError('Destination must be a new offline staging directory')
    if any(destination.resolve().is_relative_to(root.resolve()) for root in roots):
        raise ValueError('Staging destination cannot be inside a source library')
    destination.mkdir(parents=True)
    try:
        for identity, entry in packages.items():
            target = destination / ('Favorites' if entry['favorite'] else 'History') / identity
            target.mkdir(parents=True)
            # Metadata last: an interrupted package is never represented as complete.
            for relative in sorted(entry['hashes'], key=lambda p: (p == 'record.json', p)):
                output = target / relative
                output.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(entry['source'] / relative, output)
            if fingerprints(target) != entry['hashes']:
                raise ValueError('Staging verification failed: ' + identity)
        (destination / 'History').mkdir(exist_ok=True)
        (destination / 'History/.listen-later.json').write_text(json.dumps(list(later.values()), ensure_ascii=False, indent=2))
        report = dict(schema=1, state='staged-not-activated', recordings=len(packages),
                      favorites=sum(e['favorite'] for e in packages.values()), listenLater=len(later),
                      incompletePackagesSkipped=incomplete,
                      packages={identity: e['hashes'] for identity, e in packages.items()})
        (destination / 'verified-manifest.json').write_text(json.dumps(report, indent=2))
        return report
    except BaseException:
        # Keep any failed staging copy for investigation, never erase user sources.
        (destination / 'INCOMPLETE').touch()
        raise


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', action='append', type=Path, required=True)
    parser.add_argument('--stage', type=Path)
    args = parser.parse_args()
    if args.stage:
        result = stage(args.source, args.stage)
        print(json.dumps({k: v for k, v in result.items() if k != 'packages'}))
    else:
        packages, later, incomplete = plan(args.source)
        print(json.dumps(dict(state='plan-only', recordings=len(packages), listenLater=len(later), incomplete=incomplete)))
