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
        AddWhisper("base", "ggml-base.bin", "~148 МБ", "Models/Whisper/ggml-base.bin");
        AddWhisper("small", "ggml-small.bin", "~466 МБ", "Models/Whisper/ggml-small.bin");
        AddWhisper("medium", "ggml-medium.bin", "~1,5 ГБ", "Models/Whisper/ggml-medium.bin");
        AddWhisper("large-v3", "ggml-large-v3.bin", "~3,1 ГБ", "Models/Whisper/ggml-large-v3.bin");

        const string revision = "876ff91b4ab4b89c328afdb2b27ff879d3e42f87";
        const string repo = "https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/" + revision + "/";
        const string mirror = "https://hf-mirror.com/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/" + revision + "/";
        var pfiles = new List<DownloadFile>
        {
            new("encoder.int8.onnx", repo+"encoder.int8.onnx", mirror+"encoder.int8.onnx", "acfc2b4456377e15d04f0243af540b7fe7c992f8d898d751cf134c3a55fd2247"),
            new("decoder.int8.onnx", repo+"decoder.int8.onnx", mirror+"decoder.int8.onnx", "179e50c43d1a9de79c8a24149a2f9bac6eb5981823f2a2ed88d655b24248db4e"),
            new("joiner.int8.onnx", repo+"joiner.int8.onnx", mirror+"joiner.int8.onnx", "3164c13fc2821009440d20fcb5fdc78bff28b4db2f8d0f0b329101719c0948b3"),
            new("tokens.txt", repo+"tokens.txt", mirror+"tokens.txt", "d58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d")
        };
        catalog.Add(new DownloadItem("Parakeet TDT 0.6B v3 · INT8 · CPU", "Экспериментальный пакет мультиязычной модели (25 языков), около 670 МБ. Файлы можно установить и удалить, но текущий конвейер YouTolmach пока не переключается на Parakeet: интеграция движка будет отдельным этапом. Это не готовая замена Whisper.", Path.Combine(appRoot,"Models","Parakeet","tdt-0.6b-v3-int8"), pfiles, "Parakeet CPU/ONNX"));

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

    private void AddWhisper(string model, string file, string size, string relative)
    {
        var url = $"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/{file}";
        var mirror = $"https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/{file}";
        catalog.Add(new DownloadItem($"Whisper {model} · {size}", $"Официальный репозиторий whisper.cpp. Файл будет сохранён в {relative}. После загрузки проверяется заголовок GGML и размер.", Path.Combine(appRoot,"Models","Whisper"), new[]{ new DownloadFile(file,url,mirror,null) }, "Whisper"));
    }

    private async void ComponentBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (ComponentBox.SelectedItem is not DownloadItem item) return;
        DescriptionText.Text = item.Description;
        FolderText.Text = "Папка: " + item.TargetDirectory;
        StatusText.Text = "Проверка локальных файлов…";
        var ready = await Task.Run(() => item.Files.All(f => IsInstalled(item,f)));
        if (!ReferenceEquals(ComponentBox.SelectedItem,item)) return;
        StatusText.Text = ready ? "Все файлы уже установлены" : "Есть отсутствующие или неполные файлы";
        DownloadProgress.Value = ready ? 100 : 0;
        PercentText.Text = ready ? "100%" : "0%";
    }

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
        try { using var stream=File.OpenRead(path); var hash=Convert.ToHexString(SHA256.HashData(stream)).ToLowerInvariant(); return hash.Equals(expected,StringComparison.OrdinalIgnoreCase); }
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
        finally{activeCts?.Dispose();activeCts=null;downloading=false;DownloadButton.IsEnabled=true;RemoveButton.IsEnabled=true;CancelButton.IsEnabled=false;ComponentBox.IsEnabled=true;if(ComponentBox.SelectedItem is DownloadItem selected){var ready=await Task.Run(() => selected.Files.All(f=>IsInstalled(selected,f)));StatusText.Text=ready?"Все файлы уже установлены":"Есть отсутствующие или неполные файлы";DownloadProgress.Value=ready?100:0;PercentText.Text=ready?"100%":"0%";}}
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
            item.Name.StartsWith("Piper · русский голос Ruslan medium", StringComparison.OrdinalIgnoreCase))
        {
            MessageBox.Show(this, "Этот компонент входит в базовый рабочий комплект и не может быть удалён через менеджер.",
                "Менеджер компонентов", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }

        var modelsRoot = Path.GetFullPath(Path.Combine(appRoot, "Models")) + Path.DirectorySeparatorChar;
        var target = Path.GetFullPath(item.TargetDirectory);
        if (!target.StartsWith(modelsRoot, StringComparison.OrdinalIgnoreCase))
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
    private sealed record DownloadItem(string Name,string Description,string TargetDirectory,IReadOnlyList<DownloadFile> Files,string Kind);
}
