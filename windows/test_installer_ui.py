"""Opt-in native controls test, scoped to a unique, disposable Inno wizard."""
import ctypes as c
from ctypes import wintypes as w
import subprocess
import time


def exercise(case, installer):
    user = c.windll.user32
    send = user.SendMessageW
    send.argtypes = (w.HWND, w.UINT, w.WPARAM, w.LPARAM)
    send.restype = w.LPARAM
    post = user.PostMessageW
    callback = c.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)

    def wait(probe, label):
        until = time.monotonic() + 15
        while time.monotonic() < until:
            value = probe()
            if value:
                return value
            time.sleep(.02)
        raise AssertionError(f"Timed out waiting for {label}")

    def controls(parent):
        items = {}

        @callback
        def visit(handle, _):
            if user.IsWindowVisible(handle):
                kind = c.create_unicode_buffer(80)
                user.GetClassNameW(handle, kind, len(kind))
                if kind.value != "TPanel":
                    text = c.create_unicode_buffer(512)
                    send(handle, 0xD, len(text), c.addressof(text))  # WM_GETTEXT
                    items[kind.value, text.value] = handle
            return True

        user.EnumChildWindows(parent, visit, 0)
        return items

    def height():
        bounds = w.RECT()
        user.GetClientRect(wizard, c.byref(bounds))
        return bounds.bottom

    def button(label):
        return wait(lambda: controls(wizard).get(("TNewButton", label)), label)

    def click(handle):
        case.assertTrue(post(handle, 0xF5, 0, 0))  # BM_CLICK

    def picker(wizard):
        result = []

        @callback
        def visit(handle, _):
            kind = c.create_unicode_buffer(80)
            user.GetClassNameW(handle, kind, len(kind))
            if kind.value == "TSelectFolderForm" and user.IsWindowVisible(handle):
                result.append(handle)
            return True

        user.EnumThreadWindows(user.GetWindowThreadProcessId(wizard, None), visit, 0)
        return next(iter(result), None)

    def browse():
        click(button("Browse..."))
        dialog = wait(lambda: picker(wizard), "folder picker")
        tree = wait(lambda: controls(dialog).get(("TFolderTreeView", "")), "folder tree")
        wait(lambda: ("TNewPathEdit", str(initial / case.name)) in controls(dialog), "selected folder")
        current = send(tree, 0x110A, 9, 0)  # TVM_GETNEXTITEM, TVGN_CARET
        parent = send(tree, 0x110A, 3, current)  # TVGN_PARENT
        case.assertTrue(parent)
        send(tree, 0x110B, 9, parent)  # TVM_SELECTITEM
        case.assertIn(("TNewPathEdit", str(case.root)), controls(dialog))
        click(controls(dialog)["TNewButton", "OK"])
        wait(lambda: not user.IsWindow(dialog), "closing picker")
        wait(lambda: ("TNewPathEdit", str(case.root)) in controls(wizard), "installation path")

    def visible():
        hwnd = user.FindWindowW("TWizardForm", case.name)
        return hwnd if user.IsWindowVisible(hwnd) else None

    initial = case.root / "subfolder"
    initial.mkdir()
    case.root = case.root / case.name
    for cancel in (True, False):
        # A task override opens Inno's native task page before installation.
        tasks = ["/MERGETASKS=!desktopicon"] if cancel else []
        proc = subprocess.Popen([installer, "/CURRENTUSER", "/LANG=english", "/NORESTART",
                                 "/NOCLOSEAPPLICATIONS", "/DIR=" + str(initial / case.name), *tasks],
                                env=case.env)
        try:
            wizard = wait(visible, "test wizard")
            time.sleep(.25)  # Allow the opening fade to finish.
            compact = height()
            click(button("Custom options"))
            wait(lambda: height() > compact, "drawer expansion")
            browse()
            if cancel:
                case.assertIn(("TNewButton", "Hide options"), controls(wizard))
                click(button("&Next"))
                click(button("&Back"))
                wait(lambda: height() == compact and ("TNewButton", "Browse...") not in controls(wizard),
                     "compact wizard after Back")
                case.assertIn(("TNewButton", "Custom options"), controls(wizard))
                click(button("Custom options"))
                wait(lambda: ("TNewPathEdit", str(case.root)) in controls(wizard),
                     "reopened drawer with selected folder")
                post(wizard, 0x10, 0, 0)  # WM_CLOSE
                case.assertEqual(proc.wait(timeout=10), 2)
                case.assertFalse(case.root.exists())
            else:
                for label in ("Desktop shortcut", "Start Menu shortcut"):
                    box = controls(wizard)["TNewCheckBox", label]
                    case.assertEqual(send(box, 0xF0, 0, 0), 1)
                click(controls(wizard)["TNewCheckBox", "Desktop shortcut"])
                click(button("Install Now"))
                click(button("Close"))
                case.assertEqual(proc.wait(timeout=10), 0)
                case.assertFalse((case.root / "desktop").exists())
                case.assertTrue((case.root / "programs" / (case.name + ".lnk")).is_file())
                case.assertTrue((case.root / "venera-v.exe").is_file())
        finally:
            if proc.poll() is None:
                window = user.FindWindowW("TWizardForm", case.name)
                if window:
                    dialog = picker(window)
                    if dialog:
                        post(dialog, 0x10, 0, 0)
                        time.sleep(.2)
                    post(window, 0x10, 0, 0)
                proc.wait(timeout=10)
