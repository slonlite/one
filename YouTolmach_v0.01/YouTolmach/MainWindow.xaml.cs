using System.Diagnostics;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;

namespace YouTolmach;

public partial class MainWindow : Window
{
    private readonly string _baseDir = AppContext.BaseDirectory;
    private bool _busy;

    public MainWindow()
    {
        InitializeComponent();
        Log("YouTolmach v0.01 запущен.");
        Log("Этап 1: интерфейс и базовая проверка видеопроцесса.");
        Log("Распознавание, перевод и TTS будут подключены отдельными модулями.");
    }

    private string ToolPath(string name) => Path.Combine(_baseDir, name);

    private void Log(string message)
    {
        Dispatcher.Invoke(() =>
        {
            LogBox.AppendText($"[{DateTime.Now:HH:mm:ss}] {message}{Environment.NewLine}");
            LogBox.ScrollToEnd();
        });
    }

    private async Task<(int ExitCode, string Output)> RunToolAsync(string exe, string args)
    {
        if (!File.Exists(exe)) throw new FileNotFoundException("Не найден инструмент: " + exe);
        var psi = new ProcessStartInfo(exe, args)
        {
            WorkingDirectory = _baseDir,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true
        };
        using var process = new Process { StartInfo = psi };
        process.Start();
        var stdout = process.StandardOutput.ReadToEndAsync();
        var stderr = process.StandardError.ReadToEndAsync();
        await process.WaitForExitAsync();
        return (process.ExitCode, (await stdout) + Environment.NewLine + (await stderr));
    }

    private string GetUrl()
    {
        var url = UrlBox.Text.Trim();
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            (uri.Host != "youtube.com" && !uri.Host.EndsWith(".youtube.com") &&
             uri.Host != "youtu.be" && !uri.Host.EndsWith(".youtu.be")))
            throw new InvalidOperationException("Введите корректную ссылку YouTube.");
        return url;
    }

    private async void ToolsButton_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            foreach (var tool in new[] { "yt-dlp.exe", "ffmpeg.exe" })
            {
                var path = ToolPath(tool);
                Log(File.Exists(path) ? $"Найден {tool}" : $"Не найден {tool} — поместите его рядом с EXE.");
            }
        }
        catch (Exception ex) { Log("Ошибка: " + ex.Message); }
    }

    private async void InfoButton_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) return;
        try
        {
            var url = GetUrl();
            _busy = true; InfoButton.IsEnabled = false;
            StatusText.Text = "Получение информации…";
            var result = await RunToolAsync(ToolPath("yt-dlp.exe"), $"--no-warnings --dump-single-json --skip-download \"{url}\"");
            if (result.ExitCode != 0) throw new Exception(result.Output);
            using var doc = JsonDocument.Parse(result.Output);
            var r = doc.RootElement;
            var title = r.TryGetProperty("title", out var t) ? t.GetString() : "(без названия)";
            var duration = r.TryGetProperty("duration", out var d) ? d.ToString() : "?";
            Log($"Видео: {title}");
            Log($"Продолжительность (сек): {duration}");
            StatusText.Text = "Информация получена.";
        }
        catch (Exception ex) { Log("Ошибка: " + ex.Message); StatusText.Text = "Ошибка."; }
        finally { _busy = false; InfoButton.IsEnabled = true; }
    }

    private async void DownloadButton_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) return;
        try
        {
            var url = GetUrl();
            var toolsDir = _baseDir;
            if (!File.Exists(ToolPath("yt-dlp.exe"))) throw new FileNotFoundException("Положите yt-dlp.exe рядом с YouTolmach.exe.");
            if (!File.Exists(ToolPath("ffmpeg.exe"))) throw new FileNotFoundException("Положите ffmpeg.exe рядом с YouTolmach.exe.");
            _busy = true; DownloadButton.IsEnabled = false;
            var temp = Path.Combine(_baseDir, "Temp");
            var output = Path.Combine(_baseDir, "Output");
            Directory.CreateDirectory(temp); Directory.CreateDirectory(output);
            var template = Path.Combine(temp, "%(title).150B_%(id)s.%(ext)s");
            StatusText.Text = "Загрузка исходных потоков…";
            Log("Начинаю загрузку исходного видео и аудио.");
            var dl = await RunToolAsync(ToolPath("yt-dlp.exe"),
                $"--no-warnings --no-playlist -f \"bv*+ba/b\" --merge-output-format mkv -o \"{template}\" \"{url}\"");
            Log(dl.Output);
            if (dl.ExitCode != 0) throw new Exception("yt-dlp завершился с кодом " + dl.ExitCode);
            Log("Исходник загружен. Переводная дорожка пока не создана.");
            StatusText.Text = "Исходник загружен. Следующий этап — перевод и озвучка.";
        }
        catch (Exception ex) { Log("Ошибка: " + ex.Message); StatusText.Text = "Ошибка."; }
        finally { _busy = false; DownloadButton.IsEnabled = true; }
    }
}
