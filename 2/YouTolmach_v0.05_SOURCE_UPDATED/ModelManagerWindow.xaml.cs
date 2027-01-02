using System.Collections.ObjectModel;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Windows;
using System.Windows.Controls;

namespace YouTolmach;

public partial class ModelManagerWindow : Window
{
    private readonly string appRoot;
    private readonly HttpClient http = new(new HttpClientHandler { AutomaticDecompression = DecompressionMethods.All }) { Timeout = Timeout.InfiniteTimeSpan };
    private CancellationTokenSource? activeCts;
    private bool downloading;
    private readonly ObservableCollection<DownloadItem> catalog = new();

    public ModelManagerWindow(string root)
    {
        InitializeComponent();
        appRoot = root;
        BuildCatalog();
        ComponentBox.ItemsSource = catalog;
        if (catalog.Count > 0) ComponentBox.SelectedIndex = 0;
    }

    private void BuildCatalog()
    {
        AddWhisper("base", "ggml-base.bin", "~148 МБ", "Models/Whisper/ggml-base.bin", "465707469ff3a37a2b9b8d8f89f2f99de7299dac");
        AddWhisper("small", "ggml-small.bin", "~466 МБ", "Models/Whisper/ggml-small.bin", "55356645c2b361a969dfd0ef2c5a50d530afd8d5");
        AddWhisper("medium", "ggml-medium.bin", "~1,5 ГБ", "Models/Whisper/ggml-medium.bin", "fd9727b6e1217c2f614f9b698455c4ffd82463b4");
        AddWhisper("large-v3", "ggml-large-v3.bin", "~3,1 ГБ", "Models/Whisper/ggml-large-v3.bin", "ad82bf6a9043ceed055076d0fd39f5f186ff8062");

        AddTinyAsr("TinyASR · en, es, it, pt", "en-es-it-pt.tzf", "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20", "93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3",
            "Telegram TinyASR, английский и испанский. Около 31 МБ. Apache-2.0.");
        AddTinyAsr("TinyASR · fr, de", "fr-de.tzf", "bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226", "18d414e8063fc51930fde88790432d1072043f8a23962c494371471d3cdbb4dc",
            "Telegram TinyASR, французский и немецкий. Около 31 МБ. Apache-2.0.");
        AddTinyAsr("TinyASR · детектор речи", "silero_vad.onnx", "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13", "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31",
            "Silero VAD, обязателен для TinyASR. Около 2 МБ. MIT.");
        AddTranslation("en-ru", "английский → русский");
        AddOpusMt("es", "испанский → русский", "~247 МБ",
            ("model.bin", "c3a9a46bd7e5bf421979aa07da4630bebdf98cbbedc2db41fc3748c0e105799e"), ("config.json", "8f6496adfc930cbfecbe8281112197705c488fab47d34b4829b06d7f478909af"), ("shared_vocabulary.json", "537da16751ba572f66efcae092e51173940ff59a3b5606453f3eb074a4df8675"), ("source.spm", "5048793a9d6399b4c9b83f566a9dc64ed17b18ca14dbfa57e309ecc13228f6b7"), ("target.spm", "40141a59f31f3d8d0cedd7d60733baa6ee82952128d0225f638dbc61a30ec387"), ("source_prefix.txt", "4a0d4d1b201f43236e09accbccb80177d69273424ac813b8bbe554d3f2d2d954"), ("LICENSE", "945fbcb37deca05bccd7c3ca0e261679f1f5373515504fdbad68f6f3cf6f49b9"), ("README.md", "888a856359ad5ff2d73664078977f5bcfd580f85cf756da8244a02effba61fd8"));
        AddOpusMt("fr", "французский → русский", "~247 МБ",
            ("model.bin", "742263b38109178d319fb67df179e54fe6ce9bed135f80940ee0ee78e440f7ad"), ("config.json", "8f6496adfc930cbfecbe8281112197705c488fab47d34b4829b06d7f478909af"), ("shared_vocabulary.json", "c247bc881a6b59efecd163a95de271b394c4d79c2c7eb393b8fbf68f22e02f4d"), ("source.spm", "a552ab37e1013e599492a306a13f3bc6e163549d494ac162efc252f9d201a71f"), ("target.spm", "90e397a3ef99dc67d483405e86144399218afb25355aeb8caea483aef9b650b6"), ("source_prefix.txt", "4a0d4d1b201f43236e09accbccb80177d69273424ac813b8bbe554d3f2d2d954"), ("LICENSE", "945fbcb37deca05bccd7c3ca0e261679f1f5373515504fdbad68f6f3cf6f49b9"), ("README.md", "5a09b61e5507d89264c53a405033d38887025cdca5bae8fd0dd73dd9cdd24c4e"));
        AddOpusMt("de", "немецкий → русский", "~246 МБ",
            ("model.bin", "2534ced3ddba7feeb35745f4039a4133ac660ffcfd615e45a442471097803cf0"), ("config.json", "8f6496adfc930cbfecbe8281112197705c488fab47d34b4829b06d7f478909af"), ("shared_vocabulary.json", "0720e880b4037c44db0d1c88428e8723e61cb6cf053465cc7916a8d7311186df"), ("source.spm", "dde526685600b958138d2b3863bf9b8be10774bf8a99573aede7db619c9b5eb0"), ("target.spm", "3341e4c42304e509ef8068c1b0726be116a8ad90b513c62638db210bf47b4fb6"), ("source_prefix.txt", "4a0d4d1b201f43236e09accbccb80177d69273424ac813b8bbe554d3f2d2d954"), ("LICENSE", "945fbcb37deca05bccd7c3ca0e261679f1f5373515504fdbad68f6f3cf6f49b9"), ("README.md", "227eded8d18434e855cc861ffa4f6a3086bb681a9fe1198c9135d49c09514b37"));
        AddParakeet();
        AddSilero();

        const string piperRepo = "https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/ruslan/medium/";
        const string piperMirror = "https://hf-mirror.com/rhasspy/piper-voices/resolve/main/ru/ru_RU/ruslan/medium/";
        var piperFiles = new List<DownloadFile>
        {
            new("ru_RU-ruslan-medium.onnx", piperRepo+"ru_RU-ruslan-medium.onnx", piperMirror+"ru_RU-ruslan-medium.onnx", "0e1ca670683224328d07a6b28d45295dd00de18f50d4b94b62882b8e39681ffa"),
            new("ru_RU-ruslan-medium.onnx.json", piperRepo+"ru_RU-ruslan-medium.onnx.json", piperMirror+"ru_RU-ruslan-medium.onnx.json", null),
            new("MODEL_CARD", piperRepo+"MODEL_CARD", piperMirror+"MODEL_CARD", null)
        };
        catalog.Add(new DownloadItem("Piper · русский голос Ruslan medium", "Русская голосовая модель Piper и её обязательный JSON-конфиг. Около 63 МБ. ВАЖНО: для Ruslan указана лицензия обучающего корпуса CC BY-NC-SA 4.0; правовой статус самой обученной модели как производного материала требует отдельной проверки. Не включать эту модель в публичный пакет до юридической проверки. Для личной локальной установки оставлена возможность загрузки.", Path.Combine(appRoot,"Models","Piper"), piperFiles, "Piper"));

        AddPiperVoice("Denis", "ru_RU-denis-medium.onnx",
            "879bc365cb14d1380e3f5ed6044162ccf54c99f6161871569b7f830aec3ce841",
            "Мужской голос, medium. Репозиторий rhasspy/piper-voices; в карточке репозитория указана MIT. Модель и JSON проверяются; перед публичным распространением всё равно требуется проверить MODEL_CARD и происхождение обучающих данных.");
        AddPiperVoice("Dmitri", "ru_RU-dmitri-medium.onnx",
            "9ed9941bac7373f2ec1be36627e0e71a349a59ca5522d4363fd50701db05193a",
            "Мужской голос, medium. Репозиторий rhasspy/piper-voices; в карточке репозитория указана MIT. Для обучающего набора требуется сохранить атрибуцию CC BY 4.0; публичное включение — после проверки MODEL_CARD.");
        AddPiperVoice("Irina", "ru_RU-irina-medium.onnx",
            "4b728cb782e535c3042df35a7f29c08a720e72ceb3ad681d5bc786db4011fadd",
            "Женский голос, medium. Официальный каталог rhasspy/piper-voices; репозиторий помечен MIT. До публичного включения проверить MODEL_CARD и происхождение датасета.");

        const string mariRepo = "https://huggingface.co/rraaww/ru_piper/resolve/cbc6304f39cac883556b00de5034b7899bcbfc55/";
        var mariName = "ru_RU-mari-medium_epoch5699.onnx";
        var mariFiles = new List<DownloadFile>
        {
            new(mariName, mariRepo + mariName, "", "8f1b7a19d42d564f7e4951bf828a9e910d85e8f9e78cb495b31db9f29f580112"),
            new(mariName + ".json", mariRepo + mariName + ".json", "", null)
        };
        catalog.Add(new DownloadItem("Piper · русский голос Mari medium",
            "Женский голос, community-модель из rraaww/ru_piper (зафиксирован commit cbc6304). Репозиторий помечен Apache-2.0; права на обучающие записи и производную модель требуют отдельной проверки. ONNX проверяется по SHA-256.",
            Path.Combine(appRoot, "Models", "Piper"), mariFiles, "Piper"));
    }


