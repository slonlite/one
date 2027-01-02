using System.Globalization;
using System.IO;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace YouTolmach;

public partial class MainWindow
{
    /// <summary>Speech recognition engine: 16 kHz mono WAV in, timed phrases out.
    /// To add an engine, implement this and add it to CreateRecognizer and AsrEngineBox.</summary>
    private interface ISpeechRecognizer
    {
        string Name { get; }
        IEnumerable<string> RequiredFiles { get; }
        Task<List<Segment>> RecognizeAsync(string wav);
    }

    private ISpeechRecognizer CreateRecognizer(SourceLanguage language) => AsrEngineBox.SelectedIndex switch
    {
        1 => new TinyAsrRecognizer(this, language),
        2 => new ParakeetRecognizer(this),
        _ => new WhisperRecognizer(this, language, ResolveWhisperModel(), WhisperBackendBox.SelectedIndex == 1)
    };

    private static async Task<List<Segment>> ReadSegmentsFile(string path)
    {
        using var json = JsonDocument.Parse(await File.ReadAllTextAsync(path));
        return ReadSegments(json.RootElement);
    }

    private sealed class WhisperRecognizer : ISpeechRecognizer
    {
        private readonly MainWindow app;
        private readonly SourceLanguage language;
        private readonly string model;
        private readonly bool forceCpu;

        public WhisperRecognizer(MainWindow app, SourceLanguage language, string model, bool forceCpu)
        { this.app = app; this.language = language; this.model = model; this.forceCpu = forceCpu; }

        public string Name => "Whisper";
        public IEnumerable<string> RequiredFiles => new[] { model };

        public async Task<List<Segment>> RecognizeAsync(string wav)
        {
            var jsonBase = Path.Combine(app.TempDirectory, "asr");
            var args = new List<string>
            {
                "-m", model, "-f", wav, "-oj", "-of", jsonBase, "-l", language.Code,
                "-t", Math.Max(2, Environment.ProcessorCount - 1).ToString()
            };
            // Отдельная CPU-сборка не зависит ни от Vulkan, ни от Visual C++ Redistributable.
            var cpuExe = Path.Combine(app.root, "Tools", "whisper-cpu", "whisper-cli.exe");
            var cpuOnly = forceCpu || !File.Exists(Path.Combine(Environment.SystemDirectory, "vulkan-1.dll"));
            if (!cpuOnly)
            {
                app.Log("Whisper: пробую Vulkan/GPU; при ошибке будет автоматический переход на CPU.");
                var gpu = await app.RunAsync(app.FindTool("whisper-cli.exe"), args, app.Log);
                if (gpu.Code != 0)
                {
                    app.Log("Whisper GPU завершился с ошибкой. Повторяю распознавание на CPU.");
                    cpuOnly = true;
                    File.Delete(jsonBase + ".json");
                }
            }
            if (cpuOnly)
            {
                args.Add("-ng");
                await app.MustRun(File.Exists(cpuExe) ? cpuExe : app.FindTool("whisper-cli.exe"), args);
            }
            return await ReadSegmentsFile(jsonBase + ".json");
        }
    }

    private sealed class TinyAsrRecognizer : ISpeechRecognizer
    {
        private readonly MainWindow app;
        private readonly SourceLanguage language;
        public TinyAsrRecognizer(MainWindow app, SourceLanguage language) { this.app = app; this.language = language; }

        public string Name => "TinyASR";
        private string Exe => Path.Combine(app.root, "Tools", "TinyASR", "tinyasr-cli.exe");
        private string Model => Path.Combine(app.root, "Models", "TinyASR", language.TinyAsrModel + ".tzf");
        private string Vad => Path.Combine(app.root, "Models", "TinyASR", "silero_vad.onnx");
        public IEnumerable<string> RequiredFiles => new[] { Exe, Model, Vad };

        public async Task<List<Segment>> RecognizeAsync(string wav)
        {
            var json = Path.Combine(app.TempDirectory, "asr.json");
            await app.MustRun(Exe, new[] { Model, Vad, language.Code, wav, json });
            return await ReadSegmentsFile(json);
        }
    }

    /// <summary>NVIDIA Parakeet TDT 0.6B v3 through sherpa-onnx. Detects the language itself.</summary>
    private sealed class ParakeetRecognizer : ISpeechRecognizer
    {
        private static readonly Regex Line = new(@"^(\d+\.\d+) -- (\d+\.\d+): (.*)$", RegexOptions.Compiled);
        private readonly MainWindow app;
        public ParakeetRecognizer(MainWindow app) => this.app = app;

        public string Name => "Parakeet";
        private string Exe => Path.Combine(app.root, "Tools", "Parakeet", "sherpa-onnx-vad-with-offline-asr.exe");
        private string Model(string file) => Path.Combine(app.root, "Models", "Parakeet", file);
        public IEnumerable<string> RequiredFiles => new[]
        {
            Exe, Model("encoder.int8.onnx"), Model("encoder.int8.weights"), Model("decoder.int8.onnx"),
            Model("joiner.int8.onnx"), Model("tokens.txt"), Model("silero_vad.onnx")
        };

        public async Task<List<Segment>> RecognizeAsync(string wav)
        {
            // Программа запускается из каталога приложения: относительные пути не зависят от кириллицы в имени пользователя.
            string Relative(string path) => Path.GetRelativePath(app.root, path);
            var result = await app.RunAsync(Exe, new[]
            {
                "--silero-vad-model=" + Relative(Model("silero_vad.onnx")),
                "--silero-vad-max-speech-duration=15",
                "--encoder=" + Relative(Model("encoder.int8.onnx")),
                "--decoder=" + Relative(Model("decoder.int8.onnx")),
                "--joiner=" + Relative(Model("joiner.int8.onnx")),
                "--tokens=" + Relative(Model("tokens.txt")),
                "--model-type=nemo_transducer",
                "--num-threads=" + Math.Clamp(Environment.ProcessorCount - 1, 1, 8),
                Relative(wav)
            }, app.Log);
            if (result.Code != 0) throw new Exception("Parakeet завершился с кодом " + result.Code + Environment.NewLine + result.Text);

            var segments = new List<Segment>();
            foreach (var line in result.Text.Split('\n'))
            {
                var m = Line.Match(line.Trim());
                if (!m.Success || m.Groups[3].Value.Trim().Length == 0) continue;
                double Seconds(int group) => double.Parse(m.Groups[group].Value, CultureInfo.InvariantCulture);
                segments.Add(new Segment(Seconds(1), Math.Max(Seconds(1) + .2, Seconds(2)), m.Groups[3].Value.Trim()));
            }
            return segments.OrderBy(s => s.Start).ToList();
        }
    }
}
