using System.IO;
using System.Text.Json;
using BergamotTranslatorSharp;

namespace YouTolmach;

internal delegate Task PythonRunner(string script, params string[] args);

/// <summary>Any translator into Russian: one output line for every input line.</summary>
internal interface ITranslator
{
    string Name { get; }
    IEnumerable<string> RequiredFiles { get; }
    Task<IReadOnlyList<string>> TranslateAsync(IReadOnlyList<string> texts);
}

internal sealed class BergamotTranslator : ITranslator
{
    private readonly string config;
    public BergamotTranslator(string config) => this.config = config;
    public string Name => "Bergamot en→ru";
    public IEnumerable<string> RequiredFiles => new[] { config };

    public Task<IReadOnlyList<string>> TranslateAsync(IReadOnlyList<string> texts) => Task.Run<IReadOnlyList<string>>(() =>
    {
        using var service = new BlockingService(config);
        return service.Translate(texts.ToArray()).ToList();
    });
}

/// <summary>Direct OPUS-MT model (es, fr, de → ru) run by CTranslate2 in the bundled Python.</summary>
internal sealed class OpusMtTranslator : ITranslator
{
    private readonly string root, code;
    private readonly PythonRunner python;
    public OpusMtTranslator(string root, string code, PythonRunner python) { this.root = root; this.code = code; this.python = python; }
    public string Name => $"OPUS-MT {code}→ru";
    private string ModelDirectory => Path.Combine(root, "Models", "OpusMT", code + "-ru");

    public IEnumerable<string> RequiredFiles => new[]
    {
        Path.Combine(root, "Tools", "Python", "translator.ok"),
        Path.Combine(ModelDirectory, "model.bin"), Path.Combine(ModelDirectory, "config.json"),
        Path.Combine(ModelDirectory, "shared_vocabulary.json"), Path.Combine(ModelDirectory, "source.spm"),
        Path.Combine(ModelDirectory, "target.spm"), Path.Combine(ModelDirectory, "source_prefix.txt")
    };

    public async Task<IReadOnlyList<string>> TranslateAsync(IReadOnlyList<string> texts)
    {
        var job = Path.Combine(root, "Temp", "translate_job.json");
        var result = Path.Combine(root, "Temp", "translate_result.json");
        File.Delete(result);
        // Относительный путь модели: нативной библиотеке не мешает кириллица в пути установки.
        await File.WriteAllTextAsync(job, JsonSerializer.Serialize(new { model = Path.GetRelativePath(root, ModelDirectory), texts, @out = result }));
        await python("translate_direct.py", job);
        return JsonSerializer.Deserialize<List<string>>(await File.ReadAllTextAsync(result))
            ?? throw new InvalidDataException("Переводчик вернул пустой результат.");
    }
}
