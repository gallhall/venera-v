import base64
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, call, patch

import requests

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gitee_release import MARKER, Mirror, render_body, rewrite_readme_for_gitee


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

    def test_rewrite_readme_links_for_gitee(self):
        raw = (
            '<img src="assets/app_icon.png"><img src=".github/logo.png">'
            '<a href="doc/readme/zh-home.png">图</a>'
            '[English](README.en.md) [License](LICENSE) [Doc](doc/js_api.md) '
            '[Dot](.github/workflows/main.yml) [Rel](./doc/faq.md) '
            '[Local](./README.md) [External](//example.com/path) '
            '[Anchor](#快速上手) [Ext](https://example.com)'
        )
        out = rewrite_readme_for_gitee(raw, "gallhall/venera-v")
        self.assertIn('src="https://cdn.jsdelivr.net/gh/gallhall/venera-v@master/assets/app_icon.png"', out)
        self.assertIn('href="https://cdn.jsdelivr.net/gh/gallhall/venera-v@master/doc/readme/zh-home.png"', out)
        self.assertIn('src="https://cdn.jsdelivr.net/gh/gallhall/venera-v@master/.github/logo.png"', out)
        self.assertIn('[English](README.en.md)', out)
        self.assertIn('[License](https://github.com/gallhall/venera-v/blob/master/LICENSE)', out)
        self.assertIn('[Doc](https://github.com/gallhall/venera-v/blob/master/doc/js_api.md)', out)
        self.assertIn('[Dot](https://github.com/gallhall/venera-v/blob/master/.github/workflows/main.yml)', out)
        self.assertIn('[Rel](https://github.com/gallhall/venera-v/blob/master/doc/faq.md)', out)
        self.assertIn('[Local](./README.md) [External](//example.com/path)', out)
        self.assertIn('[Anchor](#快速上手)', out)
        self.assertIn('[Ext](https://example.com)', out)

    def test_screenshot_only_change_updates_both_image_and_click_target(self):
        raw = '<a href="doc/readme/zh-home.png"><img src="doc/readme/zh-home.png"></a> [Doc](doc/faq.md)'
        old = rewrite_readme_for_gitee(raw, asset_ref="a" * 40)
        new = rewrite_readme_for_gitee(raw, asset_ref="b" * 40)
        self.assertNotEqual(old, new)
        self.assertEqual(new.count("@" + "b" * 40 + "/doc/readme/zh-home.png"), 2)
        self.assertIn("/blob/master/doc/faq.md", new)

    def test_markdown_screenshots_use_pinned_urls_for_preview_and_full_size(self):
        raw = (
            '![首页](./doc/readme/zh-home.png "首页") '
            '[![Reader](doc/readme/en-page.png)](./doc/readme/en-page.png#full) '
            '[![Badge](https://img.shields.io/example)](LICENSE) '
            '[English](README.en.md) ![External](//example.com/icon.png)'
        )
        for ref in ("a" * 40, "b" * 40):
            cdn = f"https://cdn.jsdelivr.net/gh/gallhall/venera-v@{ref}/doc/readme/"
            self.assertEqual(
                rewrite_readme_for_gitee(raw, asset_ref=ref),
                f'![首页]({cdn}zh-home.png "首页") '
                f'[![Reader]({cdn}en-page.png)]({cdn}en-page.png#full) '
                '[![Badge](https://img.shields.io/example)](https://github.com/gallhall/venera-v/blob/master/LICENSE) '
                '[English](README.en.md) ![External](//example.com/icon.png)',
            )

    @patch("gitee_release.time.sleep")
    def test_readmes_only_rechecks_after_timeout_without_touching_releases(self, sleep):
        self.mirror.asset_ref = "b" * 40
        contents = {}
        writes = []

        def respond(method, path, **kwargs):
            if path == "":
                return {"default_branch": "main"}
            self.assertIn(path, ("/contents/README.md", "/contents/README.en.md"))
            if method == "GET":
                self.assertEqual(kwargs["params"]["ref"], "main")
                return {"sha": "old", "content": contents.get(path, "b2xk")}
            self.assertEqual(method, "PUT")
            self.assertEqual(kwargs["json"]["branch"], "main")
            writes.append(path)
            contents[path] = kwargs["json"]["content"]
            if len(writes) == 1:
                raise requests.Timeout()

        self.mirror.request.side_effect = respond
        with tempfile.TemporaryDirectory() as tmp:
            for filename in ("README.md", "README.en.md"):
                (Path(tmp) / filename).write_text('<img src="assets/app_icon.png">', encoding="utf-8")
            self.mirror.sync_readmes_only(tmp)
            self.mirror.sync_readmes_only(tmp)
        sleep.assert_called_once()
        self.assertEqual(writes, ["/contents/README.md", "/contents/README.en.md"])
        for content in contents.values():
            self.assertIn("@" + "b" * 40 + "/assets/app_icon.png", base64.b64decode(content).decode())

    @patch("gitee_release.time.sleep")
    def test_readmes_only_reports_persistent_failure(self, sleep):
        self.mirror.request.side_effect = requests.ConnectionError()
        with self.assertRaises(requests.ConnectionError):
            self.mirror.sync_readmes_only(".")
        self.assertEqual(self.mirror.request.call_count, 3)
        self.assertEqual(sleep.call_args_list, [call(5), call(10)])

    def test_syncs_readmes_when_changed_and_skips_when_current(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "README.md").write_text("# 首页", encoding="utf-8")
            (root / "README.en.md").write_text("# Home", encoding="utf-8")
            unchanged = base64.b64encode(b"# Home").decode("ascii")

            def respond(method, path, **kwargs):
                if path == "/contents/README.md" and method == "GET":
                    return {"sha": "old-sha", "content": base64.b64encode(b"template").decode("ascii")}
                if path == "/contents/README.en.md" and method == "GET":
                    return {"sha": "same-sha", "content": unchanged}
                return self.respond(method, path, **kwargs)

            self.mirror.request.side_effect = respond
            self.assertTrue(self.mirror.sync(self.release, repo_root=root))
            puts = [c for c in self.mirror.request.call_args_list if c.args[0] == "PUT"]
            self.assertEqual(len(puts), 1)
            self.assertEqual(puts[0].args[1], "/contents/README.md")
            self.assertEqual(puts[0].kwargs["json"]["sha"], "old-sha")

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
