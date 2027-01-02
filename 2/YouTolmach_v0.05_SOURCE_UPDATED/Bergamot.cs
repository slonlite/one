using System.IO;
using System.IO.Compression;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json;

namespace YouTolmach;

/// <summary>Downloads a translation model listed in Mozilla's official registry.</summary>
internal static class BergamotModels
{
    private const string Registry = "https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/db/models.json";

    public static async Task InstallAsync(HttpClient http, string root, string pair, Action<string> log, CancellationToken token)
    {
        log("Читаю реестр моделей Mozilla…");
        using var registry = JsonDocument.Parse(await http.GetByteArrayAsync(Registry, token));
        var baseUrl = registry.RootElement.GetProperty("baseUrl").GetString()!;
        if (!baseUrl.StartsWith("https://storage.googleapis.com/", StringComparison.Ordinal))
            throw new InvalidDataException("Неожиданный адрес хранилища моделей: " + baseUrl);

        // "Release" и "Release Desktop" подходят для ПК; Android-варианты берутся только если других нет.
        var entry = registry.RootElement.GetProperty("models").GetProperty(pair).EnumerateArray()
            .Where(m => m.GetProperty("releaseStatus").GetString()?.StartsWith("Release", StringComparison.Ordinal) == true)
            .OrderBy(m => m.GetProperty("releaseStatus").GetString() == "Release Android" ? 1 : 0)
            .Cast<JsonElement?>().FirstOrDefault()
            ?? throw new InvalidDataException($"В реестре нет выпущенной модели {pair}.");
        var files = entry.GetProperty("files");

        var target = Path.Combine(root, "Models", "Bergamot", pair);
        Directory.CreateDirectory(target);
        // Пока config.yml отсутствует, модель считается неустановленной.
        File.Delete(Path.Combine(target, "config.yml"));

        async Task<string> Fetch(string key)
        {
            var info = files.GetProperty(key);
            var path = info.GetProperty("path").GetString()!;
            var name = Path.GetFileNameWithoutExtension(path); // без .gz
            var part = Path.Combine(target, name + ".part");
            log("Загружаю " + name);
            using (var response = await http.GetAsync($"{baseUrl}/{path}", HttpCompletionOption.ResponseHeadersRead, token))
            {
                response.EnsureSuccessStatusCode();
                await using var gzip = new GZipStream(await response.Content.ReadAsStreamAsync(token), CompressionMode.Decompress);
                await using var output = File.Create(part);
                await gzip.CopyToAsync(output, token);
            }
            if (info.TryGetProperty("uncompressedHash", out var expected))
            {
                string actual;
                await using (var stream = File.OpenRead(part))
                    actual = Convert.ToHexString(await SHA256.HashDataAsync(stream, token));
                if (!actual.Equals(expected.GetString(), StringComparison.OrdinalIgnoreCase))
                {
                    File.Delete(part);
                    throw new InvalidDataException("SHA-256 модели перевода не совпадает: " + name);
                }
            }
            File.Move(part, Path.Combine(target, name), true);
            return name;
        }

        var model = await Fetch("model");
        var shortlist = await Fetch("lexicalShortlist");
        string source, destination;
        if (files.TryGetProperty("vocab", out _)) source = destination = await Fetch("vocab");
        else { source = await Fetch("srcVocab"); destination = await Fetch("trgVocab"); }

        var config = string.Join("\n",
            "relative-paths: true", "models:", "- " + model, "vocabs:", "- " + source, "- " + destination,
            "shortlist:", "- " + shortlist, "- false", "beam-size: 1", "normalize: 1.0", "word-penalty: 0",
            "max-length-break: 128", "mini-batch-words: 1024", "workspace: 128", "max-length-factor: 2.0",
            "skip-cost: true", "cpu-threads: 0", "quiet: true", "quiet-translation: true",
            "gemm-precision: int8shiftAlphaAll", "");
        await File.WriteAllTextAsync(Path.Combine(target, "config.yml"), config, token);
        log($"Модель перевода {pair} установлена.");
    }
}
