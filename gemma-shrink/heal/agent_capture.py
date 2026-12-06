"""Advisor-style tool-use conversations from the unpruned phone model, for heal.py's distillation
data (agent_data.py renders them with the HF chat template). Width pruning healed on generic text
alone kept fluent text but stopped calling tools (EXPERIMENTS_2026-12-06.md, 4e); these teach the
student to follow the teacher there too.

Runs paper/harness's "advisor" and "app" variants (the app's prompt, tools and loop) on the 150
harness farms with the farm's own question plus two questions drawn from QUESTIONS, in English and
Urdu, through LiteRT-LM on the Mac, and records every model call: the messages and tools it was
given and what it answered. Deterministic: greedy decoding and a fixed seed for the question draw.

    ~/models/litert-venv/bin/python -I gemma-shrink/heal/agent_capture.py \\
        ~/models/gemma4/gemma-4-E2B-it.litertlm agent_calls.jsonl [--gpu] [--limit N]

The questions are written to differ from mobile-app/lib/advisor/eval_scenarios.dart (the phone
evaluation) and the farms are the harness's, not the evaluation's sample farm.
"""
import argparse
import json
import os
import random
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
HARNESS = os.path.join(HERE, "..", "..", "paper", "harness")
sys.path[:0] = [HARNESS, os.path.join(HARNESS, "..")]

from backends import LiteRT  # noqa: E402
from common.rules import Rules  # noqa: E402
from harness.tools import Retriever  # noqa: E402
from variants import run_variant  # noqa: E402

QUESTIONS = [  # (English, Urdu)
    ("What date did I spray my field last time?", "میں نے پچھلی بار کھیت پر سپرے کس تاریخ کو کیا تھا؟"),
    ("How many days ago did I irrigate?", "میں نے کتنے دن پہلے پانی لگایا تھا؟"),
    ("Is rain expected in the next few days?", "کیا اگلے چند دنوں میں بارش متوقع ہے؟"),
    ("Has the recent weather been good for rust?", "کیا پچھلے دنوں کا موسم کنگی کے لیے موزوں رہا ہے؟"),
    ("Which wheat varieties hold up well against stripe rust?", "کون سی گندم کی اقسام دھاری دار کنگی کا مقابلہ کرتی ہیں؟"),
    ("How do I recognise leaf rust?", "پتے کی کنگی کو کیسے پہچانوں؟"),
    ("Should I water the crop or wait for rain?", "کیا فصل کو پانی لگاؤں یا بارش کا انتظار کروں؟"),
    ("What dose of fungicide is right for one acre?", "ایک ایکڑ کے لیے پھپھوندی کش دوا کی کتنی مقدار ٹھیک ہے؟"),
    ("Which variety is on my farm and when was it sown?", "میرے کھیت میں کون سی قسم ہے اور کب بوئی گئی تھی؟"),
    ("Is it time for more fertiliser?", "کیا مزید کھاد ڈالنے کا وقت ہو گیا ہے؟"),
    ("What did my last leaf scan show?", "میرے پچھلے پتے کے سکین میں کیا آیا تھا؟"),
    ("Can I spray if it is windy today?", "کیا آج ہوا چل رہی ہو تو سپرے کر سکتا ہوں؟"),
    ("How do I stop rust coming back next season?", "اگلے سیزن میں کنگی دوبارہ آنے سے کیسے روکوں؟"),
    ("What stage is my wheat at now?", "میری گندم اب کس مرحلے پر ہے؟"),
    ("Thanks for the help. Who made this app?", "مدد کا شکریہ۔ یہ ایپ کس نے بنائی ہے؟"),
    ("My buffalo is giving less milk. What should I do?", "میری بھینس کم دودھ دے رہی ہے۔ کیا کروں؟"),
]