    private void AddTinyAsr(string title, string file, string gzipSha256, string sha256, string description)
    {
        const string repo = "https://raw.githubusercontent.com/dkaraush/tinyasr/82df8aaa266baacd80f54f80459028dd24e55b31/models/";
        var target = Path.Combine(appRoot, "Models", "TinyASR");
        var path = Path.Combine(target, file);
        catalog.Add(new DownloadItem(title, description, target, new[] { new DownloadFile(file, "", "", sha256) }, "Custom",
            () => File.Exists(path) && HashMatches(path, sha256),
            async token =>
            {
                var packed = path + ".gz.part";
                Log("Загружаю " + file);
                await File.WriteAllBytesAsync(packed, await http.GetByteArrayAsync(repo + file + ".gz", token), token);
                if (!HashMatches(packed, gzipSha256)) { File.Delete(packed); throw new InvalidDataException("SHA-256 не совпадает: " + file); }
                await using (var gzip = new System.IO.Compression.GZipStream(File.OpenRead(packed), System.IO.Compression.CompressionMode.Decompress))
                await using (var output = File.Create(path))
                    await gzip.CopyToAsync(output, token);
                File.Delete(packed);
            }));
    }

    private void AddTranslation(string pair, string name)
    {
        var target = Path.Combine(appRoot, "Models", "Bergamot", pair);
        var files = Array.Empty<DownloadFile>();
        catalog.Add(new DownloadItem($"Перевод {name} (Bergamot {pair})",
            "Модель Mozilla Firefox Translations из официального реестра, MPL-2.0. Прямой перевод с английского на русский.",
            target, files, "Custom", () => File.Exists(Path.Combine(target, "config.yml")),
            token => BergamotModels.InstallAsync(http, appRoot, pair, Log, token)));
    }

