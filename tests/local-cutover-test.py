import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location('cutover', Path(__file__).parents[1] / 'scripts/stage-local-cutover.py')
cutover = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cutover)
ID = '00000000-0000-0000-0000-000000000001'

class CutoverTests(unittest.TestCase):
    def package(self, root, scope='History', audio=b'\x01\x00'):
        p = root / scope / ID
        p.mkdir(parents=True)
        (p / 'record.json').write_text(json.dumps({'id': ID}))
        (p / 'script.txt').write_text('test')
        (p / 'audio.pcm').write_bytes(audio)
        return p

    def test_deduplicates_and_preserves_favorite(self):
        with tempfile.TemporaryDirectory() as tmp:
            r = Path(tmp); self.package(r/'a'); self.package(r/'b', 'Favorites')
            result = cutover.stage([r/'a', r/'b'], r/'staged')
            self.assertEqual(result['recordings'], 1)
            self.assertEqual(result['favorites'], 1)
            self.assertTrue((r/'a/History'/ID/'record.json').exists())
            self.assertEqual(cutover.fingerprints(r/'a/History'/ID), cutover.fingerprints(r/'staged/Favorites'/ID))

    def test_conflict_prevents_any_write(self):
        with tempfile.TemporaryDirectory() as tmp:
            r = Path(tmp); self.package(r/'a'); self.package(r/'b', audio=b'\x02\x00')
            with self.assertRaisesRegex(ValueError, 'Conflicting'):
                cutover.stage([r/'a', r/'b'], r/'staged')
            self.assertFalse((r/'staged').exists())

    def test_incomplete_never_becomes_visible_and_destination_not_overwritten(self):
        with tempfile.TemporaryDirectory() as tmp:
            r = Path(tmp); p = self.package(r/'a'); (p/'audio.pcm').unlink()
            result = cutover.stage([r/'a'], r/'staged')
            self.assertEqual(result['recordings'], 0)
            self.assertEqual(result['incompletePackagesSkipped'], 1)
            with self.assertRaisesRegex(ValueError, 'new offline'):
                cutover.stage([r/'a'], r/'staged')

if __name__ == '__main__':
    unittest.main()