# Off-scope questions (not farming): the teacher steers back to crops. Added 7 Dec after the 4-layer
# file answered an off-topic Urdu question without doing so; different topics from every eval set.
OFFSCOPE = [
    ("My mobile phone screen is cracked. Where can I get it fixed?", "میرے موبائل کی سکرین ٹوٹ گئی ہے۔ کہاں ٹھیک کرواؤں؟"),
    ("When will the matric exam results come out?", "میٹرک کے امتحان کا نتیجہ کب آئے گا؟"),
    ("How do I cook chicken karahi?", "چکن کڑاہی کیسے پکاتے ہیں؟"),
    ("Which film should I watch tonight?", "آج رات کون سی فلم دیکھوں؟"),
    ("What is the price of gold today?", "آج سونے کی قیمت کیا ہے؟"),
    ("Tell me a joke.", "کوئی لطیفہ سنائیں۔"),
]


class Recorder:
    """Wraps a backend; appends every call (inputs and the model's reply) to a jsonl file."""

    def __init__(self, model, out, tag):
        self.model, self.out, self.tag, self.name = model, out, tag, model.name

    def chat(self, messages, tools=None, **kw):
        r = self.model.chat(messages, tools=tools, **kw)
        self.out.write(json.dumps({"tag": self.tag, "messages": messages, "tools": tools or [],
                                   "reply": {"text": r["text"], "tool_calls": r["tool_calls"]}},
                                  ensure_ascii=False) + "\n")
        self.out.flush()
        return r


class GpuLiteRT(LiteRT):
    def __init__(self, model_path, seed=0, max_num_tokens=4096):
        import litert_lm
        self.lm = litert_lm
        self.engine = litert_lm.Engine(os.path.expanduser(model_path), backend=litert_lm.Backend.GPU(),
                                       max_num_tokens=max_num_tokens)
        self.seed = seed
        self.name = os.path.basename(model_path).replace(".litertlm", "")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("model")
    ap.add_argument("out")
    ap.add_argument("--gpu", action="store_true")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--seed", type=int, default=20261207)
    ap.add_argument("--offscope", action="store_true",
                    help="only the OFFSCOPE questions, one per training farm (case number % 10 != 0), tags .../xN/...")
    a = ap.parse_args()
    model = (GpuLiteRT if a.gpu else LiteRT)(a.model)
    cases = [json.loads(line) for line in open(os.path.join(HARNESS, "..", "cases", "cases.jsonl"), encoding="utf-8")]
    if a.limit:
        cases = cases[:a.limit]
    rules = Rules()
    retrievers = {"dense": Retriever("dense"), "hybrid": Retriever("hybrid")}
    rng = random.Random(a.seed)
    done = set()
    if os.path.exists(a.out):  # resume
        for line in open(a.out, encoding="utf-8"):
            done.add(json.loads(line)["tag"].rsplit("#", 1)[0])
    out = open(a.out, "a", encoding="utf-8")
    t0 = time.time()
    for i, c in enumerate(cases):
        if a.offscope:
            if int(c["case_id"][1:]) % 10 == 0:
                continue
            qs = [(f"x{i % len(OFFSCOPE)}", OFFSCOPE[i % len(OFFSCOPE)])]
        else:
            extras = rng.sample(QUESTIONS, 2)
            qs = list(enumerate([(c["question_en"], c["question_ur"])] + extras))
        for qi, (qe, qu) in qs:
            case = dict(c, question_en=qe, question_ur=qu)
            for urdu in (False, True):
                variant = "app" if qi == 0 else "advisor"  # off-scope ("xN"): advisor
                key = f"{c['case_id']}/{qi}/{'ur' if urdu else 'en'}/{variant}"
                if key in done:
                    continue
                try:
                    run_variant(variant, case, Recorder(model, out, key + "#"), rules, retrievers, urdu=urdu)
                except Exception as e:  # noqa: BLE001 - recorded, run continues
                    print("error", key, repr(e), file=sys.stderr)
        print(f"{i + 1}/{len(cases)} cases, {time.time() - t0:.0f} s", file=sys.stderr, flush=True)


if __name__ == "__main__":
    main()
