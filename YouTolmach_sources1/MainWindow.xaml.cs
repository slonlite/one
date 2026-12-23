using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Microsoft.Win32;

namespace YouTolmach;

public partial class MainWindow : Window
{
    private readonly string root = AppContext.BaseDirectory;
    private bool busy;
    private string? selectedWhisperModel;
    private string outputDir = "";
    private static readonly Regex DlProgress = new(@"\[download\]\s+(?<p>\d+(?:\.\d+)?)%.*?(?:at\s+(?<speed>[^ ]+))?.*?(?:ETA\s+(?<eta>[^ ]+))?", RegexOptions.Compiled);

    public MainWindow()
    {
        InitializeComponent(); outputDir = Path.Combine(root, "Output");
        VolumeSlider.ValueChanged += (_, _) => VolumeLabel.Text = $"{VolumeSlider.Value:0}%";
        Log("YouTolmach v0.04 запущен.");
        Log("Локальная обработка: Whisper → Argos Translate → Piper → FFmpeg.");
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
    private string GetUrl()
    {
        var u = UrlBox.Text.Trim(); if (!Uri.TryCreate(u, UriKind.Absolute, out var x) || !(x.Host == "youtu.be" || x.Host.EndsWith("youtube.com", StringComparison.OrdinalIgnoreCase))) throw new InvalidOperationException("Введите корректную ссылку YouTube."); return u;
    }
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
        var a = new List<string>{"--no-warnings","--no-playlist","--newline"};
        var browser = (BrowserBox.SelectedItem as ComboBoxItem)?.Content?.ToString() ?? "Opera";
        if(browser!="Без cookies") { var b=browser switch {"Opera GX"=>"opera_gx","Chrome"=>"chrome","Edge"=>"edge","Firefox"=>"firefox",_=>"opera"}; a.Add("--cookies-from-browser"); a.Add(b); }
        a.AddRange(new[]{"--remote-components","ejs:github","--js-runtimes","deno"});
        if(metadata) a.AddRange(new[]{"--dump-single-json","--skip-download"});
        else { a.AddRange(new[]{"-f","bv*+ba/b","--merge-output-format","mkv","--ffmpeg-location",Path.GetDirectoryName(FindTool("ffmpeg.exe"))!,"-o",Path.Combine(root,"Temp","%(title).120B_%(id)s.%(ext)s")}); }
        a.Add(url); return a;
    }
    private void ToolsButton_Click(object s,RoutedEventArgs e)
    {
        foreach(var n in new[]{"yt-dlp.exe","ffmpeg.exe","ffprobe.exe","whisper-cli.exe","piper.exe","python.exe"}) Log(File.Exists(Path.Combine(root,"Tools",n))?"Найден "+n:"Не найден "+n);
        foreach(var n in new[]{"ggml-base.bin","ggml-small.bin","ggml-medium.bin","ggml-large-v3.bin"}) Log(File.Exists(Path.Combine(root,"Models","Whisper",n))?"Найдена модель Whisper "+n:"Нет модели Whisper "+n);
        Log(File.Exists(Path.Combine(root,"Models","Piper","ru_RU-ruslan-medium.onnx"))?"Найдена модель Piper Ruslan":"Нет модели Piper Ruslan");
        if (!string.IsNullOrWhiteSpace(selectedWhisperModel)) Log("Выбранный файл Whisper: " + selectedWhisperModel);
    }
    private async void InfoButton_Click(object s,RoutedEventArgs e)
    {
        if(busy)return; try { busy=true; var r=await RunAsync(FindTool("yt-dlp.exe"),YtArgs(GetUrl(),true)); if(r.Code!=0)throw new Exception(r.Text); using var j=JsonDocument.Parse(r.Text); Log("Видео: "+j.RootElement.GetProperty("title").GetString()); Log("Продолжительность: "+j.RootElement.GetProperty("duration").ToString()+" сек"); } catch(Exception ex){Log("Ошибка: "+ex.Message);} finally{busy=false;}
    }
    private async void StartButton_Click(object s,RoutedEventArgs e)
    {
        if(busy)return; busy=true; StartButton.IsEnabled=false; InfoButton.IsEnabled=false;
        try
        {
            var url=GetUrl(); var model=ResolveWhisperModel(); var temp=Path.Combine(root,"Temp"); Directory.CreateDirectory(temp); Directory.CreateDirectory(outputDir);
            SetProgress(2,"Получение исходного видео…"); Log("Запускаю yt-dlp с EJS/Deno и выбранным браузером cookies.");
            var dl=await RunAsync(FindTool("yt-dlp.exe"),YtArgs(url,false),ln=>{var m=DlProgress.Match(ln); if(m.Success&&double.TryParse(m.Groups["p"].Value,CultureInfo.InvariantCulture,out var p))SetProgress(2+p*.28,"Загрузка: "+ln, m.Groups["eta"].Value); Log(ln);});
            if(dl.Code!=0)throw new Exception("Ошибка загрузки yt-dlp: "+dl.Text);
            var media=Directory.GetFiles(temp).Where(f=>new[]{".mkv",".mp4",".webm"}.Contains(Path.GetExtension(f).ToLowerInvariant())).OrderByDescending(File.GetLastWriteTimeUtc).FirstOrDefault()??throw new FileNotFoundException("Не найден загруженный файл в Temp.");
            var stem=Path.GetFileNameWithoutExtension(media); var wav=Path.Combine(temp,"source_16k.wav");
            SetProgress(32,"Извлечение аудио…"); await MustRun(FindTool("ffmpeg.exe"),new[]{"-y","-i",media,"-vn","-ac","1","-ar","16000","-c:a","pcm_s16le",wav});
            var jsonBase=Path.Combine(temp,"asr"); SetProgress(38,"Распознавание речи (Whisper)…");
            await MustRun(FindTool("whisper-cli.exe"),new[]{"-m",model,"-f",wav,"-oj","-of",jsonBase,"-l","en","-t",Math.Max(2,Environment.ProcessorCount-1).ToString()});
            var asr=JsonDocument.Parse(await File.ReadAllTextAsync(jsonBase+".json")); var segs=ReadSegments(asr.RootElement); if(segs.Count==0)throw new Exception("Whisper не вернул сегменты распознавания.");
            var translated=new List<(double Start,double End,string Text)>(); var py=FindTool("python.exe"); var helper=Path.Combine(root,"Tools","translate_segments.py"); if(!File.Exists(helper))throw new FileNotFoundException("Нет Tools\\translate_segments.py");
            SetProgress(55,"Перевод на русский (Argos Translate)…");
            foreach(var seg in segs){var input=Path.Combine(temp,"segment_in.txt");var output=Path.Combine(temp,"segment_out.txt");await File.WriteAllTextAsync(input,seg.Text);await MustRun(py,new[]{helper,"en","ru",input,output});var tr=(await File.ReadAllTextAsync(output)).Trim();if(tr.Length>0)translated.Add((seg.Start,seg.End,tr));}
            if(translated.Count==0)throw new Exception("Переводчик не вернул текст.");
            var voice=Path.Combine(root,"Models","Piper","ru_RU-ruslan-medium.onnx"); var voiceConfig=voice+".json"; if(!File.Exists(voice)||!File.Exists(voiceConfig))throw new FileNotFoundException("Добавьте русскую модель Piper и JSON в Models.");
            var pieces=new List<string>(); SetProgress(65,"Генерация русской озвучки (Piper)…");
            for(int i=0;i<translated.Count;i++){var t=translated[i];var txt=Path.Combine(temp,$"tts_{i:D5}.txt");var part=Path.Combine(temp,$"tts_{i:D5}.wav");await File.WriteAllTextAsync(txt,t.Text);await MustRun(FindTool("piper.exe"),new[]{"-m",voice,"-c",voiceConfig,"-f",part,"--input-file",txt});pieces.Add(part);SetProgress(65+20.0*(i+1)/translated.Count,$"Синтез речи: {i+1}/{translated.Count}…");}
            // Place each utterance at its original start time, then mix overlapping clips.
            var voiceTrack=Path.Combine(temp,"voice_ru.wav"); await BuildTimedVoice(pieces,translated,voiceTrack,FindTool("ffmpeg.exe"));
            var mixed=Path.Combine(temp,"voice_mix.wav"); var mode=ModeBox.SelectedIndex; var vol=VolumeSlider.Value/100.0;
            if(mode!=0) await MustRun(FindTool("ffmpeg.exe"),new[]{"-y","-i",media,"-i",voiceTrack,"-filter_complex",$"[0:a]volume={vol.ToString(CultureInfo.InvariantCulture)}[orig];[orig][1:a]amix=inputs=2:duration=first:dropout_transition=2[m]","-map","[m]","-c:a","pcm_s16le",mixed});
            SetProgress(92,"Добавление аудиодорожек в MKV…"); var final=Path.Combine(outputDir,stem+"_RU.mkv");
            var args=new List<string>{"-y","-i",media}; if(mode==0||mode==2)args.AddRange(new[]{"-i",voiceTrack}); if(mode==1||mode==2)args.AddRange(new[]{"-i",mixed}); args.AddRange(new[]{"-map","0:v?","-map","0:a?"});
            if(mode==0||mode==2)args.AddRange(new[]{"-map",mode==0?"1:a":"1:a","-metadata:s:a:1","title=Русский перевод"}); if(mode==1)args.AddRange(new[]{"-map","1:a","-metadata:s:a:1","title=Русский микс"}); if(mode==2)args.AddRange(new[]{"-map","2:a","-metadata:s:a:2","title=Русский микс"});
            args.AddRange(new[]{"-c","copy","-metadata","title="+stem+" (RU)",final}); await MustRun(FindTool("ffmpeg.exe"),args);
            SetProgress(100,"Готово!"); Log("Готово. Файл: "+final); StatusText.Text="Перевод создан успешно.";
        }
        catch(Exception ex){Log("ОШИБКА: "+ex.Message);SetProgress(0,"Ошибка обработки");MessageBox.Show(ex.Message,"YouTolmach",MessageBoxButton.OK,MessageBoxImage.Error);}
        finally{busy=false;StartButton.IsEnabled=true;InfoButton.IsEnabled=true;}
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
    private async Task BuildTimedVoice(List<string> pieces,List<(double Start,double End,string Text)> segs,string output,string ffmpeg)
    {
        var args=new List<string>{"-y"};foreach(var p in pieces){args.Add("-i");args.Add(p);}var filters=new List<string>();for(int i=0;i<pieces.Count;i++)filters.Add($"[{i}:a]adelay={(long)(segs[i].Start*1000)}|{(long)(segs[i].Start*1000)}[a{i}]");filters.Add(string.Concat(Enumerable.Range(0,pieces.Count).Select(i=>$"[a{i}]"))+$"amix=inputs={pieces.Count}:duration=longest:normalize=0[out]");args.AddRange(new[]{"-filter_complex",string.Join(";",filters),"-map","[out]","-c:a","pcm_s16le",output});await MustRun(ffmpeg,args);
    }
    private void ModelsButton_Click(object s, RoutedEventArgs e)
    {
        var w = new ModelManagerWindow(root) { Owner = this };
        w.ShowDialog();
    }

    private void PasteButton_Click(object s,RoutedEventArgs e){if(Clipboard.ContainsText())UrlBox.Text=Clipboard.GetText();}
    private void CopyLog_Click(object s,RoutedEventArgs e){Clipboard.SetText(LogBox.Text);}
    private void ClearLog_Click(object s,RoutedEventArgs e){LogBox.Clear();}
    private void OpenOutput_Click(object s,RoutedEventArgs e){Directory.CreateDirectory(outputDir);Process.Start(new ProcessStartInfo("explorer.exe",outputDir){UseShellExecute=true});}
}
