"""Distillation data for heal.py: jsonl files {"text": ...} per source, train/eval split.

farm_en  knowledge-base rows (mobile-app/assets/rag/v4/*.csv) + the teacher's own answers to
         farm questions (chat format)
farm_ur  the teacher's answers to Urdu farm questions
chat_en  / chat_ur  Aya instruction data (English / Urdu), chat format
wiki_ur  Urdu Wikipedia (start of articles)
web_en   FineWeb-Edu sample

    python prep_data.py --google G.litertlm --hf HF_DIR --kb kb/ --out data/
"""
import argparse
import csv
import glob
import json
import os
import random
import sys

import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

SYSTEM = ("You are a wheat advisor for farmers in Punjab, Pakistan. Answer in 2 to 4 short, plain sentences. "
          "Write numbers as digits.")
FARM_EN = [
    "What causes yellow rust on wheat?", "How does stripe rust spread from field to field?",
    "My wheat leaves have yellow stripes of powder. What should I do?", "What does brown rust look like?",
    "How is leaf rust different from stripe rust?", "What weather favours rust on wheat?",
    "When should I start checking my wheat for rust?", "How often should I scout my field in February?",
    "Which leaves should I look at when checking for rust?", "Is it worth spraying wheat after flowering?",
    "How do I mix a fungicide in a spray tank?", "How much water do I need per acre when spraying?",
    "Can I spray just before rain?", "What should I wear when spraying fungicide?",
    "Why should I spray only the affected patches first?", "What is a resistant wheat variety?",
    "Which wheat varieties resist rust in Punjab?", "When is the best time to sow wheat in Punjab?",
    "How much seed should I use per acre?", "When should I give the first irrigation after sowing?",
    "How many irrigations does wheat need?", "How much urea should I give wheat per acre?",
    "What happens if wheat gets rust before the flag leaf comes out?", "How do I know if rust is getting worse?",
    "Should I burn the stubble after harvest?", "How do volunteer wheat plants help rust survive?",
    "What is the flag leaf and why does it matter?", "When is wheat ready to harvest?",
    "How should I store harvested wheat grain?", "Is stem rust a problem in Pakistan?",
    "What does it mean when rust pustules turn black?", "Can rust spread through seed?",
    "How long after spraying should I check the field again?", "Why should I not spray the same fungicide every time?",
    "What should I do with an empty pesticide bottle?", "How do cool nights and dew affect rust?",
    "My neighbour's field has rust. Should I spray mine?", "How can I tell rust from nutrient deficiency?",
    "What is the economic threshold for spraying rust?", "How can I reduce the cost of protecting my wheat?",
]
FARM_UR = [
    "گندم پر پیلی کنگی کیوں لگتی ہے؟", "پیلی کنگی ایک کھیت سے دوسرے کھیت میں کیسے پھیلتی ہے؟",
    "گندم کے پتوں پر پیلی دھاریاں ہیں۔ کیا کروں؟", "بھوری کنگی کیسی دکھائی دیتی ہے؟",
    "کس موسم میں کنگی زیادہ پھیلتی ہے؟", "مجھے کنگی کے لیے کھیت کب سے دیکھنا شروع کرنا چاہیے؟",
    "فروری میں کھیت کتنی بار دیکھوں؟", "کیا پھول آنے کے بعد سپرے کرنا فائدہ مند ہے؟",
    "سپرے کی ٹینکی میں دوا کیسے ملاؤں؟", "ایک ایکڑ پر سپرے کے لیے کتنا پانی چاہیے؟",
    "کیا بارش سے پہلے سپرے کر سکتا ہوں؟", "سپرے کرتے وقت کیا پہننا چاہیے؟",
    "کون سی قسم کنگی سے بچی رہتی ہے؟", "پنجاب میں گندم کب کاشت کرنی چاہیے؟",
    "ایک ایکڑ میں کتنا بیج ڈالوں؟", "بوائی کے بعد پہلا پانی کب لگاؤں؟",
    "گندم کو کتنے پانی چاہییں؟", "گندم کو فی ایکڑ کتنی یوریا دوں؟",
    "سٹہ نکلنے سے پہلے کنگی لگ جائے تو کیا ہوتا ہے؟", "کیسے پتا چلے کہ کنگی بڑھ رہی ہے؟",
    "گندم کی کٹائی کب کریں؟", "کٹائی کے بعد گندم کیسے ذخیرہ کریں؟",
    "سپرے کے کتنے دن بعد کھیت دوبارہ دیکھوں؟", "خالی دوا کی بوتل کا کیا کروں؟",
    "ہمسائے کے کھیت میں کنگی ہے۔ کیا مجھے بھی سپرے کرنا چاہیے؟", "کنگی اور کھاد کی کمی میں فرق کیسے کروں؟",
    "کیا اس ہفتے کا موسم کنگی کے لیے موزوں ہے؟", "ٹھنڈی راتیں اور اوس کنگی پر کیا اثر کرتی ہیں؟",
    "گندم کی فصل کا خرچ کیسے کم کروں؟", "کیا ایک ہی دوا بار بار سپرے کرنا ٹھیک ہے؟",
]