    private void AddSilero()
    {
        var target = Path.Combine(appRoot, "Tools", "Silero");
        catalog.Add(new DownloadItem("Silero TTS 5.6 и CIS · голоса",
            "Изолированный Python, PyTorch (CPU) и модели v5_6_ru (голоса aidar, baya, kseniya, xenia, eugene) и v5_cis_base (русские голоса). Загрузка несколько сотен МБ. " +
            "ЛИЦЕНЗИИ: v5_6_ru — только некоммерческое использование (CC BY-NC-SA 4.0); v5_cis_base — MIT.",
            target, Array.Empty<DownloadFile>(), "Custom", () => File.Exists(Path.Combine(target, "voices.json")),
            token => InstallPythonAsync("Silero", token)));
    }

    private void AddOpusMt(string code, string name, string size, params (string File, string Sha256)[] files)
    {
        const string release = "https://github.com/a1lezakty/peresmeshnik/releases/download/models-2/";
        var target = Path.Combine(appRoot, "Models", "OpusMT", code + "-ru");
        var marker = Path.Combine(appRoot, "Tools", "Python", "translator.ok");
        bool Ready() => File.Exists(marker) && files.All(f => File.Exists(Path.Combine(target, f.File)));
        catalog.Add(new DownloadItem($"Прямой перевод {name} (OPUS-MT)",
            $"Своя модель пары {code}→ru без английского посредника: OPUS-MT tc-big (Университет Хельсинки), CC BY 4.0, {size} плюс движок CTranslate2. " +
            "Конвертация CTranslate2 int8 взята из стороннего релиза a1lezakty/peresmeshnik; каждый файл проверяется по SHA-256.",
            target, Array.Empty<DownloadFile>(), "Custom", Ready,
            async token =>
            {
                await InstallPythonAsync("Translator", token);
                Directory.CreateDirectory(target);
                foreach (var (file, sha256) in files)
                    await FetchVerifiedAsync($"{release}opus-mt-{code}-ru-{file}", Path.Combine(target, file), sha256, token);
            }));
    }

