import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, call, patch

import requests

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

    @patch("gitee_release.requests.request")
    def test_streaming_upload_preserves_filename_and_contents(self, send):
        mirror = Mirror("demo/venera", "test-token")
        send.return_value.status_code = 201
        send.return_value.content = b""

        def consume(*args, **kwargs):
            stream = kwargs["data"]
            body = b"".join(iter(lambda: stream.read(16), b""))
            self.assertEqual(len(body), stream.len)
            self.assertIn(b'filename="app+123.ipa"', body)
            self.assertIn(b"\r\n\r\napk\r\n", body)
            self.assertNotIn(b"test-token", body)
            self.assertFalse(kwargs["allow_redirects"])
            return send.return_value

        send.side_effect = consume
        with (self.directory / "app-0.apk").open("rb") as f:
            mirror.request("POST", "/releases/1/attach_files", files={"file": ("app+123.ipa", f)})
        self.assertNotIn("Content-Type", mirror.headers)

    def test_existing_web_upload_with_build_number_is_reused(self):
        asset = self.release["assets"][0]
        (self.directory / asset["name"]).rename(self.directory / "app+12.ipa")
        asset["name"] = "app+12.ipa"
        self.previous["tag_name"] = self.release["tag_name"]

        def attached(method, path, **kwargs):
            if path.endswith("/attach_files"):
                return [{"name": a["name"].replace("+", " ")} for a in self.release["assets"]]
            return self.respond(method, path, **kwargs)

        self.mirror.request.side_effect = attached
        self.mirror.sync(self.release, self.directory)
        self.assertTrue(all(c.args[0] == "GET" for c in self.mirror.request.call_args_list))

    def test_cleanup_only_after_verification(self):
        self.mirror.sync(self.release, self.directory)
        self.assertEqual(self.mirror.verify.call_count, 11)
        deletes = [c for c in self.mirror.request.call_args_list if c.args[0] == "DELETE"]
        self.assertEqual(deletes, [call("DELETE", "/releases/1")])

    @patch("gitee_release.time.sleep")
    def test_reconcile_completed_upload_after_timeout(self, sleep):
        uploaded = []
        def interrupted(method, path, **kwargs):
            if path.endswith("/attach_files"):
                if method == "GET":
                    return [{"name": name} for name in uploaded]
                uploaded.append(kwargs["files"]["file"][0])
                if kwargs["files"]["file"][0] == "app-0.apk":
                    raise requests.ConnectionError("response interrupted")
                return None
            return self.respond(method, path, **kwargs)

        self.mirror.request.side_effect = interrupted
        self.mirror.sync(self.release, self.directory)
        sleep.assert_called_once_with(5)
        self.assertCountEqual(uploaded, [a["name"] for a in self.release["assets"]])
        self.assertEqual(self.mirror.verify.call_count, 11)

    def test_existing_release_does_not_reupload(self):
        self.previous["tag_name"] = self.release["tag_name"]
        def existing(method, path, **kwargs):
            if path.endswith("/attach_files"):
                return self.release["assets"]
            return self.respond(method, path, **kwargs)

        self.mirror.request.side_effect = existing
        self.mirror.sync(self.release, self.directory)
        self.assertTrue(all(c.args[0] == "GET" for c in self.mirror.request.call_args_list))
        self.assertEqual(self.mirror.verify.call_count, 11)

    def test_other_publisher_finished_after_initial_listing(self):
        self.previous["tag_name"] = self.release["tag_name"]
        listings = iter([[]])

        def concurrent(method, path, **kwargs):
            if path.endswith("/attach_files"):
                return next(listings, self.release["assets"])
            return self.respond(method, path, **kwargs)

        self.mirror.request.side_effect = concurrent
        self.assertTrue(self.mirror.sync(self.release, self.directory))
        self.assertTrue(all(c.args[0] == "GET" for c in self.mirror.request.call_args_list))
        self.assertEqual(self.mirror.verify.call_count, 11)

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
