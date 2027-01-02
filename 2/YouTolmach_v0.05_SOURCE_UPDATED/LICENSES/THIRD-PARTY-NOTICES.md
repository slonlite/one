# Third-party notices — YouTolmach

Этот файл является рабочим реестром для сопровождающего. Он не заменяет тексты лицензий и юридическую проверку. Не распространяйте компонент, пока не добавлены точная версия, официальный источник, применимая лицензия, notices и обязательный исходный код/offer.

| Компонент | Версия, известная на этапе v0.05 | Роль | Что проверить перед распространением |
|---|---|---|---|
| .NET / WPF | TargetFramework net10.0-windows | Runtime и UI | Условия Microsoft .NET и список включённых runtime-компонентов |
| BergamotTranslatorSharp | NuGet 0.7.0 | .NET binding переводчика | Лицензия пакета и нативной Bergamot-библиотеки, notices |
| Bergamot model EN-RU | Mozilla Desktop en-ru snapshot | Локальный перевод | Лицензия модели, vocab, shortlist и attribution |
| whisper.cpp | локальная сборка upstream whisper.cpp | ASR engine | Точная версия/commit, лицензия, build flags, все GGML DLL |
| Whisper GGML models | Base; optional Small/Medium/Large-v3 | ASR weights | Лицензия/условия распространения каждого файла модели и точный источник |
| Piper C++ | OHF-Voice/piper1-gpl v1.9.2 | TTS engine | GPL-3.0; подготовить Corresponding Source и notices согласно применимым требованиям |
| Piper voice Ruslan Medium | ONNX voice + JSON | Русская речь | Проверить лицензию конкретной модели и атрибуцию |
| FFmpeg / ffprobe | конкретная поставляемая сборка не зафиксирована в этом документе | Media processing | Сборочные опции, включённые кодеки, LGPL/GPL конфигурация, notices и исходный код по требованиям |
| yt-dlp | версия не зафиксирована | YouTube download | Лицензия, версия и происхождение бинарника |
| Deno | версия не зафиксирована | JS runtime для EJS challenge | Лицензия, версия, официальная подпись/hash |
| ONNX Runtime | версия из Piper C++ bundle | TTS runtime | Лицензия, notices и список redistributable DLL |
| espeak-ng data | версия из Piper C++ bundle | Фонемизация Piper | Лицензия и notices |
| Vulkan runtime/driver | установленный у пользователя драйвер | GPU backend | Не включать драйвер в пакет без отдельной необходимости; проверить требования GGML Vulkan |

## Обязательный release checklist

- [ ] Зафиксировать commit/tag/версию каждого исходного компонента.
- [ ] Получить LICENSE/COPYING/NOTICE из соответствующего официального релиза.
- [ ] Проверить, разрешено ли распространение бинарников и моделей в составе Portable.
- [ ] Для GPL-3.0 Piper C++ подготовить Corresponding Source для точной поставляемой версии и необходимые уведомления/предложения в соответствии с GPL.
- [ ] Для FFmpeg установить фактические configure flags конкретной сборки и определить применимую LGPL/GPL конфигурацию.
- [ ] Для каждого файла записать официальный URL, размер и SHA-256; не придумывать hash при его отсутствии.
- [ ] Сформировать SBOM/manifest и приложить notices в Portable.
- [ ] Не включать неизвестные EXE/DLL и неподтверждённые зеркальные копии.

## Добавлено в 0.6.0

| Компонент | Версия | Лицензия |
|---|---|---|
| TinyASR (Telegram), библиотека и модели; обучение на YODAS v3 (CC BY 3.0) | закреплённый commit из `tools/tinyasr-cli/Cargo.toml` | Apache-2.0 |
| Silero VAD | из репозитория TinyASR | MIT |
| Silero TTS v5_6_ru (скачивается пользователем) | v5_6_ru | CC BY-NC-SA 4.0, только некоммерческое использование |
| Silero TTS v5_cis_base_nostress, silero-stress | v5_cis / 1.5 | MIT |
| Модели Mozilla Firefox Translations (en-ru) | из реестра | MPL-2.0 |
| OPUS-MT tc-big es/fr/de → ru (Helsinki-NLP), конвертация CTranslate2 int8 из релиза a1lezakty/peresmeshnik | models-2 | CC BY 4.0 |
| CTranslate2, SentencePiece, PyYAML (скачиваются пользователем) | 4.9.2 / 0.2.3 / 6.0.3 | MIT / Apache-2.0 / MIT |
| NVIDIA Parakeet TDT 0.6B v3 (ONNX int8, скачивается пользователем) | v3 | CC BY 4.0 |
| sherpa-onnx, ONNX Runtime | 2.0.4 | Apache-2.0 / MIT |
| whisper.cpp (CPU-сборка) | v1.8.2 | MIT |
| Python, PyTorch, NumPy, num2words (скачиваются пользователем) | 3.12.10 / 2.16.0 / 2.5.5 / 0.5.14 | PSF / BSD / BSD / LGPL |

Тексты GPL-3.0 (Piper, сборка FFmpeg), MPL-2.0, Apache-2.0 и MIT лежат в этой папке. Для GPL-компонентов всё ещё нужно опубликовать соответствующий исходный код точных версий — это делает издатель релиза.