    private void AddParakeet()
    {
        const string releases = "https://github.com/k2-fsa/sherpa-onnx/releases/download/";
        const string package = "sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8";
        var target = Path.Combine(appRoot, "Models", "Parakeet");
        var tools = Path.Combine(appRoot, "Tools", "Parakeet");
        var marker = Path.Combine(target, "installed.ok");
        catalog.Add(new DownloadItem("Parakeet TDT 0.6B v3 (NVIDIA)",
            "Распознавание английского, испанского, французского и немецкого с пунктуацией; язык определяется автоматически. " +
            "Загрузка около 520 МБ, на диске около 700 МБ. Модель CC BY 4.0, движок sherpa-onnx Apache-2.0.",
            target, Array.Empty<DownloadFile>(), "Custom", () => File.Exists(marker),
            async token =>
            {
                Directory.CreateDirectory(target);
                Directory.CreateDirectory(tools);
                var staging = Path.Combine(target, "staging");
                if (Directory.Exists(staging)) Directory.Delete(staging, true);
                Directory.CreateDirectory(staging);

                var runtime = Path.Combine(staging, "runtime.tar.bz2");
                await FetchVerifiedAsync(releases + "v2.0.4/sherpa-onnx-v2.0.4-win-x64-shared-MT-Release.tar.bz2", runtime, "111d4a471e049b65137bef589837f4fdcab4d4732cc4e4a7f2412f16063d41bc", token);
                var model = Path.Combine(staging, "model.tar.bz2");
                await FetchVerifiedAsync(releases + "asr-models/" + package + ".tar.bz2", model, "45894326b0394a80b928be7f80dad937e94275acd0ebbd8de356c95f4d539f9d", token);

                Log("Распаковываю Parakeet…");
                await ExtractAsync(runtime, staging, token);
                await ExtractAsync(model, staging, token);
                var bin = Path.Combine(staging, "sherpa-onnx-v2.0.4-win-x64-shared-MT-Release", "bin");
                foreach (var file in new[] { "sherpa-onnx-vad-with-offline-asr.exe", "onnxruntime.dll", "onnxruntime_providers_shared.dll" })
                    File.Move(Path.Combine(bin, file), Path.Combine(tools, file), true);
                foreach (var file in new[] { "encoder.int8.onnx", "encoder.int8.weights", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt" })
                    File.Move(Path.Combine(staging, package, file), Path.Combine(target, file), true);
                await FetchVerifiedAsync("https://raw.githubusercontent.com/dkaraush/tinyasr/82df8aaa266baacd80f54f80459028dd24e55b31/models/silero_vad.onnx.gz",
                    Path.Combine(staging, "vad.gz"), "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13", token);
                await using (var gzip = new System.IO.Compression.GZipStream(File.OpenRead(Path.Combine(staging, "vad.gz")), System.IO.Compression.CompressionMode.Decompress))
                await using (var output = File.Create(Path.Combine(target, "silero_vad.onnx")))
                    await gzip.CopyToAsync(output, token);
                Directory.Delete(staging, true);
                await File.WriteAllTextAsync(marker, package, token);
            }));
    }

    private async Task FetchVerifiedAsync(string url, string path, string sha256, CancellationToken token)
    {
        if (File.Exists(path) && HashMatches(path, sha256)) return;
        Log("Загружаю " + url[(url.LastIndexOf('/') + 1)..]);
        var part = path + ".part";
        using (var response = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, token))
        {
            response.EnsureSuccessStatusCode();
            var total = response.Content.Headers.ContentLength;
            await using var input = await response.Content.ReadAsStreamAsync(token);
            await using var output = File.Create(part);
            var buffer = new byte[1 << 20];
            long done = 0, reported = 0;
            int read;
            while ((read = await input.ReadAsync(buffer, token)) > 0)
            {
                await output.WriteAsync(buffer.AsMemory(0, read), token);
                done += read;
                if (done - reported >= 50_000_000)
                {
                    reported = done;
                    Log($"  {done / 1_000_000} МБ" + (total > 0 ? $" из {total / 1_000_000}" : ""));
                }
            }
        }
        if (!await Task.Run(() => HashMatches(part, sha256), token))
        {
            File.Delete(part);
            throw new InvalidDataException("SHA-256 не совпадает: " + url);
        }
        File.Move(part, path, true);
    }

    private async Task ExtractAsync(string archive, string directory, CancellationToken token)
    {
        // tar.exe входит в Windows 10 1803 и новее; bzip2 встроенными средствами .NET не читается.
        await RunLoggedAsync(Path.Combine(Environment.SystemDirectory, "tar.exe"),
            new[] { "-xf", Path.GetFileName(archive) }, directory, token);
    }

    private Task InstallPythonAsync(string component, CancellationToken token) => RunLoggedAsync("powershell.exe",
        new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", Path.Combine(appRoot, "Scripts", "Install_Python.ps1"),
                "-AppRoot", appRoot.TrimEnd('\\'), "-Component", component }, appRoot, token);

