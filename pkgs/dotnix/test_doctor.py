import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import doctor


class Health(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def test_restore(self):
        stamp = self.root / "last-verify"
        result = self.root / "last-verify-result"
        stamp.touch()
        result.write_text("ok 203 files")
        self.assertTrue(doctor.restore(self.root)[0])
        result.write_text("failed")
        self.assertFalse(doctor.restore(self.root)[0])
        result.write_text("ok 203 files")
        os.utime(stamp, (1, 1))
        self.assertFalse(doctor.restore(self.root)[0])

    def test_disk(self):
        path = self.root / "status.json"
        for passed, errors, ok in [
            (True, 0, True),
            (False, 0, False),
            (True, 1, False),
        ]:
            path.write_text(
                json.dumps(
                    dict(
                        disks=[dict(name="nvme", passed=passed)],
                        scrubs=[dict(path="/", errors=errors)],
                    )
                )
            )
            self.assertEqual(doctor.disks(path)[0], ok)

    def test_unknown_does_not_stop_checks(self):
        rows = doctor.report(
            [
                ("missing", lambda: doctor.disks(self.root / "missing")),
                ("next", lambda: (True, "ok")),
            ]
        )
        self.assertEqual([r["status"] for r in rows], ["unknown", "ok"])

    @patch("doctor.command")
    def test_kernel(self, command):
        command.side_effect = ["", "booted", "GPU reset begin\nring timeout", "", ""]
        self.assertTrue(doctor.incidents(False)[0])
        self.assertFalse(doctor.incidents(False)[0])
        with self.assertRaises(ValueError):
            doctor.incidents(False)


if __name__ == "__main__":
    unittest.main()
