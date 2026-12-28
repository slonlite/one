using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Forms;

internal static class Program
{
    private const string ScriptUrl = "https://raw.githubusercontent.com/slonlite/one/6ea82d12c219781e95525fcfe14afcf7da204923/2/YouTolmach_Developer_Kit/Bootstrapper/INSTALL_PORTABLE.ps1";
    private const string ManifestUrl = "https://raw.githubusercontent.com/slonlite/one/6ea82d12c219781e95525fcfe14afcf7da204923/2/YouTolmach_Developer_Kit/Bootstrapper/manifest.release.json";
    private const string ManifestSha256 = "22ad1dfcd0963000520a17f5cbae056cc504ff500ce22b3ba9a427a7331af058";
    private const string ScriptSha256 = "__SCRIPT_SHA256__";

    [STAThread]
    private static int Main()
    {
        ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);

        using (var dialog = new FolderBrowserDialog())
        {
            dialog.Description = "Выберите папку для установки YouTolmach Portable";
            dialog.ShowNewFolderButton = true;
            dialog.SelectedPath = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
                "YouTolmach_Portable");

            if (dialog.ShowDialog() != DialogResult.OK) return 0;
            string target = Path.GetFullPath(dialog.SelectedPath);

            if (Directory.Exists(target) && Directory.GetFileSystemEntries(target).Length > 0)
            {
                MessageBox.Show("Выберите пустую или новую папку. Существующие файлы не будут затронуты.",
                    "YouTolmach Setup", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return 2;
            }

            string script = Path.Combine(Path.GetTempPath(), "YouTolmach_INSTALL_PORTABLE.ps1");
            try
            {
                using (var wc = new WebClient())
                {
                    wc.Headers[HttpRequestHeader.UserAgent] = "YouTolmach-Setup/0.5.0";
                    wc.DownloadFile(ScriptUrl, script);
                }

                string actual;
                using (var sha = SHA256.Create())
                using (var stream = File.OpenRead(script))
                    actual = BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant();

                if (!String.Equals(actual, ScriptSha256, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("Проверка SHA-256 установочного сценария не пройдена.");

                string args = "-NoProfile -ExecutionPolicy Bypass -File " + Quote(script)
                    + " -ManifestUrl " + Quote(ManifestUrl)
                    + " -ManifestSha256 " + Quote(ManifestSha256)
                    + " -InstallDirectory " + Quote(target);

                var psi = new ProcessStartInfo("powershell.exe", args);
                psi.UseShellExecute = true;
                psi.WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
                using (var process = Process.Start(psi))
                {
                    process.WaitForExit();
                    if (process.ExitCode != 0)
                    {
                        MessageBox.Show("Установка завершилась с ошибкой. Проверьте окно PowerShell.",
                            "YouTolmach Setup", MessageBoxButtons.OK, MessageBoxIcon.Error);
                        return process.ExitCode;
                    }
                }

                string app = Path.Combine(target, "YouTolmach.exe");
                if (File.Exists(app))
                {
                    Process.Start(new ProcessStartInfo(app) { WorkingDirectory = target });
                    MessageBox.Show("YouTolmach установлен и запущен.", "YouTolmach Setup",
                        MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return 0;
                }
                throw new FileNotFoundException("После установки не найден YouTolmach.exe.", app);
            }
            catch (Exception ex)
            {
                MessageBox.Show(ex.Message, "YouTolmach Setup", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
            finally
            {
                try { if (File.Exists(script)) File.Delete(script); } catch { }
            }
        }
    }

    private static string Quote(string value)
    {
        return "\"" + value.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
    }
}