    private async Task RunLoggedAsync(string exe, IEnumerable<string> args, string directory, CancellationToken token)
    {
        var psi = new ProcessStartInfo(exe) { WorkingDirectory = directory, UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, StandardOutputEncoding = System.Text.Encoding.UTF8, StandardErrorEncoding = System.Text.Encoding.UTF8 };
        foreach (var a in args) psi.ArgumentList.Add(a);
        using var process = new Process { StartInfo = psi };
        process.OutputDataReceived += (_, e) => { if (e.Data != null) Log(e.Data); };
        process.ErrorDataReceived += (_, e) => { if (e.Data != null) Log(e.Data); };
        process.Start();
        process.BeginOutputReadLine();
        process.BeginErrorReadLine();
        try { await process.WaitForExitAsync(token); }
        catch (OperationCanceledException) { process.Kill(true); throw; }
        if (process.ExitCode != 0) throw new IOException("Установка не завершена, см. журнал.");
    }

    private void AddPiperVoice(string voiceName, string fileName, string modelSha256, string licenseNote)
    {
        const string repo = "https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/";
        const string mirror = "https://hf-mirror.com/rhasspy/piper-voices/resolve/main/ru/ru_RU/";
        var id = voiceName.ToLowerInvariant();
        var folder = id + "/medium/";
        var files = new List<DownloadFile>
        {
            new(fileName, repo + folder + fileName, mirror + folder + fileName, modelSha256),
            new(fileName + ".json", repo + folder + fileName + ".json", mirror + folder + fileName + ".json", null),
            new("MODEL_CARD", repo + folder + "MODEL_CARD", mirror + folder + "MODEL_CARD", null)
        };
        catalog.Add(new DownloadItem($"Piper · русский голос {voiceName} medium",
            licenseNote + " Файл ONNX проверяется по SHA-256, JSON — по структуре.",
            Path.Combine(appRoot, "Models", "Piper"), files, "Piper"));
    }

    private void AddWhisper(string model, string file, string size, string relative, string sha1)
    {
        var url = $"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/{file}";
        var mirror = $"https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/{file}";
        catalog.Add(new DownloadItem($"Whisper {model} · {size}", $"Официальный репозиторий whisper.cpp. Файл будет сохранён в {relative}. После загрузки проверяются контрольная сумма, заголовок GGML и размер.", Path.Combine(appRoot,"Models","Whisper"), new[]{ new DownloadFile(file,url,mirror,sha1) }, "Whisper"));
    }

