using System.IO;

namespace YouTolmach;

/// <summary>Source languages of the video. The dubbing language is always Russian.
/// Each language has its own translator into Russian: no pivot through a third language.</summary>
internal sealed record SourceLanguage(string Code, string Name, string TinyAsrModel)
{
    public static readonly SourceLanguage[] All =
    {
        new("en", "Английский", "en-es-it-pt"),
        new("es", "Испанский", "en-es-it-pt"),
        new("fr", "Французский", "fr-de"),
        new("de", "Немецкий", "fr-de")
    };

    public ITranslator Translator(string root, PythonRunner python) => Code == "en"
        ? new BergamotTranslator(Path.Combine(root, "Models", "Bergamot", "en-ru", "config.yml"))
        : new OpusMtTranslator(root, Code, python);
}
