import hashlib
import json
from pathlib import Path
import tempfile
import unittest

from publish import publish


class PublisherTest(unittest.TestCase):
    def test_only_complete_verified_newer_versions_become_latest(self):
        with tempfile.TemporaryDirectory() as base:
            root = Path(base) / "www"
            source = Path(base) / "source"
            source.mkdir()

            def fixture(tag, body):
                apk = source / f"meow-focus-{tag}-android.apk"
                apk.write_bytes(body)
                checksum = source / (apk.name + ".sha256.txt")
                checksum.write_text(f"{hashlib.sha256(body).hexdigest()}  {apk.name}\n")
                return apk, checksum

            fixture("v1.1.2", b"one")
            result = publish(root, source, "v1.1.2")
            self.assertEqual(result["tag_name"], "v1.1.2")
            self.assertEqual(result["assets"][0]["size"], 3)
            self.assertEqual(publish(root, source, "v1.1.2"), result)
            _, checksum = fixture("v1.1.3", b"two")
            checksum.write_text("bad")
            with self.assertRaises(ValueError):
                publish(root, source, "v1.1.3")
            self.assertEqual(json.loads((root / "latest.json").read_text()), result)
            self.assertFalse((root / "v1.1.3").exists())
            fixture("v1.1.3", b"two")
            publish(root, source, "v1.1.3")
            with self.assertRaises(ValueError):
                publish(root, source, "v1.1.2")
            fixture("v1.1.3", b"rewrite")
            with self.assertRaises(ValueError):
                publish(root, source, "v1.1.3")
            self.assertEqual(json.loads((root / "latest.json").read_text())["tag_name"], "v1.1.3")
            self.assertEqual((root / "v1.1.3" / "meow-focus-v1.1.3-android.apk").read_bytes(), b"two")


if __name__ == "__main__":
    unittest.main()
