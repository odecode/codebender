"""Exercise provider discovery and selection without credentials or network."""
import io
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from companion import Chat


class CatalogTest(unittest.TestCase):
    @patch.dict(os.environ, {"CODEBENDER_API_KEY": "test", "CODEBENDER_HOST": "openrouter.ai"})
    @patch("companion.urlopen")
    def test_router_only(self, fetch):
        fetch.side_effect = lambda *a, **kw: io.BytesIO(b'{"data":[{"id":"vendor/model:free"}]}')
        chat = Chat(str(Path(__file__).with_name("fake.py").resolve()), Path.cwd())
        router = "openrouter/vendor/model:free"
        self.assertIn(router, chat.list_models()["models"])
        with patch.object(chat, "probe", return_value=(1, "error: sign in")):
            self.assertEqual(chat.list_models()["models"], [router])
        self.assertEqual(chat.choose_model(router), {"model": router})
        with self.assertRaisesRegex(ValueError, "not a selectable"):
            chat.choose_model("openrouter/missing")
        self.assertEqual(chat.model, router)
        fetch.side_effect = OSError("offline")
        self.assertEqual(chat.list_models()["models"], ["chatgpt/alpha", "chatgpt/beta"])


if __name__ == "__main__":
    unittest.main()