    private async void ComponentBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (ComponentBox.SelectedItem is not DownloadItem item) return;
        DescriptionText.Text = item.Description;
        FolderText.Text = "Папка: " + item.TargetDirectory;
        StatusText.Text = "Проверка локальных файлов…";
        var ready = await Task.Run(() => IsReady(item));
        if (!ReferenceEquals(ComponentBox.SelectedItem,item)) return;
        StatusText.Text = ready ? "Все файлы уже установлены" : "Есть отсутствующие или неполные файлы";
        DownloadProgress.Value = ready ? 100 : 0;
        PercentText.Text = ready ? "100%" : "0%";
    }

    private static bool IsReady(DownloadItem item) => item.Installed?.Invoke() ?? item.Files.All(f => IsInstalled(item, f));

    private static bool IsInstalled(DownloadItem item, DownloadFile f)
    {
        var path = Path.Combine(item.TargetDirectory,f.Name);
        if (!File.Exists(path)) return false;
        if (new FileInfo(path).Length < MinimumSize(f.Name)) return false;
        if (!string.IsNullOrWhiteSpace(f.Sha256)) return HashMatches(path,f.Sha256);
        if (item.Kind == "Whisper") return HasGgmlHeader(path);
        if (f.Name.EndsWith(".json",StringComparison.OrdinalIgnoreCase)) { try { using var _ = System.Text.Json.JsonDocument.Parse(File.ReadAllText(path)); return true; } catch { return false; } }
        return true;
    }

    private static bool HashMatches(string path,string expected)
    {
        try { using var stream=File.OpenRead(path); var hash=Convert.ToHexString(expected.Length==40 ? SHA1.HashData(stream) : SHA256.HashData(stream)).ToLowerInvariant(); return hash.Equals(expected,StringComparison.OrdinalIgnoreCase); }
        catch { return false; }
    }

    private static bool HasGgmlHeader(string path)
    {
        // GGML magic values are 32-bit integers written in little-endian order.
        // For example 0x67676d6c is stored as bytes "lmgg", not ASCII "ggml".
        try
        {
            using var stream = File.OpenRead(path);
            Span<byte> header = stackalloc byte[4];
            if (stream.Read(header) != 4) return false;
            var signature = System.Text.Encoding.ASCII.GetString(header);
            return signature is "lmgg" or "fmgg" or "tjgg" or "ggml" or "ggmf" or "ggjt";
        }
        catch { return false; }
    }

    private async void DownloadButton_Click(object sender,RoutedEventArgs e)
    {
        if (downloading || ComponentBox.SelectedItem is not DownloadItem item) return;
        downloading=true; activeCts=new CancellationTokenSource(); DownloadButton.IsEnabled=false; RemoveButton.IsEnabled=false; CancelButton.IsEnabled=true; ComponentBox.IsEnabled=false;
        try
        {
            Directory.CreateDirectory(item.TargetDirectory);
            if (item.Installer != null)
            {
                if (!await Task.Run(() => IsReady(item))) { StatusText.Text = "Установка…"; await item.Installer(activeCts.Token); }
                StatusText.Text = "Компонент установлен"; Log("Готово.");
                return;
            }
            long totalBytes=0; foreach(var f in item.Files) if(File.Exists(Path.Combine(item.TargetDirectory,f.Name))) totalBytes+=new FileInfo(Path.Combine(item.TargetDirectory,f.Name)).Length;
            var knownLengths = new Dictionary<string,long>();
            foreach(var file in item.Files)
            {
                activeCts.Token.ThrowIfCancellationRequested();
                var final=Path.Combine(item.TargetDirectory,file.Name);
                if(await Task.Run(() => IsInstalled(item,file),activeCts.Token)){Log($"Уже проверен: {file.Name}");continue;}
                Log($"Подготовка: {file.Name}");
                var sources=new[]{file.PrimaryUrl,file.SecondaryUrl}.Where(x=>!string.IsNullOrWhiteSpace(x)).Distinct().ToArray();
                Exception? last=null; bool done=false;
                // Один проход на уникальный URL. Не повторяем тот же запрос дважды:
                // при ошибке проверки сразу переходим к зеркалу.
                for(int source=0;source<sources.Length&&!done;source++)
                {
                    try
                    {
                        Log($"Источник {source+1}/{sources.Length}: {new Uri(sources[source]).Host}");
                        var len=await DownloadOneAsync(sources[source],final,file,activeCts.Token,(received,expected,speed)=>
                        {
                            Dispatcher.Invoke(()=>{ var pct=expected>0?100.0*received/expected:0; DownloadProgress.Value=Math.Clamp(pct,0,99.9); PercentText.Text=$"{pct:0.0}%"; SpeedText.Text=speed; StatusText.Text=$"Загрузка {file.Name}: {FormatBytes(received)} / {(expected>0?FormatBytes(expected):"?")}"; });
                        });
                        knownLengths[file.Name]=len; done=true; Log("Проверка завершена: "+file.Name);
                    }
                    catch(OperationCanceledException) when(activeCts.IsCancellationRequested){throw;}
                    catch(Exception ex){last=ex;Log("Источник не сработал; будет проверен следующий адрес: "+ex.Message);}
                }
                if(!done) throw new IOException($"Не удалось загрузить {file.Name} из всех доступных источников. Последняя ошибка: {last?.Message}");
            }
            DownloadProgress.Value=100; PercentText.Text="100%"; SpeedText.Text=""; StatusText.Text="Компонент установлен и проверен"; Log("Готово: все файлы компонента проверены.");
        }
        catch(OperationCanceledException){StatusText.Text="Загрузка отменена; временные .part-файлы сохранены для докачки";Log("Загрузка отменена пользователем. Незавершённые файлы сохранены.");}
        catch(Exception ex){StatusText.Text="Ошибка загрузки";Log("ОШИБКА: "+ex.Message);MessageBox.Show(this,ex.Message,"Менеджер компонентов",MessageBoxButton.OK,MessageBoxImage.Warning);}
        finally{activeCts?.Dispose();activeCts=null;downloading=false;DownloadButton.IsEnabled=true;RemoveButton.IsEnabled=true;CancelButton.IsEnabled=false;ComponentBox.IsEnabled=true;if(ComponentBox.SelectedItem is DownloadItem selected){var ready=await Task.Run(() => IsReady(selected));StatusText.Text=ready?"Все файлы уже установлены":"Есть отсутствующие или неполные файлы";DownloadProgress.Value=ready?100:0;PercentText.Text=ready?"100%":"0%";}}
    }

    private async Task<long> DownloadOneAsync(string url,string finalPath,DownloadFile file,CancellationToken token,Action<long,long,string> progress)
    {
        var part=finalPath+".part"; long existing=File.Exists(part)?new FileInfo(part).Length:0;
        using var request=new HttpRequestMessage(HttpMethod.Get,url); if(existing>0)request.Headers.Range=new System.Net.Http.Headers.RangeHeaderValue(existing,null);
        using var connectCts=CancellationTokenSource.CreateLinkedTokenSource(token); connectCts.CancelAfter(TimeSpan.FromSeconds(45));
        HttpResponseMessage response;
        try { response=await http.SendAsync(request,HttpCompletionOption.ResponseHeadersRead,connectCts.Token); }
        catch(OperationCanceledException) when(!token.IsCancellationRequested){throw new TimeoutException("Источник не начал отдавать файл за 45 секунд.");}
        using var responseScope=response;
        response.EnsureSuccessStatusCode();
        var mediaType = response.Content.Headers.ContentType?.MediaType;
        if (string.Equals(mediaType, "text/html", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(mediaType, "application/xhtml+xml", StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("Сервер вернул HTML-страницу вместо файла модели.");
        bool append=existing>0 && response.StatusCode==HttpStatusCode.PartialContent && response.Content.Headers.ContentRange?.From==existing;
        if(!append)existing=0;
        var expected=response.Content.Headers.ContentLength.HasValue?response.Content.Headers.ContentLength.Value+existing:0;
        await using var input=await response.Content.ReadAsStreamAsync(token);
        await using(var output=new FileStream(part,append?FileMode.Append:FileMode.Create,FileAccess.Write,FileShare.None,1024*128,true))
        {
            var buffer=new byte[1024*128];long received=existing;var sw=Stopwatch.StartNew();long lastBytes=received;var lastTime=sw.Elapsed;
            while(true)
            {
                using var readCts=CancellationTokenSource.CreateLinkedTokenSource(token);readCts.CancelAfter(TimeSpan.FromSeconds(45));
                int n;try{n=await input.ReadAsync(buffer,readCts.Token);}catch(OperationCanceledException) when(!token.IsCancellationRequested){throw new TimeoutException("45 секунд нет новых данных от источника.");}
                if(n==0)break;await output.WriteAsync(buffer.AsMemory(0,n),token);received+=n;
                if(sw.Elapsed-lastTime>=TimeSpan.FromSeconds(1)){var speed=(received-lastBytes)/(sw.Elapsed-lastTime).TotalSeconds;progress(received,expected,$"{FormatBytes((long)speed)}/с");lastBytes=received;lastTime=sw.Elapsed;}
            }
        }
        if(file.Sha256 is not null && !await Task.Run(() => HashMatches(part,file.Sha256),token)){File.Delete(part);throw new InvalidDataException("SHA-256 не совпадает; повреждённая загрузка удалена, будет проверен следующий источник.");}
        if(file.Name.EndsWith(".bin",StringComparison.OrdinalIgnoreCase) && !HasGgmlHeader(part)){File.Delete(part);throw new InvalidDataException("Неверная сигнатура GGML. Файл отклонён; будет проверен другой источник.");}
        var length=new FileInfo(part).Length;
        if(length<MinimumSize(file.Name)){File.Delete(part);throw new InvalidDataException($"Файл меньше ожидаемого минимального размера ({FormatBytes(MinimumSize(file.Name))}); вероятно, загрузка оборвалась или сервер вернул страницу ошибки.");}
        if(file.Name.EndsWith(".json",StringComparison.OrdinalIgnoreCase)){try{using var _=System.Text.Json.JsonDocument.Parse(await File.ReadAllTextAsync(part,token));}catch{File.Delete(part);throw new InvalidDataException("JSON-конфигурация повреждена.");}}
        if(File.Exists(finalPath))File.Delete(finalPath);File.Move(part,finalPath);return length;
    }

    private static long MinimumSize(string name) => name switch
    {
        "ggml-base.bin" => 100L*1024*1024,
        "ggml-small.bin" => 300L*1024*1024,
        "ggml-medium.bin" => 1024L*1024*1024,
        "ggml-large-v3.bin" => 2L*1024*1024*1024,
        "encoder.int8.onnx" => 500L*1024*1024,
        "decoder.int8.onnx" => 8L*1024*1024,
        "joiner.int8.onnx" => 4L*1024*1024,
        "tokens.txt" => 50L*1024,
        "MODEL_CARD" => 128,
        "ru_RU-ruslan-medium.onnx" => 40L*1024*1024,
        "ru_RU-ruslan-medium.onnx.json" => 1024,
        "ru_RU-denis-medium.onnx" => 50L*1024*1024,
        "ru_RU-dmitri-medium.onnx" => 50L*1024*1024,
        "ru_RU-irina-medium.onnx" => 50L*1024*1024,
        _ when name.EndsWith(".onnx.json", StringComparison.OrdinalIgnoreCase) => 1024,
        _ => 1024L*1024
    };

    private void RemoveButton_Click(object sender, RoutedEventArgs e)
    {
        if (downloading || ComponentBox.SelectedItem is not DownloadItem item) return;

        // Не позволяем удалить компоненты минимального рабочего комплекта.
        if (item.Name.StartsWith("Whisper base", StringComparison.OrdinalIgnoreCase) ||
            item.Name.Contains("Bergamot en-ru") ||
            item.Name.StartsWith("Piper · русский голос Ruslan medium", StringComparison.OrdinalIgnoreCase))
        {
            MessageBox.Show(this, "Этот компонент входит в базовый рабочий комплект и не может быть удалён через менеджер.",
                "Менеджер компонентов", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }

        var modelsRoot = Path.GetFullPath(Path.Combine(appRoot, "Models")) + Path.DirectorySeparatorChar;
        var target = Path.GetFullPath(item.TargetDirectory);
        var isSilero = target.Equals(Path.GetFullPath(Path.Combine(appRoot, "Tools", "Silero")), StringComparison.OrdinalIgnoreCase);
        if (!isSilero && !target.StartsWith(modelsRoot, StringComparison.OrdinalIgnoreCase))
        {
            MessageBox.Show(this, "Удаление за пределами папки Models запрещено.",
                "Менеджер компонентов", MessageBoxButton.OK, MessageBoxImage.Error);
            return;
        }

        var answer = MessageBox.Show(this,
            $"Удалить компонент «{item.Name}»?\n\nБудут удалены только перечисленные файлы компонента и их .part-копии. Настройки и Output не затрагиваются.",
            "Удаление компонента", MessageBoxButton.YesNo, MessageBoxImage.Warning);
        if (answer != MessageBoxResult.Yes) return;

        try
        {
            if (item.Kind == "Custom" && item.Files.Count == 0 && Directory.Exists(target)) Directory.Delete(target, true);
            foreach (var file in item.Files)
            {
                foreach (var suffix in new[] { "", ".part" })
                {
                    var path = Path.Combine(target, file.Name + suffix);
                    if (File.Exists(path)) File.Delete(path);
                }
            }
            Log("Компонент удалён: " + item.Name);
            DownloadProgress.Value = 0;
            PercentText.Text = "0%";
            StatusText.Text = "Компонент удалён";
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, ex.Message, "Не удалось удалить компонент",
                MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    private void CancelButton_Click(object sender,RoutedEventArgs e)=>activeCts?.Cancel();
    private void CloseButton_Click(object sender,RoutedEventArgs e){if(downloading){MessageBox.Show(this,"Сначала отмените загрузку.","YouTolmach");return;}Close();}
    private void Log(string message)=>Dispatcher.Invoke(()=>{LogBox.AppendText($"[{DateTime.Now:HH:mm:ss}] {message}{Environment.NewLine}");LogBox.ScrollToEnd();});
    private static string FormatBytes(long bytes){string[] u={"Б","КБ","МБ","ГБ"};double v=bytes;int i=0;while(v>=1024&&i<u.Length-1){v/=1024;i++;}return $"{v:0.0} {u[i]}";}

    private sealed record DownloadFile(string Name,string PrimaryUrl,string SecondaryUrl,string? Sha256);
    private sealed record DownloadItem(string Name,string Description,string TargetDirectory,IReadOnlyList<DownloadFile> Files,string Kind,Func<bool>? Installed=null,Func<CancellationToken,Task>? Installer=null);
}
