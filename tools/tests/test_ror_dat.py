"""Exercise the DAT parser and catalog entry points without installed game assets."""

import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

IMPORTERS = Path(__file__).resolve().parents[1] / "ror_import"
sys.path.insert(0, str(IMPORTERS))

from ror_dat.schema.graphic import GraphicAttackSound
from ror_dat.version import GameVersion


class RiseOfRomeDatTests(unittest.TestCase):
    def test_graphic_sound_delays_and_ids(self):
        sounds = [(2, 101), (9, -1), (12, 208)]
        source = b"".join(struct.pack("<hh", delay, sound_id) for delay, sound_id in sounds)
        offset, members = GraphicAttackSound().read(source, 0, GameVersion())
        self.assertEqual(offset, len(source))
        self.assertEqual(members[0].name, "sound_props")
        self.assertEqual(
            [(item["sound_delay"].value, item["sound_id"].value) for item in members[0].value],
            sounds,
        )

    def test_standalone_exporters(self):
        scripts = (
            "extract_gamespec.py", "extract_graphics_catalog.py", "extract_object_catalog.py",
            "extract_random_map_catalog.py", "extract_sound_catalog.py", "extract_terrain_catalog.py",
        )
        with tempfile.TemporaryDirectory() as temp:
            isolated = Path(temp)
            shutil.copytree(IMPORTERS / "ror_dat", isolated / "ror_dat")
            for script in scripts:
                shutil.copyfile(IMPORTERS / script, isolated / script)
            for script in scripts:
                with self.subTest(script=script):
                    result = subprocess.run(
                        [sys.executable, "-I", "-S", "-B", str(isolated / script), "--help"],
                        cwd=isolated, capture_output=True, text=True,
                    )
                    self.assertEqual(result.returncode, 0, result.stderr)
