import json
import py_compile
import tempfile
import unittest
from pathlib import Path

RELAY_PATH = Path(__file__).resolve().parent / "relay_server.py"


class RelayUnitTests(unittest.TestCase):
    def test_relay_server_compiles_cleanly(self):
        py_compile.compile(str(RELAY_PATH), doraise=True)

    def test_relay_server_has_health_and_meta_handlers(self):
        src = RELAY_PATH.read_text(encoding="utf-8")
        self.assertIn("/health", src)
        self.assertIn("meta.patch", src)
        self.assertIn("meta.get", src)
        self.assertIn("meta.replace", src)


if __name__ == "__main__":
    unittest.main()
