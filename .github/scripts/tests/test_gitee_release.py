from pathlib import Path
import sys
import unittest
from unittest.mock import Mock, call

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gitee_release import MARKER, Mirror, render_body


class TextOnlyMirrorTest(unittest.TestCase):
    def setUp(self):
        self.mirror = Mirror("demo/venera", "test-token", "gallhall/venera-v")
        self.release = dict(
            tag_name="v3.6.5",
            draft=False,
            prerelease=False,
            body="## 新增\n\n- 加速下载",
            html_url="https://github.com/gallhall/venera-v/releases/tag/v3.6.5",
        )
        self.previous = dict(tag_name="v3.6.4", body=MARKER + "\n\nold", id=1)
        self.unmanaged = dict(tag_name="v3.6.2", body="manual", id=2)
        self.mirror.request = Mock(side_effect=self.respond)

    def respond(self, method, path, **kwargs):
        if path == "/releases" and method == "GET":
            return [self.previous, self.unmanaged]
        if path == "":
            return {"default_branch": "master"}
        if method == "POST" and path == "/releases":
            return {"id": 3}

    def test_body_contains_marker_notes_and_github_link(self):
        body = render_body(self.release)
        self.assertTrue(body.startswith(MARKER))
        self.assertIn("## 新增\n\n- 加速下载", body)
        self.assertIn("https://github.com/gallhall/venera-v/releases/tag/v3.6.5", body)
        self.assertNotIn("gitee.com", body)

    def test_creates_text_only_release_and_retires_old_managed_release(self):
        self.assertTrue(self.mirror.sync(self.release))
        calls = self.mirror.request.call_args_list
        self.assertEqual(calls[0], call("GET", "/releases", params={"per_page": 100}))
        self.assertEqual(calls[1], call("GET", ""))
        self.assertEqual(calls[2].args, ("POST", "/releases"))
        self.assertIn("https://github.com/gallhall/venera-v/releases/tag/v3.6.5", calls[2].kwargs["json"]["body"])
        self.assertEqual(calls[3], call("DELETE", "/releases/1"))
        self.assertFalse(any("attach_files" in c.args[1] for c in calls))

    def test_updates_existing_managed_release_when_body_changes(self):
        self.previous["tag_name"] = "v3.6.5"
        self.assertTrue(self.mirror.sync(self.release))
        self.assertEqual(
            self.mirror.request.call_args_list[1].args,
            ("PATCH", "/releases/1"),
        )

    def test_skips_patch_when_body_is_already_current(self):
        self.previous["tag_name"] = "v3.6.5"
        self.previous["body"] = render_body(self.release)
        self.assertTrue(self.mirror.sync(self.release))
        self.assertEqual(len(self.mirror.request.call_args_list), 1)

    def test_refuses_to_overwrite_unmanaged_release(self):
        self.unmanaged["tag_name"] = "v3.6.5"
        with self.assertRaises(ValueError):
            self.mirror.sync(self.release)

    def test_skips_superseded_release(self):
        self.previous["tag_name"] = "v3.6.6"
        self.assertFalse(self.mirror.sync(self.release))
        self.assertEqual(len(self.mirror.request.call_args_list), 1)


if __name__ == "__main__":
    unittest.main()
