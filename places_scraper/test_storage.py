import os
import unittest
from unittest.mock import patch

from storage import normalize_storage


class StorageTargetTest(unittest.TestCase):
    def test_defaults_to_cloudflare_d1(self):
        with patch.dict(os.environ, {"PLACES_STORAGE": ""}):
            self.assertEqual(normalize_storage(), "cloudflare")

    def test_rejects_unsupported_storage(self):
        with self.assertRaises(ValueError):
            normalize_storage("legacy")


if __name__ == "__main__":
    unittest.main()
