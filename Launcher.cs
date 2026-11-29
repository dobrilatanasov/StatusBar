// StatusBar launcher
// Packs StatusBar.ps1 inside a single .exe. On start it saves the script to
// %LOCALAPPDATA%\StatusBar and runs it with the PowerShell built into Windows
// (hidden window). The script closes itself cleanly when this launcher ends.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("StatusBar")]
[assembly: AssemblyDescription("Transparent system monitor bar (CPU, GPU, RAM, LAN, Disk, Wi-Fi, clock)")]
[assembly: AssemblyProduct("StatusBar")]
[assembly: AssemblyVersion("4.1.0.0")]
[assembly: AssemblyFileVersion("4.1.0.0")]

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            string exePath = asm.Location;

            string dir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "StatusBar");
            Directory.CreateDirectory(dir);
            string ps1 = Path.Combine(dir, "StatusBar.ps1");

            using (Stream s = asm.GetManifestResourceStream("StatusBar.ps1"))
            {
                if (s == null) throw new InvalidOperationException("Embedded script not found.");
                byte[] data = new byte[s.Length];
                int read = 0;
                while (read < data.Length)
                {
                    int n = s.Read(data, read, data.Length - read);
                    if (n <= 0) break;
                    read += n;
                }
                try { File.WriteAllBytes(ps1, data); }
                catch { if (!File.Exists(ps1)) throw; }   // may be locked by a running copy; that's fine
            }

            string psExe = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.System),
                @"WindowsPowerShell\v1.0\powershell.exe");
            if (!File.Exists(psExe)) psExe = "powershell.exe";

            string arguments =
                "-NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -WindowStyle Hidden " +
                "-File \"" + ps1 + "\" -ExePath \"" + exePath + "\" " +
                "-ParentPid " + Process.GetCurrentProcess().Id;

            ProcessStartInfo psi = new ProcessStartInfo(psExe, arguments);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WindowStyle = ProcessWindowStyle.Hidden;

            Process p = Process.Start(psi);
            if (p == null) return 1;
            p.WaitForExit();
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show("StatusBar could not start:\n\n" + ex.Message, "StatusBar",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
