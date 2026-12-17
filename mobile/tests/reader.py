from pathlib import Path
import os
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from companion import briev_files, briev_source, MAX_SOURCE


class ReaderTest(unittest.TestCase):
    def test_project_boundary(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "project"
            (root / "src").mkdir(parents=True)
            file = root / "src/hello.bv"
            file.write_bytes("// café\r\n".encode())
            (root / ".hidden.bv").touch()
            (root / "other.txt").touch()
            (root / "link.bv").symlink_to(file)
            (root / "outside").symlink_to(tmp)
            (Path(tmp) / "secret.bv").touch()
            os.mkfifo(root / "pipe.bv")
            self.assertEqual(briev_files(root), ["src/hello.bv"])
            self.assertEqual(briev_source(root, "src/hello.bv"), "// café\r\n")
            for path in ["../secret.bv", str(file), "link.bv", "outside/secret.bv",
                         ".hidden.bv", "other.txt", "pipe.bv", "gone.bv"]:
                with self.subTest(path=path), self.assertRaises(ValueError):
                    briev_source(root, path)
            for data in [b"x" * (MAX_SOURCE + 1), b"\xff"]:
                file.write_bytes(data)
                with self.assertRaises(ValueError):
                    briev_source(root, "src/hello.bv")


if __name__ == "__main__":
    unittest.main()
