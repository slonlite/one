"""Silero TTS worker for YouTolmach.

  silero_tts.py list <model.pt>      prints the speakers of a model as JSON
  silero_tts.py speak <job.json>     {"model","sha256","speaker","accent","items":[{"text","out"}]}
"""
import hashlib
import json
import os
import re
import sys
import wave

import torch
from num2words import num2words

SAMPLE_RATE = 48000
LATIN = {
    "sch": "ск", "sh": "ш", "ch": "ч", "th": "т", "ph": "ф", "ck": "к", "oo": "у", "ee": "и",
    "a": "а", "b": "б", "c": "к", "d": "д", "e": "е", "f": "ф", "g": "г", "h": "х", "i": "и",
    "j": "дж", "k": "к", "l": "л", "m": "м", "n": "н", "o": "о", "p": "п", "q": "к", "r": "р",
    "s": "с", "t": "т", "u": "у", "v": "в", "w": "в", "x": "кс", "y": "й", "z": "з",
}
LATIN_RE = re.compile("|".join(sorted(LATIN, key=len, reverse=True)))


def normalize(text):
    """Silero skips digits and Latin letters, so spell both out in Cyrillic."""
    def number(match):
        value = match.group(0).replace(",", ".")
        try:
            return " " + num2words(float(value) if "." in value else int(value), lang="ru") + " "
        except (ValueError, OverflowError, NotImplementedError):
            return " "

    text = text.replace("%", " процентов ").replace("&", " и ")
    text = re.sub(r"\d+(?:[.,]\d+)?", number, text)
    text = re.sub(r"[A-Za-z]+", lambda m: LATIN_RE.sub(lambda p: LATIN[p.group(0)], m.group(0).lower()), text)
    return " ".join(text.split())


def load(path):
    torch.set_num_threads(max(1, min(4, os.cpu_count() or 1)))
    model = torch.package.PackageImporter(path).load_pickle("tts_models", "model")
    model.to(torch.device("cpu"))
    return model


def write_wav(path, samples):
    pcm = (samples.clamp(-1, 1) * 32767).to(torch.int16).numpy().tobytes()
    with wave.open(path, "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(SAMPLE_RATE)
        out.writeframes(pcm)


def speak(job):
    with open(job["model"], "rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    if digest.lower() != job["sha256"].lower():
        raise SystemExit("Silero model file changed since installation; reinstall Silero.")
    model = load(job["model"])
    accentor = None
    if job.get("accent"):  # the *_nostress CIS model expects stress marks for Russian
        from silero_stress import load_accentor
        accentor = load_accentor()
    total = len(job["items"])
    for index, item in enumerate(job["items"], 1):
        text = normalize(item["text"])
        if not re.search("[А-Яа-яЁё]", text):
            write_wav(item["out"], torch.zeros(SAMPLE_RATE // 5))
        else:
            if accentor:
                text = accentor(text)
            write_wav(item["out"], model.apply_tts(text=text, speaker=job["speaker"], sample_rate=SAMPLE_RATE))
        print(f"progress {index}/{total}", flush=True)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    command, argument = sys.argv[1], sys.argv[2]
    if command == "list":
        print(json.dumps(load(argument).speakers))
    else:
        with open(argument, encoding="utf-8-sig") as f:
            speak(json.load(f))