def chat(tok, q, a=None, system=SYSTEM):
    msgs = ([{"role": "system", "content": system}] if system else []) + [{"role": "user", "content": q}]
    if a is None:
        return tok.apply_chat_template(msgs, tokenize=False, add_generation_prompt=True)
    return tok.apply_chat_template(msgs + [{"role": "assistant", "content": a}], tokenize=False)


def write(out, name, docs, eval_frac=0.05, seed=0):
    random.Random(seed).shuffle(docs)
    n = max(4, int(len(docs) * eval_frac))
    for split, part in (("eval", docs[:n]), ("train", docs[n:])):
        with open(os.path.join(out, f"{name}.{split}.jsonl"), "w", encoding="utf-8") as f:
            for d in part:
                f.write(json.dumps({"text": d}, ensure_ascii=False) + "\n")
    print(name, len(docs), "docs", sum(len(d) for d in docs) // 1000, "k chars", flush=True)


def teacher_answers(model, tok, qs, n, max_new=220):
    docs = []
    for q in qs:
        prompt = chat(tok, q)
        ids = tok(prompt, return_tensors="pt", add_special_tokens=False).input_ids.to(model.device)
        for i in range(n):
            with torch.no_grad():
                g = model.generate(ids, max_new_tokens=max_new, do_sample=i > 0, temperature=0.8, top_p=0.95)
            a = tok.decode(g[0, ids.shape[1]:], skip_special_tokens=True).strip()
            if a:
                docs.append(chat(tok, q, a))
    return docs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--google", required=True)
    ap.add_argument("--hf", required=True)
    ap.add_argument("--kb", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--samples", type=int, default=4)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(a.hf)

    kb = []
    for p in sorted(glob.glob(os.path.join(a.kb, "*.csv"))):
        for row in csv.DictReader(open(p, encoding="utf-8")):
            kb.append("\n".join(f"{k}: {v}" for k, v in row.items() if v and v.strip()))
    print("kb rows", len(kb))

    from datasets import load_dataset
    for repo in ("CohereLabs/aya_dataset", "CohereForAI/aya_dataset"):
        try:
            aya = load_dataset(repo, split="train")
            break
        except Exception as e:
            print("aya", repo, e)
    for lang, name, cap in (("English", "chat_en", 6000), ("Urdu", "chat_ur", 20000)):
        rows = aya.filter(lambda r: r["language"] == lang)
        docs = [chat(tok, r["inputs"], r["targets"], system=None) for r in rows.select(range(min(cap, len(rows))))]
        write(a.out, name, docs)

    wiki = load_dataset("wikimedia/wikipedia", "20231101.ur", split="train", streaming=True)
    docs = []
    for r in wiki:
        if len(r["text"]) > 400:
            docs.append(r["text"][:4000])
        if len(docs) >= 4000:
            break
    write(a.out, "wiki_ur", docs)

    web = load_dataset("HuggingFaceFW/fineweb-edu", "sample-10BT", split="train", streaming=True)
    docs = []
    for r in web:
        docs.append(r["text"][:6000])
        if len(docs) >= 3000:
            break
    write(a.out, "web_en", docs)

    # teacher answers: the unpruned model with Google's weights
    from heal import google_parts, load, put_google
    ws, extra = google_parts(a.google, os.path.dirname(os.path.abspath(a.out)))
    model = load(a.hf, torch.bfloat16, "cuda")
    put_google(model, ws, extra)
    write(a.out, "farm_ur", teacher_answers(model, tok, FARM_UR, a.samples))
    write(a.out, "farm_en", kb + teacher_answers(model, tok, FARM_EN, a.samples))
    print("DATA_DONE")


if __name__ == "__main__":
    main()
