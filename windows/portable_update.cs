using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Windows.Forms;

// Built only into the portable ZIP. Run from a private cache directory so
// neither the updater nor its working directory locks the installation.
internal static class PortableUpdate {
    static PortableUpdate() {
        // The Framework compiler targets the legacy MAX_PATH defaults.
        AppContext.SetSwitch("Switch.System.IO.UseLegacyPathHandling", false);
        AppContext.SetSwitch("Switch.System.IO.BlockLongPaths", false);
    }

    const string App = "venera-v.exe";
    const string Helper = "portable-update.exe";
    static readonly StringComparer Names = StringComparer.OrdinalIgnoreCase;

    static string Extended(string path) {
        if (path.StartsWith(@"\\?\")) return path;
        return path.StartsWith(@"\\") ? @"\\?\UNC\" + path.Substring(2) : @"\\?\" + path;
    }

    internal static string Destination(string root, string version) {
        if (!Regex.IsMatch(version, @"^\d+\.\d+\.\d+\z"))
            throw new InvalidDataException("Invalid release version.");
        var folder = new DirectoryInfo(root);
        if (folder.Parent == null || (folder.Attributes & FileAttributes.ReparsePoint) != 0)
            throw new IOException("Unsupported installation folder.");
        var standard = Regex.Match(folder.Name, @"^Venera-V-\d+\.\d+\.\d+-windows(-arm64)?\z", RegexOptions.IgnoreCase);
        if (!standard.Success) return root;
        var target = Path.Combine(folder.Parent.FullName, "Venera-V-" + version + "-windows" + standard.Groups[1].Value);
        if (Names.Equals(root, target)) return root;
        if (Directory.Exists(target) || File.Exists(target))
            throw new IOException("The destination already exists: " + target);
        return target;
    }

    internal static List<string> Extract(string zip, string digest, string staging) {
        staging = Extended(staging);
        var files = new List<string>();
        using (var stream = File.OpenRead(zip))
        using (var hash = SHA256.Create()) {
            if (!Names.Equals(BitConverter.ToString(hash.ComputeHash(stream)).Replace("-", ""), digest))
                throw new InvalidDataException("Update checksum mismatch.");
            stream.Position = 0;
            using (var archive = new ZipArchive(stream, ZipArchiveMode.Read)) {
                foreach (var entry in archive.Entries) {
                    var name = entry.FullName.Replace('/', '\\');
                    if (name.EndsWith("\\")) continue;
                    if (name.Split('\\').Any(s => s.Length == 0 || s.EndsWith(".") ||
                        s.EndsWith(" ") || s.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0))
                        throw new InvalidDataException("Invalid update path.");
                    var path = Path.Combine(staging, name);
                    Directory.CreateDirectory(Path.GetDirectoryName(path));
                    using (var input = entry.Open())
                    using (var output = File.Open(path, FileMode.CreateNew, FileAccess.Write))
                        input.CopyTo(output);
                    files.Add(name);
                }
            }
        }
        foreach (var required in new [] { App, Helper, "flutter_windows.dll", @"data\app.so" })
            if (!files.Contains(required, Names) || new FileInfo(Path.Combine(staging, required)).Length == 0)
                throw new InvalidDataException("Incomplete update: " + required);
        return files;
    }

    // Never follow a user-created junction into a different directory.
    static void CheckPath(string root, string name) {
        var current = root;
        foreach (var part in name.Split('\\')) {
            current = Path.Combine(current, part);
            try {
                if ((File.GetAttributes(current) & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("Cannot replace linked path: " + current);
            } catch (FileNotFoundException) { break; }
              catch (DirectoryNotFoundException) { break; }
        }
    }

    internal static void Install(string root, string target, string staging,
                                 List<string> files, Action<string> launch) {
        var undo = new Stack<Action>();
        var backupName = ".old-" + Guid.NewGuid().ToString("N").Substring(0, 8);
        var source = Path.Combine(Extended(target), Path.GetFileName(staging));
        var backup = Path.Combine(source, backupName);
        try {
            if (root != target) {
                Directory.Move(root, target);
                undo.Push(() => Directory.Move(target, root));
            }
            Directory.CreateDirectory(backup);
            foreach (var name in files) {
                CheckPath(Extended(target), name);
                var dest = Path.Combine(Extended(target), name);
                if (File.Exists(dest)) {
                    var old = Path.Combine(backup, name);
                    Directory.CreateDirectory(Path.GetDirectoryName(old));
                    File.Move(dest, old);
                    undo.Push(() => File.Move(old, dest));
                }
                Directory.CreateDirectory(Path.GetDirectoryName(dest));
                File.Move(Path.Combine(source, name), dest);
                undo.Push(() => File.Delete(dest));
            }
            launch(target);
        } catch (TimeoutException) {
            // Never replace files under a still-running process.
            throw new TimeoutException("Startup was not confirmed. Recovery files: " + backup);
        } catch (Exception error) {
            var failures = new List<Exception> { error };
            while (undo.Count > 0) {
                try { undo.Pop()(); } catch (Exception e) { failures.Add(e); }
            }
            if (failures.Count > 1)
                throw new AggregateException("Recovery files: " + (Directory.Exists(backup) ? backup : Path.Combine(staging, backupName)), failures);
            throw;
        }
    }

    static void Launch(string folder, string stage = null) {
        var start = new ProcessStartInfo(Path.Combine(folder, App)) {
            WorkingDirectory = folder, UseShellExecute = false
        };
        if (stage != null) start.EnvironmentVariables["VENERA_UPDATE_STAGE"] = stage;
        using (var app = Process.Start(start)) {
            if (app == null) throw new IOException("Could not start Venera-V.");
            if (stage == null) return;
            var marker = Path.Combine(folder, stage, "first-frame");
            var timer = Stopwatch.StartNew();
            while (!File.Exists(marker)) {
                if (app.WaitForExit(200))
                    throw new IOException("The application exited during startup.");
                if (timer.Elapsed.TotalSeconds >= 90) throw new TimeoutException();
            }
        }
    }

    static IEnumerable<string> LinkFiles(string directory, bool recursive) {
        string[] files, children;
        try {
            files = Directory.GetFiles(directory, "*.lnk");
            children = recursive ? Directory.GetDirectories(directory) : new string[0];
        } catch (Exception) { yield break; }
        foreach (var file in files) yield return file;
        foreach (var child in children) {
            try {
                if ((File.GetAttributes(child) & FileAttributes.ReparsePoint) != 0) continue;
            } catch (Exception) { continue; }
            foreach (var file in LinkFiles(child, true)) yield return file;
        }
    }

    internal static void UpdateLinks(string directory, string root, string target, bool recursive = false) {
        if (String.IsNullOrEmpty(directory) || !Directory.Exists(directory)) return;
        dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
        foreach (var file in LinkFiles(directory, recursive)) {
            try {
                dynamic link = shell.CreateShortcut(file);
                var before = Path.Combine(root, App);
                if (!Names.Equals((string)link.TargetPath, before)) continue;
                link.TargetPath = Path.Combine(target, App);
                if (Names.Equals((string)link.WorkingDirectory, root)) link.WorkingDirectory = target;
                string icon = link.IconLocation;
                if (icon.StartsWith(before + ",", StringComparison.OrdinalIgnoreCase))
                    link.IconLocation = Path.Combine(target, App) + icon.Substring(before.Length);
                link.Save();
            } catch (Exception) { /* A read-only shortcut must not undo an update. */ }
        }
    }

    [STAThread]
    static int Main(string[] args) {
        if (args.Length != 4) return 1;
        var work = AppDomain.CurrentDomain.BaseDirectory;
        string staging = null;
        bool exited = false;
        string root = null;
        try {
            using (var parent = Process.GetProcessById(int.Parse(args[0]))) {
                var exe = parent.MainModule.FileName;
                if (!Names.Equals(Path.GetFileName(exe), App)) throw new IOException("Not a Venera-V process.");
                root = Path.GetDirectoryName(exe);
                if (Directory.GetFiles(root, "unins???.dat").Length != 0)
                    throw new IOException("Use the Windows installer.");
                var target = Destination(root, args[3]);
                staging = Path.Combine(root, ".venera-update-" + Guid.NewGuid().ToString("N").Substring(0, 16));
                Directory.CreateDirectory(staging);
                var files = Extract(args[1], args[2], staging);
                File.WriteAllText(Path.Combine(work, "ready"), "");
                while (!parent.WaitForExit(250)) {
                    if (File.Exists(Path.Combine(work, "cancel"))) return 1;
                }
                if (!File.Exists(Path.Combine(work, "install"))) return 1;
                exited = true;
                var moved = Path.Combine(target, Path.GetFileName(staging));
                Install(root, target, staging, files, folder => Launch(folder, Path.GetFileName(moved)));
                staging = moved;
                if (root != target) {
#if !TEST
                    foreach (var dir in new [] { Environment.SpecialFolder.DesktopDirectory,
                        Environment.SpecialFolder.Programs, Environment.SpecialFolder.Startup }) {
                        try { UpdateLinks(Environment.GetFolderPath(dir), root, target, dir == Environment.SpecialFolder.Programs); }
                        catch (Exception) { /* COM may be disabled. */ }
                    }
#endif
                }
            }
            return 0;
        } catch (Exception e) {
            if (e is AggregateException || e is TimeoutException) staging = null;
            try {
                var temp = Path.Combine(work, "error.tmp");
                File.WriteAllText(temp, e is InvalidDataException ? "invalid" : e.ToString());
                File.Move(temp, Path.Combine(work, "error"));
            } catch (Exception) { /* Reporting must not prevent restarting the old app. */ }
            if (exited) {
                if (staging != null) {
                    try { Launch(root); } catch (Exception) { }
                }
#if !TEST
                MessageBox.Show(e.Message, "Venera-V update", MessageBoxButtons.OK, MessageBoxIcon.Error);
#endif
            }
            return 1;
        } finally {
            if (staging != null) {
                try { Directory.Delete(Extended(staging), true); } catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }
    }
}
