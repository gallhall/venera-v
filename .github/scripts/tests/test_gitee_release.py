import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, call

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gitee_release import MARKER, Mirror


class MirrorTest(unittest.TestCase):
    def setUp(self):
        self.directory = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.mirror = Mirror("demo/venera", "test-token")
        self.release = dict(tag_name="v3.6.4", draft=False, prerelease=False, assets=[])
        for i in range(11):
            name = f"app-{i}.apk"
            (self.directory / name).write_bytes(b"apk")
            self.release["assets"].append(dict(
                name=name, size=3, digest="sha256:" + hashlib.sha256(b"apk").hexdigest(),
            ))
        self.previous = dict(tag_name="v3.6.3", body=MARKER, id=1)
        self.unmanaged = dict(tag_name="v3.6.2", body="manual", id=2)
        self.mirror.request = Mock(side_effect=self.respond)
        self.mirror.verify = Mock(return_value=True)

    def respond(self, method, path, **kwargs):
        if path == "/releases" and method == "GET":
            return [self.previous, self.unmanaged]
        if path == "":
            return {"default_branch": "main"}
        if method == "POST" and path == "/releases":
            return {"id": 3}
        if method == "GET":
            return []

    def test_cleanup_only_after_verification(self):
        self.mirror.sync(self.release, self.directory)
        self.assertEqual(self.mirror.verify.call_count, 11)
        deletes = [c for c in self.mirror.request.call_args_list if c.args[0] == "DELETE"]
        self.assertEqual(deletes, [call("DELETE", "/releases/1")])

    def test_failed_verification_preserves_previous_release(self):
        self.mirror.verify.return_value = False
        with self.assertRaises(ValueError):
            self.mirror.sync(self.release, self.directory)
        self.assertFalse(any(c.args[0] == "DELETE" for c in self.mirror.request.call_args_list))

    def test_invalid_github_package_aborts_before_writes(self):
        (self.directory / "app-1.apk").write_bytes(b"bad")
        with self.assertRaises(ValueError):
            self.mirror.sync(self.release, self.directory)
        self.assertEqual(self.mirror.request.call_count, 1)

    def test_older_run_leaves_newer_release_alone(self):
        self.previous["tag_name"] = "v3.6.5"
        self.mirror.sync(self.release, self.directory)
        self.assertEqual(self.mirror.request.call_count, 1)
