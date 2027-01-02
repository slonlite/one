"""Direct (no pivot language) translation to Russian with OPUS-MT in CTranslate2.

  translate_direct.py <job.json>   {"model": dir, "texts": [...], "out": file}
"""
import json
import os
import re
import sys

import ctranslate2
import sentencepiece

BATCH = 16


def translate(model_dir, texts):
    def path(name):
        return os.path.join(model_dir, name)

    def processor(name):
        # Loaded from bytes: the native library cannot open non-ASCII Windows paths reliably.
        with open(path(name), "rb") as f:
            return sentencepiece.SentencePieceProcessor(model_proto=f.read())

    source, target = processor("source.spm"), processor("target.spm")
    with open(path("source_prefix.txt"), encoding="utf-8") as f:
        prefix = f.read().split()  # multi-target models need >>rus<<

    # OPUS-MT is a sentence model: longer input loses sentences, so split and rejoin.
    sentences, owner = [], []
    for index, text in enumerate(texts):
        for sentence in re.split(r"(?<=[.!?…])\s+", text.strip()):
            if sentence:
                sentences.append(prefix + source.encode(sentence, out_type=str)[:400] + ["</s>"])
                owner.append(index)

    translator = ctranslate2.Translator(model_dir, device="cpu", compute_type="int8",
                                        intra_threads=max(1, min(4, os.cpu_count() or 1)))
    result = [[] for _ in texts]
    for start in range(0, len(sentences), BATCH):
        batch = translator.translate_batch(sentences[start:start + BATCH], beam_size=4,
                                           max_decoding_length=512, repetition_penalty=1.1)
        for offset, hypothesis in enumerate(batch):
            tokens = [t for t in hypothesis.hypotheses[0] if t != "</s>"]
            result[owner[start + offset]].append(target.decode(tokens))
        print(f"progress {min(start + BATCH, len(sentences))}/{len(sentences)}", flush=True)
    return [" ".join(parts) for parts in result]


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    with open(sys.argv[1], encoding="utf-8-sig") as f:
        job = json.load(f)
    translated = translate(job["model"], job["texts"])
    with open(job["out"], "w", encoding="utf-8") as f:
        json.dump(translated, f, ensure_ascii=False)
