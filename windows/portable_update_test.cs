using System;
using System.Collections.Generic;
using System.IO;
using System.Diagnostics;
using System.Threading;

class PortableTests {
    static void Assert(bool condition, string message) {
        if (!condition) throw new Exception(message);
    }

    static void ExpectFailure(Action action) {
        try { action(); } catch (IOException) { return; }
        throw new Exception("Expected an IO error.");
    }

    static void TestInstall(string root, bool custom, bool failLaunch, bool locked) {
        root = Directory.CreateDirectory(root).FullName;
        var stage = Path.Combine(root, "stage");
        Directory.CreateDirectory(stage);
        File.WriteAllText(Path.Combine(root, "notes.txt"), "personal");
        File.WriteAllText(Path.Combine(root, "one"), "old");
        File.WriteAllText(Path.Combine(root, "two"), "old");
        var files = new List<string> { "one", "new", "two" };
        foreach (var name in files) File.WriteAllText(Path.Combine(stage, name), "next");
        var target = PortableUpdate.Destination(root, "3.6.7");
        Assert((target == root) == custom, "Custom folder rename");
        Action install = () => PortableUpdate.Install(root, target, stage, files, path => {
            Assert(File.ReadAllText(Path.Combine(path, "two")) == "next", "Incomplete install");
            if (failLaunch) throw new IOException("Startup failure");
        });
        if (failLaunch || locked) {
            using (var handle = locked ? File.Open(Path.Combine(root, "two"), FileMode.Open, FileAccess.Read, FileShare.None) : null)
                ExpectFailure(install);
            Assert(File.ReadAllText(Path.Combine(root, "one")) == "old", "Rollback failed");
            Assert(!File.Exists(Path.Combine(root, "new")), "New file left after rollback");
            Assert(File.ReadAllText(Path.Combine(root, "two")) == "old", "Other file lost");
            target = root;
        } else {
            install();
            Assert(File.Exists(Path.Combine(target, "new")), "Missing new file");
        }
        Assert(File.ReadAllText(Path.Combine(target, "notes.txt")) == "personal", "User data lost");
    }

    [STAThread]
    static int Main(string[] args) {
        System.Runtime.CompilerServices.RuntimeHelpers.RunClassConstructor(typeof(PortableUpdate).TypeHandle);
        try {
            if (args.Length == 0) {
                // Stand-in for the new app, launched by the real updater.
                var stage = Environment.GetEnvironmentVariable("VENERA_UPDATE_STAGE");
                File.WriteAllText("started", stage == null ? "restored" : "ok");
                if (stage != null) {
                    if (File.Exists("fail-before-frame")) {
                        Thread.Sleep(4500);
                        return 1;
                    }
                    File.WriteAllText(Path.Combine(stage, "first-frame"), "");
                    Thread.Sleep(600);
                }
                return 0;
            }
            if (args[0] == "parent" || args[0] == "cancel") {
                var proc = Process.Start(new ProcessStartInfo(Path.GetFullPath("..\\work\\portable-update.exe"),
                    Process.GetCurrentProcess().Id + " \"" + args[1] + "\" " + args[2] + " 3.6.7") {
                    WorkingDirectory = Path.GetFullPath("..\\work"), UseShellExecute = false
                });
                for (int i = 0; i < 150; ++i) {
                    if (proc.HasExited) return 2;
                    if (File.Exists("..\\work\\ready")) {
                        if (args[0] == "cancel") {
                            File.WriteAllText("..\\work\\cancel", "");
                            return proc.WaitForExit(5000) ? 0 : 4;
                        }
                        File.WriteAllText("..\\work\\install", "");
                        return 0;
                    }
                    Thread.Sleep(100);
                }
                return 3;
            }
            TestInstall(@"normal\Venera-V-3.6.6-windows", false, false, false);
            TestInstall("custom", true, false, false);
            TestInstall(@"rollback\Venera-V-3.6.6-windows", false, true, false);
            TestInstall("locked", true, false, true);
            Directory.CreateDirectory(@"conflict\Venera-V-3.6.6-windows");
            Directory.CreateDirectory(@"conflict\Venera-V-3.6.7-windows");
            var arm = Directory.CreateDirectory(@"arm\Venera-V-3.6.6-windows-arm64");
            Assert(PortableUpdate.Destination(arm.FullName, "3.6.7") ==
                   Path.Combine(arm.Parent.FullName, "Venera-V-3.6.7-windows-arm64"), "ARM64 folder");
            ExpectFailure(() => PortableUpdate.Destination(Path.GetFullPath(@"conflict\Venera-V-3.6.6-windows"), "3.6.7"));
            // WScript.Shell resolves .lnk paths using the Windows code page.
            // Keep this fixture separate from the Unicode update paths above.
            var links = Directory.CreateDirectory(Path.Combine(args[1], "links")).FullName;
            var linkFile = Path.Combine(Directory.CreateDirectory(Path.Combine(links, "Venera")).FullName, "test.lnk");
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
            dynamic link = shell.CreateShortcut(linkFile);
            link.TargetPath = Path.Combine(links, "venera-v.exe");
            link.WorkingDirectory = links;
            link.Save();
            var next = Directory.CreateDirectory(Path.Combine(args[1], "custom")).FullName;
            PortableUpdate.UpdateLinks(links, links, next, true);
            dynamic updated = shell.CreateShortcut(linkFile);
            Assert(updated.TargetPath == Path.Combine(next, "venera-v.exe"), "Shortcut unchanged");
            Assert(updated.WorkingDirectory == next, "Shortcut working directory unchanged");
            return 0;
        } catch (Exception error) {
            File.WriteAllText("failure.txt", error.ToString());
            return 1;
        }
    }
}
