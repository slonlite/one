using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.ComponentModel;
using Microsoft.Win32;

namespace YouTolmach;

public partial class MainWindow : Window
{
    private readonly string root = AppContext.BaseDirectory;
    private bool busy;
    private string? selectedWhisperModel;
    private string selectedVoiceId = "ru_RU-ruslan-medium";
    private string outputDir = "";
    private static readonly Regex DlProgress = new(@"\[download\]\s+(?<p>\d+(?:\.\d+)?)%.*?(?:at\s+(?<speed>[^ ]+))?.*?(?:ETA\s+(?<eta>[^ ]+))?", RegexOptions.Compiled);

    public MainWindow()
    {
        InitializeComponent(); outputDir = Path.Combine(root, "Output");
        VolumeSlider.ValueChanged += (_, _) => VolumeLabel.Text = $"{VolumeSlider.Value:0}%";
        SourceLangBox.ItemsSource = SourceLanguage.All;
        SourceLangBox.SelectedIndex = 0;
        LoadVoicePreference();
        PopulateVoiceBox();
        CleanupStaleTemp();
        Log($"YouTolmach {CurrentAppVersion} запущен.");
        Log("Локальная обработка: Whisper/TinyASR/Parakeet → Bergamot/OPUS-MT → Piper/Silero → FFmpeg.");
    }


    private string UserSettingsPath => Path.Combine(root, "Settings", "user-settings.json");

    private sealed record Voice(string Id, string Engine, string Model, string Speaker = "", string Sha256 = "", bool Accent = false);

    private string SileroRoot => Path.Combine(root, "Tools", "Silero");

    private void LoadVoicePreference()
    {
        try
        {
            if (!File.Exists(UserSettingsPath)) return;
            using var doc = JsonDocument.Parse(File.ReadAllText(UserSettingsPath));
            // piperVoiceId — имя настройки из версии 0.5.x
            if ((doc.RootElement.TryGetProperty("voiceId", out var value) || doc.RootElement.TryGetProperty("piperVoiceId", out value)) &&
                value.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(value.GetString()))
                selectedVoiceId = value.GetString()!;
        }
        catch (Exception ex) { Log("Не удалось прочитать настройки голоса: " + ex.Message); }
    }

    private void SaveVoicePreference()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(UserSettingsPath)!);
            var json = JsonSerializer.Serialize(new { voiceId = selectedVoiceId }, new JsonSerializerOptions { WriteIndented = true });
            var temp = UserSettingsPath + ".tmp";
            File.WriteAllText(temp, json, new System.Text.UTF8Encoding(false));
            File.Move(temp, UserSettingsPath, true);
        }
        catch (Exception ex) { Log("Не удалось сохранить выбор голоса: " + ex.Message); }
    }

    private void PopulateVoiceBox()
    {
        var wanted = selectedVoiceId;
        var items = new List<ComboBoxItem>();
        var directory = Path.Combine(root, "Models", "Piper");
        if (Directory.Exists(directory))
        {
            foreach (var model in Directory.EnumerateFiles(directory, "ru_RU-*-medium*.onnx", SearchOption.AllDirectories)
                         .OrderBy(x => x, StringComparer.OrdinalIgnoreCase))
            {
                var id = Path.GetFileNameWithoutExtension(model);
                var displayName = id switch
                {
                    "ru_RU-ruslan-medium" => "Ruslan · мужской · medium",
                    "ru_RU-denis-medium" => "Denis · мужской · medium",
                    "ru_RU-dmitri-medium" => "Dmitri · мужской · medium",
                    "ru_RU-irina-medium" => "Irina · женский · medium",
                    "ru_RU-mari-medium_epoch5699" => "Mari · женский · medium",
                    _ => id
                };
                if (File.Exists(model + ".json"))
                    items.Add(new ComboBoxItem { Content = "Piper · " + displayName, Tag = new Voice(id, "piper", model) });
            }
        }

        try
        {
            var list = Path.Combine(SileroRoot, "voices.json");
            if (File.Exists(list))
            {
                using var doc = JsonDocument.Parse(File.ReadAllText(list));
                foreach (var v in doc.RootElement.EnumerateArray())
                {
                    var speaker = v.GetProperty("speaker").GetString()!;
                    var label = v.GetProperty("label").GetString()!;
                    var voice = new Voice($"silero-{label}-{speaker}", "silero",
                        Path.Combine(SileroRoot, "models", v.GetProperty("model").GetString()!), speaker,
                        v.GetProperty("sha256").GetString()!, v.GetProperty("accent").GetBoolean());
                    items.Add(new ComboBoxItem { Content = $"Silero {label} · {speaker}", Tag = voice });
                }
            }
        }
        catch (Exception ex) { Log("Не удалось прочитать список голосов Silero: " + ex.Message); }

        VoiceBoxItems(items, wanted);
        if (PiperVoiceBox.SelectedItem == null)
            Log("Не найдены русские голоса. Установите голос через «Модели и компоненты…».");
    }

    private void VoiceBoxItems(List<ComboBoxItem> items, string wanted)
    {
        PiperVoiceBox.SelectionChanged -= PiperVoiceBox_SelectionChanged;
        PiperVoiceBox.Items.Clear();
        foreach (var item in items) PiperVoiceBox.Items.Add(item);
        PiperVoiceBox.SelectedItem = items.FirstOrDefault(x => ((Voice)x.Tag).Id.Equals(wanted, StringComparison.OrdinalIgnoreCase))
            ?? items.FirstOrDefault();
        PiperVoiceBox.SelectionChanged += PiperVoiceBox_SelectionChanged;
        if (PiperVoiceBox.SelectedItem is ComboBoxItem selected) Log("Голос: " + selected.Content);
    }

    private void PiperVoiceBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (PiperVoiceBox.SelectedItem is not ComboBoxItem selected || selected.Tag is not Voice voice) return;
        selectedVoiceId = voice.Id;
        SaveVoicePreference();
        Log("Выбран голос: " + selected.Content);
    }

    private Voice ResolveVoice()
    {
        if (PiperVoiceBox.SelectedItem is ComboBoxItem { Tag: Voice voice } && File.Exists(voice.Model) &&
            (voice.Engine != "piper" || File.Exists(voice.Model + ".json")))
            return voice;
        throw new FileNotFoundException("Выбранный голос не найден. Установите голос через менеджер компонентов.");
    }

    private string FindTool(params string[] names)
    {
        foreach (var n in names)
        {
            var p = Path.Combine(root, "Tools", n); if (File.Exists(p)) return p;
            p = Path.Combine(root, n); if (File.Exists(p)) return p;
        }
        throw new FileNotFoundException("Не найден инструмент: " + string.Join(" / ", names));
    }

    private string FindPiper()
    {
        var candidates = new[]
        {
            Path.Combine(root, "Tools", "PiperCpp", "piper_exe.exe"),
            Path.Combine(root, "Tools", "piper_exe.exe"),
            Path.Combine(root, "piper_exe.exe")
        };

        return candidates.FirstOrDefault(File.Exists)
            ?? throw new FileNotFoundException(
                "Не найден Piper C++ v1.9.2 (piper_exe.exe)." +
                Environment.NewLine +
                "Скопируйте всё содержимое папки PiperCpp_v1.9.2\\bin в:" +
                Environment.NewLine +
                Path.Combine(root, "Tools", "PiperCpp"));
    }
    private void Log(string s) => Dispatcher.Invoke(() =>
    {
        var viewer = FindVisualChild<ScrollViewer>(LogBox);
        var wasAtBottom = viewer == null || viewer.ScrollableHeight - viewer.VerticalOffset <= 24;
        LogBox.AppendText($"[{DateTime.Now:HH:mm:ss}] {s}{Environment.NewLine}");
        if (wasAtBottom) LogBox.ScrollToEnd();
    });

    private static T? FindVisualChild<T>(DependencyObject parent) where T : DependencyObject
    {
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(parent); i++)
        {
            var child = VisualTreeHelper.GetChild(parent, i);
            if (child is T found) return found;
            var nested = FindVisualChild<T>(child);
            if (nested != null) return nested;
        }
        return null;
    }

    private string ResolveWhisperModel()
    {
        if (!string.IsNullOrWhiteSpace(selectedWhisperModel) && File.Exists(selectedWhisperModel))
            return selectedWhisperModel;

        var file = WhisperBox.SelectedIndex switch
        {
            1 => "ggml-small.bin",
            2 => "ggml-medium.bin",
            3 => "ggml-large-v3.bin",
            _ => "ggml-base.bin"
        };
        var candidates = new[]
        {
            Path.Combine(root, "Models", file),
            Path.Combine(root, "Models", "whisper", file),
            Path.Combine(root, "Models", "Whisper", file)
        };
        return candidates.FirstOrDefault(File.Exists)
            ?? throw new FileNotFoundException(
                $"Не найдена модель Whisper: {file}{Environment.NewLine}{Environment.NewLine}" +
                $"Поместите файл сюда:{Environment.NewLine}{Path.Combine(root, "Models", file)}" +
                $"{Environment.NewLine}{Environment.NewLine}Либо нажмите «Обзор…» рядом с выбором модели и укажите файл ggml-*.bin.");
    }

    private void BrowseWhisperModel_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog
        {
            Title = "Выберите модель Whisper",
            Filter = "Модели Whisper (*.bin)|*.bin|Все файлы (*.*)|*.*",
            CheckFileExists = true
        };
        if (dialog.ShowDialog(this) == true)
        {
            selectedWhisperModel = dialog.FileName;
            Log("Выбрана модель Whisper: " + selectedWhisperModel);
        }
    }
    private void SetProgress(double value, string stage, string eta = "—") => Dispatcher.Invoke(() => { Progress.Value = Math.Clamp(value, 0, 100); PercentText.Text = $"{Progress.Value:0.0}%"; StageText.Text = stage; EtaText.Text = "Осталось: " + eta; StatusText.Text = stage; });
    private static bool IsYouTubeLink(string text) =>
        Uri.TryCreate(text, UriKind.Absolute, out var x) && (x.Scheme == "https" || x.Scheme == "http") &&
        (x.Host == "youtu.be" || x.Host == "youtube.com" || x.Host.EndsWith(".youtube.com", StringComparison.OrdinalIgnoreCase));

    /// <summary>All links from the input box; one bad link stops the queue before it starts.</summary>
    private List<string> GetUrls()
    {
        var urls = UrlBox.Text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Distinct().ToList();
        if (urls.Count == 0) throw new InvalidOperationException("Введите ссылку YouTube.");
        if (urls.FirstOrDefault(u => !IsYouTubeLink(u)) is { } bad)
            throw new InvalidOperationException("Это не ссылка YouTube: " + bad);
        return urls;
    }

    private string GetUrl() => GetUrls()[0];
    private async Task<(int Code,string Text)> RunAsync(string exe, IEnumerable<string> args, Action<string>? line = null)
    {
        if (!File.Exists(exe)) throw new FileNotFoundException("Не найден файл", exe);
        var psi = new ProcessStartInfo(exe) { WorkingDirectory = root, UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true, StandardOutputEncoding = System.Text.Encoding.UTF8, StandardErrorEncoding = System.Text.Encoding.UTF8 };
        foreach (var a in args) psi.ArgumentList.Add(a);
        using var p = new Process { StartInfo = psi }; var all = new List<string>(); p.OutputDataReceived += (_,e)=>{ if(e.Data!=null){lock(all)all.Add(e.Data); line?.Invoke(e.Data);} }; p.ErrorDataReceived += (_,e)=>{ if(e.Data!=null){lock(all)all.Add(e.Data); line?.Invoke(e.Data);} };
        p.Start(); p.BeginOutputReadLine(); p.BeginErrorReadLine(); await p.WaitForExitAsync(); return (p.ExitCode,string.Join(Environment.NewLine,all));
    }
    private List<string> YtArgs(string url, bool metadata)
    {
        var a = new List<string> { "--no-warnings", "--no-playlist", "--newline" };
        var browser = (BrowserBox.SelectedItem as ComboBoxItem)?.Content?.ToString() ?? "Opera";
        if (browser != "Без cookies")
        {
            var b = browser switch
            {
                "Opera GX" => "opera_gx",
                "Chrome" => "chrome",
                "Edge" => "edge",
                "Firefox" => "firefox",
                _ => "opera"
            };
            a.Add("--cookies-from-browser");
            a.Add(b);
        }

        a.AddRange(new[] { "--remote-components", "ejs:github", "--js-runtimes", "deno" });
        a.Add("--no-mtime"); // дата файла = время загрузки, а не публикации ролика
        if (metadata)
        {
            a.AddRange(new[] { "--dump-single-json", "--skip-download" });
        }
        else
        {
            var qualityIndex = QualityBox.SelectedIndex;
            string format = qualityIndex switch
            {
                1 => "bv*[height<=2160]+ba/b[height<=2160]",
                2 => "bv*[height<=1440]+ba/b[height<=1440]",
                3 => "bv*[height<=1080]+ba/b[height<=1080]",
                4 => "bv*[height<=720]+ba/b[height<=720]",
                5 => "bv*[height<=480]+ba/b[height<=480]",
                6 => "bv*[height<=360]+ba/b[height<=360]",
                7 => "ba/b",
                _ => "bv*+ba/b"
            };

            a.AddRange(new[]
            {
                "-f", format,
                "--merge-output-format", "mkv",
                "--ffmpeg-location", Path.GetDirectoryName(FindTool("ffmpeg.exe"))!,
                "-o", Path.Combine(root, "Temp", "%(title).120B_%(id)s.%(ext)s")
            });
        }

        a.Add(url);
        return a;
    }

    private string[] SelectedBrowserProcessNames()
    {
        var browser = (BrowserBox.SelectedItem as ComboBoxItem)?.Content?.ToString() ?? "Opera";
        return browser switch
        {
            "Opera" or "Opera GX" => new[] { "opera" },
            "Chrome" => new[] { "chrome" },
            "Edge" => new[] { "msedge" },
            "Firefox" => new[] { "firefox" },
            _ => Array.Empty<string>()
        };
    }

    private int RequestSelectedBrowserClose()
    {
        int requested = 0;
        foreach (var name in SelectedBrowserProcessNames())
        {
            foreach (var process in Process.GetProcessesByName(name))
            {
                using (process)
                {
                    try
                    {
                        if (process.MainWindowHandle != IntPtr.Zero && !process.HasExited &&
                            process.CloseMainWindow())
                            requested++;
                    }
                    catch (Exception ex) { Log($"Не удалось отправить запрос закрытия {name}: {ex.Message}"); }
                }
            }
        }
        return requested;
    }

    private async void ReleaseBrowser_Click(object sender, RoutedEventArgs e)
    {
        var browser = (BrowserBox.SelectedItem as ComboBoxItem)?.Content?.ToString() ?? "Opera";
        if (browser == "Без cookies")
        {
            MessageBox.Show(this, "Сначала выберите браузер, cookies которого требуется освободить.",
                "YouTolmach", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }

        var answer = MessageBox.Show(this,
            $"YouTolmach попробует штатно закрыть окна браузера «{browser}», чтобы освободить файл cookies.\n\n" +
            "Перед закрытием сохраните открытые страницы и данные. Программа не будет принудительно завершать процессы.",
            "Освободить браузер", MessageBoxButton.OKCancel, MessageBoxImage.Warning);
        if (answer != MessageBoxResult.OK) return;

        var requested = RequestSelectedBrowserClose();
        Log($"Отправлен штатный запрос закрытия окон браузера: {requested}.");
        if (requested > 0) await Task.Delay(4000);

        MessageBox.Show(this,
            requested > 0
                ? "Запрос на штатное закрытие отправлен. Теперь можно повторить загрузку."
                : "Открытое окно браузера не найдено или браузер не принял запрос. Закройте его вручную и повторите попытку.",
            "YouTolmach", MessageBoxButton.OK, MessageBoxImage.Information);
    }

    private void ToolsButton_Click(object s,RoutedEventArgs e)
    {
        foreach(var n in new[]{"yt-dlp.exe","ffmpeg.exe","ffprobe.exe","whisper-cli.exe"}) Log(File.Exists(Path.Combine(root,"Tools",n))?"Найден "+n:"Не найден "+n);
        Log(File.Exists(Path.Combine(root,"Tools","PiperCpp","piper_exe.exe")) || File.Exists(Path.Combine(root,"Tools","piper_exe.exe"))
            ? "Найден Piper C++ (piper_exe.exe)"
            : "Не найден Piper C++ (piper_exe.exe)");
        foreach(var n in new[]{"ggml-base.bin","ggml-small.bin","ggml-medium.bin","ggml-large-v3.bin"}) Log(File.Exists(Path.Combine(root,"Models","Whisper",n))?"Найдена модель Whisper "+n:"Нет модели Whisper "+n);
        var piperModelDir = Path.Combine(root,"Models","Piper");
        foreach (var language in SourceLanguage.All) { var t = language.Translator(root, RunPythonAsync); Log((t.RequiredFiles.All(File.Exists) ? "Найден перевод: " : "Не установлен перевод: ") + t.Name); }
        var installedVoices = Directory.Exists(piperModelDir) ? Directory.GetFiles(piperModelDir,"ru_RU-*-medium*.onnx",SearchOption.AllDirectories).Count(f => File.Exists(f+".json")) : 0;
        Log(installedVoices > 0 ? $"Найдено голосов Piper: {installedVoices}" : "Не найдено русских голосов Piper");
        if (!string.IsNullOrWhiteSpace(selectedWhisperModel)) Log("Выбранный файл Whisper: " + selectedWhisperModel);
    }
    private async void InfoButton_Click(object s,RoutedEventArgs e)
    {
        if(busy)return; try { busy=true; var r=await RunAsync(FindTool("yt-dlp.exe"),YtArgs(GetUrl(),true)); if(r.Code!=0)throw new Exception(r.Text); using var j=JsonDocument.Parse(r.Text); Log("Видео: "+j.RootElement.GetProperty("title").GetString()); Log("Продолжительность: "+j.RootElement.GetProperty("duration").ToString()+" сек"); } catch(Exception ex){Log("Ошибка: "+ex.Message);} finally{busy=false;}
    }
    private bool stopRequested;

    private async void StartButton_Click(object s,RoutedEventArgs e)
    {
        // Во время работы та же кнопка останавливает очередь после текущего ролика.
        if (busy)
        {
            if (StartButton.Tag is "queue") { stopRequested = true; StartButton.IsEnabled = false; Log("Очередь остановится после текущего ролика."); }
            return;
        }

        List<string> urls;
        try { urls = GetUrls(); }
        catch (Exception ex) { MessageBox.Show(this, ex.Message, "YouTolmach", MessageBoxButton.OK, MessageBoxImage.Warning); return; }

        var label = StartButton.Content;
        busy = true; stopRequested = false; SetQueueControls(false);
        StartButton.Tag = "queue"; StartButton.Content = "Остановить после текущего";

        var failed = new List<(string Url, string Error)>();
        var processed = 0;
        try
        {
            foreach (var url in urls)
            {
                if (stopRequested) break;
                var position = $"Ролик {processed + 1} из {urls.Count}";
                Log($"===== {position}: {url}");
                StatusText.Text = position;
                try { await ProcessVideoAsync(url); }
                catch (Exception ex) { failed.Add((url, ex.Message)); Log("ОШИБКА: " + ex.Message); SetProgress(0, "Ошибка обработки"); }
                processed++;
            }
        }
        finally
        {
            busy = false; SetQueueControls(true);
            StartButton.Tag = null; StartButton.Content = label; StartButton.IsEnabled = true;
        }

        var summary = $"Готово: {processed - failed.Count} из {urls.Count}.";
        StatusText.Text = summary; Log(summary);
        // В поле остаются только неудачные и необработанные ссылки — их можно запустить повторно.
        var remaining = failed.Select(f => f.Url).Concat(urls.Skip(processed)).ToList();
        if (remaining.Count > 0) UrlBox.Text = string.Join(Environment.NewLine, remaining);
        if (failed.Count > 0)
            MessageBox.Show(this, summary + "\n\n" + string.Join("\n\n", failed.Take(3).Select(f => f.Url + "\n" + Shorten(f.Error))) +
                "\n\nПодробности в журнале.", "YouTolmach", MessageBoxButton.OK, MessageBoxImage.Warning);
    }

    private static string Shorten(string text) => text.Length <= 300 ? text : text[..300] + "…";

    private void SetQueueControls(bool enabled)
    {
        // Настройки не меняются посреди очереди.
        SettingsPanel.IsEnabled = UrlBox.IsEnabled = PasteButton.IsEnabled = enabled;
        InfoButton.IsEnabled = ReleaseBrowserButton.IsEnabled = ModelsButton.IsEnabled = ToolsButton.IsEnabled = CheckUpdatesButton.IsEnabled = enabled;
    }

    private async Task ProcessVideoAsync(string url)
    {
            var language = (SourceLanguage)SourceLangBox.SelectedItem;
            // Всё нужное проверяется до долгой загрузки видео.
            var recognizer = CreateRecognizer(language);
            var translator = language.Translator(root, RunPythonAsync);
            if (recognizer.RequiredFiles.Concat(translator.RequiredFiles).FirstOrDefault(p => !File.Exists(p)) is { } missing)
                throw new FileNotFoundException("Не все компоненты установлены. Откройте «Модели и компоненты…»: нужны движок "
                    + recognizer.Name + " и перевод " + translator.Name + "." + Environment.NewLine + "Не найден файл: " + missing);
            var voice = ResolveVoice();
            var temp=Path.Combine(root,"Temp"); Directory.CreateDirectory(temp); Directory.CreateDirectory(outputDir);
            CleanupStaleTemp();
            SetProgress(2,"Получение исходного видео…"); Log("Запускаю yt-dlp с EJS/Deno и выбранным браузером cookies.");
            var dl=await RunAsync(FindTool("yt-dlp.exe"),YtArgs(url,false),ln=>{var m=DlProgress.Match(ln); if(m.Success&&double.TryParse(m.Groups["p"].Value,CultureInfo.InvariantCulture,out var p))SetProgress(2+p*.28,"Загрузка: "+ln, m.Groups["eta"].Value); Log(ln);});
            if (dl.Code != 0 &&
                (dl.Text.Contains("Could not copy", StringComparison.OrdinalIgnoreCase) ||
                 dl.Text.Contains("cookie database", StringComparison.OrdinalIgnoreCase)))
            {
                var retry = MessageBox.Show(this,
                    "Браузер не позволил yt-dlp скопировать базу cookies.\n\n" +
                    "Попробовать штатно закрыть выбранный браузер и повторить загрузку? " +
                    "Открытые страницы следует предварительно сохранить.",
                    "Проблема доступа к cookies", MessageBoxButton.YesNo, MessageBoxImage.Warning);
                if (retry == MessageBoxResult.Yes)
                {
                    var requested = RequestSelectedBrowserClose();
                    Log($"Запрошено штатное закрытие браузера для повторного чтения cookies: {requested}.");
                    if (requested > 0) await Task.Delay(5000);
                    dl = await RunAsync(FindTool("yt-dlp.exe"), YtArgs(url, false), ln =>
                    {
                        var m = DlProgress.Match(ln);
                        if (m.Success && double.TryParse(m.Groups["p"].Value, CultureInfo.InvariantCulture, out var p))
                            SetProgress(2 + p * .28, "Загрузка: " + ln, m.Groups["eta"].Value);
                        Log(ln);
                    });
                }
            }
            if (dl.Code != 0) throw new Exception("Ошибка загрузки yt-dlp: " + dl.Text);
            var media=Directory.GetFiles(temp).Where(f=>new[]{".mkv",".mp4",".webm",".m4a",".mp3",".opus",".aac",".wav"}.Contains(Path.GetExtension(f).ToLowerInvariant())).OrderByDescending(File.GetLastWriteTimeUtc).FirstOrDefault()??throw new FileNotFoundException("Не найден загруженный файл в Temp.");
            var stem=Path.GetFileNameWithoutExtension(media); var wav=Path.Combine(temp,"source_16k.wav");
            SetProgress(32,"Извлечение аудио…"); await MustRun(FindTool("ffmpeg.exe"),new[]{"-y","-i",media,"-vn","-ac","1","-ar","16000","-c:a","pcm_s16le",wav});
            SetProgress(38, $"Распознавание речи ({recognizer.Name})…");
            var segs = await recognizer.RecognizeAsync(wav);
            if (segs.Count == 0) throw new Exception(recognizer.Name + " не вернул сегменты распознавания.");
var translated = new List<(double Start, double End, string Text)>();

SetProgress(55, $"Перевод на русский ({translator.Name})…");
var translatedTexts = await translator.TranslateAsync(segs.Select(s => s.Text).ToList());

for (int i = 0; i < segs.Count; i++)
{
    var tr = translatedTexts[i]?.Trim();
    if (!string.IsNullOrWhiteSpace(tr))
        translated.Add((segs[i].Start, segs[i].End, tr));
}

if (translated.Count == 0)
    throw new Exception("Переводчик не вернул переведённый текст.");
            if(translated.Count==0)throw new Exception("Переводчик не вернул текст.");
            Log("Для синтеза выбран голос: " + voice.Id);
            var pieces = Enumerable.Range(0, translated.Count).Select(i => Path.Combine(temp, $"tts_{i:D5}.wav")).ToList();
            if (voice.Engine == "silero")
                await RunSileroAsync(voice, translated.Select(t => t.Text).ToList(), pieces);
            else
            {
                var piperExe = FindPiper();
                SetProgress(65, "Генерация русской озвучки (Piper C++ 1.9.2)…");
                for (int i = 0; i < translated.Count; i++)
                {
                    var piperResult = await RunPiperAsync(piperExe, voice.Model, voice.Model + ".json", pieces[i], translated[i].Text);
                    if (piperResult.Code != 0)
                        throw new Exception("Piper C++ завершился с кодом " + piperResult.Code + Environment.NewLine + piperResult.Text);
                    if (!File.Exists(pieces[i]) || new FileInfo(pieces[i]).Length == 0)
                        throw new Exception("Piper не создал WAV-файл: " + pieces[i] + Environment.NewLine + piperResult.Text);
                    SetProgress(65 + 20.0 * (i + 1) / translated.Count, $"Синтез речи: {i + 1}/{translated.Count}…");
                }
            }
            // Place each utterance at its original start time, then mix overlapping clips.
            var voiceTrack=Path.Combine(temp,"voice_ru.wav"); await BuildTimedVoice(pieces,translated,voiceTrack,FindTool("ffmpeg.exe"));
            var mixed=Path.Combine(temp,"voice_mix.wav"); var mode=ModeBox.SelectedIndex; var vol=VolumeSlider.Value/100.0;
            if(mode!=0) await MustRun(FindTool("ffmpeg.exe"),new[]{"-y","-i",media,"-i",voiceTrack,"-filter_complex",$"[0:a]volume={vol.ToString(CultureInfo.InvariantCulture)}[orig];[orig][1:a]amix=inputs=2:duration=first:dropout_transition=2[m]","-map","[m]","-c:a","pcm_s16le",mixed});
            SetProgress(92,"Добавление аудиодорожек в MKV…"); var final=Path.Combine(outputDir,stem+"_RU.mkv");

            // Считаем исходные аудиопотоки, чтобы правильно назначить русскую
            // дорожку по умолчанию даже если в исходнике больше одной аудиодорожки.
            var audioProbe = await RunAsync(FindTool("ffprobe.exe"), new[]
            {
                "-v", "error", "-select_streams", "a",
                "-show_entries", "stream=index", "-of", "csv=p=0", media
            });
            if (audioProbe.Code != 0)
                throw new Exception("Не удалось определить аудиодорожки исходного видео: " + audioProbe.Text);

            var originalAudioCount = audioProbe.Text
                .Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)
                .Length;

            var args=new List<string>{"-y","-i",media};
            if(mode==0||mode==2)args.AddRange(new[]{"-i",voiceTrack});
            if(mode==1||mode==2)args.AddRange(new[]{"-i",mixed});
            args.AddRange(new[]{"-map","0:v?","-map","0:a?"});

            if(mode==0||mode==2)
                args.AddRange(new[]{"-map","1:a","-metadata:s:a:"+originalAudioCount,"title=Русский перевод","-metadata:s:a:"+originalAudioCount,"language=rus"});
            if(mode==1)
                args.AddRange(new[]{"-map","1:a","-metadata:s:a:"+originalAudioCount,"title=Русский микс","-metadata:s:a:"+originalAudioCount,"language=rus"});
            if(mode==2)
                args.AddRange(new[]{"-map","2:a","-metadata:s:a:"+(originalAudioCount+1),"title=Русский микс","-metadata:s:a:"+(originalAudioCount+1),"language=rus"});

            // Снимаем флаг default со всех дорожек и назначаем его русской.
            var mappedAudioCount = originalAudioCount + ((mode==0 || mode==1) ? 1 : 2);
            for (int audioIndex = 0; audioIndex < mappedAudioCount; audioIndex++)
                args.AddRange(new[]{"-disposition:a:"+audioIndex,"0"});

            args.AddRange(new[]{"-disposition:a:"+originalAudioCount,"default"});
            args.AddRange(new[]{"-c","copy","-metadata","title="+stem+" (RU)",final});
            await MustRun(FindTool("ffmpeg.exe"),args);
            SetProgress(100,"Готово!"); Log("Готово. Файл: "+final); StatusText.Text="Перевод создан успешно.";
        }
    private Task RunPythonAsync(string script, params string[] args) =>
        // -X utf8: пути и сообщения с кириллицей не зависят от кодовой страницы Windows.
        MustRun(Path.Combine(root, "Tools", "Python", "python.exe"),
            new[] { "-X", "utf8", Path.Combine(root, "Scripts", script) }.Concat(args));

    private async Task RunSileroAsync(Voice voice, List<string> texts, List<string> pieces)
    {
        var job = Path.Combine(TempDirectory, "silero_job.json");
        await File.WriteAllTextAsync(job, JsonSerializer.Serialize(new
        {
            model = voice.Model, sha256 = voice.Sha256, speaker = voice.Speaker, accent = voice.Accent,
            items = texts.Select((text, i) => new { text, @out = pieces[i] })
        }));
        SetProgress(65, "Генерация русской озвучки (Silero)…");
        await RunPythonAsync("silero_tts.py", "speak", job);
        if (pieces.FirstOrDefault(p => !File.Exists(p)) is { } lost)
            throw new Exception("Silero не создал WAV-файл: " + lost);
        SetProgress(85, "Синтез речи завершён");
    }

    private async Task<(int Code,string Text)> RunPiperAsync(
        string exe, string model, string config, string outputWav, string text)
    {
        if(!File.Exists(exe)) throw new FileNotFoundException("Не найден Piper C++",exe);
        if(!File.Exists(model)) throw new FileNotFoundException("Не найдена модель Piper",model);
        if(!File.Exists(config)) throw new FileNotFoundException("Не найден JSON конфигурации Piper",config);

        var psi=new ProcessStartInfo(exe)
        {
            WorkingDirectory=Path.GetDirectoryName(exe)!,
            UseShellExecute=false,
            RedirectStandardInput=true,
            RedirectStandardOutput=true,
            RedirectStandardError=true,
            CreateNoWindow=true,
            StandardInputEncoding=new System.Text.UTF8Encoding(false),
            StandardOutputEncoding=System.Text.Encoding.UTF8,
            StandardErrorEncoding=System.Text.Encoding.UTF8
        };

        psi.ArgumentList.Add("-m");
        psi.ArgumentList.Add(model);
        psi.ArgumentList.Add("-c");
        psi.ArgumentList.Add(config);
        psi.ArgumentList.Add("-f");
        psi.ArgumentList.Add(outputWav);

        using var process=new Process { StartInfo=psi };
        var output=new List<string>();
        process.OutputDataReceived+=(_,e)=>{if(e.Data!=null){lock(output)output.Add(e.Data);Log(e.Data);}};
        process.ErrorDataReceived+=(_,e)=>{if(e.Data!=null){lock(output)output.Add(e.Data);Log(e.Data);}};
        process.Start();
        process.BeginOutputReadLine();
        process.BeginErrorReadLine();

        // Piper C++ получает текст через stdin; отдельный процесс создаёт один WAV для сегмента.
        var inputText=(text??string.Empty).Replace("\r"," ").Replace("\n"," ").Trim();
        await process.StandardInput.WriteLineAsync(inputText);
        process.StandardInput.Close();
        await process.WaitForExitAsync();

        string result;
        lock(output) result=string.Join(Environment.NewLine,output);
        return (process.ExitCode,result);
    }

    private async Task MustRun(string exe,IEnumerable<string> args){var r=await RunAsync(exe,args,Log);if(r.Code!=0)throw new Exception(Path.GetFileName(exe)+" завершился с кодом "+r.Code+Environment.NewLine+r.Text);}
    private record Segment(double Start,double End,string Text);
    private static List<Segment> ReadSegments(JsonElement root)
    {
        var result=new List<Segment>(); if(!root.TryGetProperty("transcription",out var arr)&&!root.TryGetProperty("segments",out arr))return result;
        foreach(var x in arr.EnumerateArray()){var text=x.TryGetProperty("text",out var tx)?tx.GetString()?.Trim():null;if(string.IsNullOrWhiteSpace(text))continue;double start=0,end=0;
            if(x.TryGetProperty("offsets",out var off)){if(off.TryGetProperty("from",out var f))start=f.GetDouble()/1000.0;if(off.TryGetProperty("to",out var t))end=t.GetDouble()/1000.0;}
            else {if(x.TryGetProperty("start",out var f))start=f.GetDouble();if(x.TryGetProperty("end",out var t))end=t.GetDouble();} result.Add(new(start,Math.Max(start+.2,end),text));}
        return result;
    }
    private async Task BuildTimedVoice(
        List<string> pieces,
        List<(double Start, double End, string Text)> segs,
        string output,
        string ffmpeg)
    {
        if (pieces.Count == 0)
            throw new InvalidOperationException("Нет WAV-фрагментов для сборки русской дорожки.");

        if (pieces.Count != segs.Count)
            throw new InvalidOperationException(
                $"Количество WAV-фрагментов ({pieces.Count}) не совпадает с количеством сегментов ({segs.Count}).");

        // Получаем фактическую длительность каждого WAV: русская фраза часто
        // длиннее соответствующего английского сегмента Whisper.
        var ffprobe = FindTool("ffprobe.exe");
        var durations = new double[pieces.Count];

        for (int i = 0; i < pieces.Count; i++)
        {
            var probe = await RunAsync(ffprobe, new[]
            {
                "-v", "error",
                "-show_entries", "format=duration",
                "-of", "default=noprint_wrappers=1:nokey=1",
                pieces[i]
            });

            var durationText = probe.Text
                .Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)
                .LastOrDefault()?.Trim();

            if (probe.Code != 0 ||
                !double.TryParse(durationText, NumberStyles.Float,
                    CultureInfo.InvariantCulture, out durations[i]) ||
                durations[i] <= 0)
            {
                throw new InvalidOperationException(
                    $"Не удалось определить длительность TTS-фрагмента: {pieces[i]}");
            }
        }

        // Размещаем фрагменты по исходным меткам, но никогда не допускаем
        // наложения соседних русских реплик. Если текущая реплика длиннее
        // свободного интервала, следующая начинается после её окончания.
        var scheduledStarts = new double[pieces.Count];
        double previousEnd = 0;
        double maxShift = 0;

        for (int i = 0; i < pieces.Count; i++)
        {
            var originalStart = Math.Max(0, segs[i].Start);
            var actualStart = Math.Max(originalStart, previousEnd);

            scheduledStarts[i] = actualStart;
            previousEnd = actualStart + durations[i];

            maxShift = Math.Max(maxShift, actualStart - originalStart);
        }

        var args = new List<string> { "-y" };

        foreach (var piece in pieces)
        {
            args.Add("-i");
            args.Add(piece);
        }

        var filters = new List<string>();

        for (int i = 0; i < pieces.Count; i++)
        {
            var delayMs = (long)Math.Round(scheduledStarts[i] * 1000.0);
            filters.Add(
                $"[{i}:a]adelay=delays={delayMs}:all=1[a{i}]");
        }

        var inputs = string.Concat(
            Enumerable.Range(0, pieces.Count).Select(i => $"[a{i}]"));

        filters.Add(
            $"{inputs}amix=inputs={pieces.Count}:duration=longest:normalize=0[out]");

        args.AddRange(new[]
        {
            "-filter_complex", string.Join(";", filters),
            "-map", "[out]",
            "-c:a", "pcm_s16le",
            output
        });

        await MustRun(ffmpeg, args);

        Log(
            $"Сборка русской дорожки: {pieces.Count} фрагментов, " +
            $"перекрытия исключены. Максимальный сдвиг относительно Whisper: {maxShift:0.00} сек.");
    }

    private string TempDirectory => Path.Combine(root, "Temp");

    private void CleanupStaleTemp()
    {
        try
        {
            Directory.CreateDirectory(TempDirectory);
            foreach (var file in Directory.EnumerateFiles(TempDirectory))
            {
                try { File.Delete(file); }
                catch (Exception ex) { Log($"Не удалось удалить временный файл {Path.GetFileName(file)}: {ex.Message}"); }
            }
            foreach (var dir in Directory.EnumerateDirectories(TempDirectory))
            {
                try { Directory.Delete(dir, true); }
                catch (Exception ex) { Log($"Не удалось очистить временную папку {Path.GetFileName(dir)}: {ex.Message}"); }
            }
            Log("Проверка Temp завершена: остатки предыдущего запуска удалены.");
        }
        catch (Exception ex) { Log("Не удалось очистить Temp при запуске: " + ex.Message); }
    }

    private void MainWindow_Closing(object? sender, CancelEventArgs e)
    {
        if (busy)
        {
            e.Cancel = true;
            MessageBox.Show(this, "Сначала дождитесь завершения обработки. Временные файлы пока используются.",
                "YouTolmach", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }

        try
        {
            var logs = Path.Combine(root, "Logs");
            Directory.CreateDirectory(logs);
            var logPath = Path.Combine(logs, $"YouTolmach_{DateTime.Now:yyyyMMdd_HHmmss}.log");
            File.WriteAllText(logPath, LogBox.Text, new System.Text.UTF8Encoding(true));
        }
        catch { }

        try
        {
            if (Directory.Exists(TempDirectory))
            {
                foreach (var file in Directory.EnumerateFiles(TempDirectory))
                {
                    try { File.Delete(file); } catch { }
                }
                foreach (var dir in Directory.EnumerateDirectories(TempDirectory))
                {
                    try { Directory.Delete(dir, true); } catch { }
                }
            }
        }
        catch { }
    }

    private const string UpdateManifestUrl = "https://github.com/slonlite/one/releases/latest/download/manifest.update.json";
    private const string UpdateManifestSignatureUrl = "https://github.com/slonlite/one/releases/latest/download/manifest.update.json.sig";
    private const string UpdateManifestPublicKeyXml = "<RSAKeyValue><Modulus>oat2lvRQlL3LGuCKu6J7tCekz3D9PX6U9gsNweKUDTYgW0vHo70o+mBEZ7X59R/tCLsJEi4ReqeBCQSPNX9dl+hdQFuRBYsmMm7+j8wY5OkfZqzYpzPPlGOnMv7mSx8bcPT9Z9oa5WuVcbDokWVAkIOADbhpQ+MQZHyqHagx33MMX7kzX/VYQ9pZs6JpmJuz3HMs1Y6ZJhSIGwKltYLNByCej+FoYaIxHUl625v93Jxa+ugGjcYBF4Z3Wk1PnZF4VqB0a9ML27P6W+TZ5d90tfcqVMQGhoNIYHLTg0j+dtRmxA85Q1DnPWRn0xe0jNiAMwiNTnt1VyBbhryFfnRjsEdqCZt4Q0A00T+IF6RldXQdwbYCF1pp7U7/2kX2pw2CswTG3ESrOgJL1IqYuztJlTzCM4Zza4pMzMyZ+pkHY09mgDzth4JCA4VFI7V+zDCfO0BoYiJ7r+QXoPrUnVsJS4Nr5RNp81GicdnebXa67MpZiRBZac+C2zWcjCMKSZzp</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>";
    private const string CurrentAppVersion = "0.6.0";

    private async void CheckUpdatesButton_Click(object sender, RoutedEventArgs e)
    {
        if (busy) return;

        CheckUpdatesButton.IsEnabled = false;
        StatusText.Text = "Проверка обновлений…";
        Log("Проверяю манифест обновлений YouTolmach…");

        try
        {
            using var client = new System.Net.Http.HttpClient { Timeout = TimeSpan.FromSeconds(30) };
            client.DefaultRequestHeaders.UserAgent.ParseAdd("YouTolmach-Updater/0.6.0");
            var manifestBytes = await client.GetByteArrayAsync(UpdateManifestUrl);
            var signatureText = (await client.GetStringAsync(UpdateManifestSignatureUrl)).Trim();
            byte[] signatureBytes;
            try { signatureBytes = Convert.FromBase64String(signatureText); }
            catch (FormatException) { throw new InvalidDataException("Подпись манифеста имеет неверный формат."); }

            using (var verifier = new System.Security.Cryptography.RSACryptoServiceProvider())
            {
                verifier.FromXmlString(UpdateManifestPublicKeyXml);
                var oid = System.Security.Cryptography.CryptoConfig.MapNameToOID("SHA256");
                if (!verifier.VerifyData(manifestBytes, oid, signatureBytes))
                    throw new InvalidDataException("Цифровая подпись манифеста недействительна. Проверка остановлена.");
            }

            using var document = JsonDocument.Parse(manifestBytes);
            var manifest = document.RootElement;
            if (!manifest.TryGetProperty("schemaVersion", out var schema) || schema.GetInt32() != 1 ||
                !manifest.TryGetProperty("product", out var product) || product.GetString() != "YouTolmach" ||
                !manifest.TryGetProperty("releaseVersion", out var release))
                throw new InvalidDataException("Манифест имеет неизвестный формат.");

            if (!Version.TryParse(release.GetString(), out var remoteVersion) ||
                !Version.TryParse(CurrentAppVersion, out var currentVersion))
                throw new InvalidDataException("В манифесте указана некорректная версия.");

            if (remoteVersion > currentVersion)
            {
                Log($"Доступна новая версия YouTolmach {remoteVersion} (установлена {currentVersion}).");
                var answer = MessageBox.Show(this,
                    $"Доступна версия YouTolmach {remoteVersion}.\nУстановлена версия {currentVersion}.\n\n" +
                    "Установить сейчас? Программа закроется на время обновления.",
                    "Доступно обновление", MessageBoxButton.OKCancel, MessageBoxImage.Information);
                if (answer == MessageBoxResult.OK)
                    StartUpdate();
            }
            else
            {
                Log($"Установлена актуальная версия YouTolmach {currentVersion}.");
                MessageBox.Show(this, $"Установлена актуальная версия YouTolmach {currentVersion}.",
                    "Проверка обновлений", MessageBoxButton.OK, MessageBoxImage.Information);
            }

            StatusText.Text = "Проверка обновлений завершена.";
        }
        catch (Exception ex)
        {
            Log("Проверка обновлений не выполнена: " + ex.Message);
            StatusText.Text = "Не удалось проверить обновления.";
            MessageBox.Show(this, "Не удалось проверить обновления.\n\n" + ex.Message,
                "YouTolmach", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
        finally
        {
            CheckUpdatesButton.IsEnabled = true;
        }
    }

    private void StartUpdate()
    {
        var launcher = Path.Combine(root, "Updater", "UPDATE_LAUNCHER.ps1");
        if (!File.Exists(launcher)) throw new FileNotFoundException("Не найден файл обновления: " + launcher);
        var psi = new ProcessStartInfo("powershell.exe") { UseShellExecute = false };
        foreach (var a in new[]
        {
            "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", launcher,
            "-ParentPid", Environment.ProcessId.ToString(), "-InstallDirectory", root.TrimEnd('\\'),
            "-ManifestUrl", UpdateManifestUrl, "-ManifestSignatureUrl", UpdateManifestSignatureUrl
        }) psi.ArgumentList.Add(a);
        Process.Start(psi);
        Close();
    }

    private void ModelsButton_Click(object s, RoutedEventArgs e)
    {
        var w = new ModelManagerWindow(root) { Owner = this };
        w.ShowDialog();
        PopulateVoiceBox();
    }

    private void PasteButton_Click(object s,RoutedEventArgs e)
    {
        if (!Clipboard.ContainsText()) return;
        var current = UrlBox.Text.TrimEnd();
        UrlBox.Text = (current.Length == 0 ? "" : current + Environment.NewLine) + Clipboard.GetText().Trim() + Environment.NewLine;
        UrlBox.CaretIndex = UrlBox.Text.Length;
    }
    private void CopyLog_Click(object s,RoutedEventArgs e){Clipboard.SetText(LogBox.Text);}
    private void ClearLog_Click(object s,RoutedEventArgs e){LogBox.Clear();}
    private void OpenOutput_Click(object s,RoutedEventArgs e){Directory.CreateDirectory(outputDir);Process.Start(new ProcessStartInfo("explorer.exe",outputDir){UseShellExecute=true});}
}
