"""General English/Urdu ability, original vs shrunk file: the same 20 everyday prompts, greedy,
answers side by side for reading (the shrunk model must keep general ability, not only farm Q&A)."""
import json, os, sys
H = os.path.expanduser("~/Documents/Projects/agrivision-agent/gemma-shrink/heal")
sys.path.insert(0, H)
sys.path[:0] = [os.path.expanduser("~/Documents/Projects/agrivision-agent/paper/harness"),
                os.path.expanduser("~/Documents/Projects/agrivision-agent/paper")]
from agent_capture import GpuLiteRT  # noqa: E402

PROMPTS = [
    "Explain in three sentences why the sky is blue.",
    "Write a short, polite message to my landlord saying the rent will be two days late.",
    "What is 17 times 23? Show the working.",
    "A train leaves at 9:40 and the trip takes 2 hours 35 minutes. When does it arrive?",
    "Give me three tips for a job interview.",
    "Summarise the story of the thirsty crow in two sentences.",
    "Translate into Urdu: The school will be closed tomorrow because of the heavy rain.",
    "What is the capital of Japan, and roughly how many people live there?",
    "Write a Python function that returns the largest number in a list.",
    "My child has a fever of 102 F. What should I do?",
    "سورج مشرق سے کیوں نکلتا ہے؟ مختصر جواب دیں۔",
    "اپنے دوست کو عید کی مبارکباد کا ایک چھوٹا سا پیغام لکھیں۔",
    "پاکستان کا سب سے لمبا دریا کون سا ہے؟",
    "بچوں کو پڑھائی کی طرف راغب کرنے کے تین طریقے بتائیں۔",
    "اس جملے کا انگریزی میں ترجمہ کریں: میں کل بازار جاؤں گا۔",
    "ایک کلو آٹا 120 روپے کا ہے تو پانچ کلو کتنے کا ہوگا؟",
    "پانی ابالنے سے کیا فائدہ ہوتا ہے؟",
    "علامہ اقبال کون تھے؟ دو جملوں میں بتائیں۔",
    "صبح جلدی اٹھنے کے فائدے بتائیں۔",
    "بارش کے موسم میں بجلی سے بچاؤ کی احتیاطیں کیا ہیں؟",
]

def main(model_path, out):
    m = GpuLiteRT(model_path)
    with open(out, "w", encoding="utf-8") as f:
        for p in PROMPTS:
            r = m.chat([{"role": "user", "content": p}], max_tokens=300)
            f.write(json.dumps({"prompt": p, "answer": r["text"]}, ensure_ascii=False) + "\n")
            f.flush()
            print(p[:40], "->", r["text"][:80].replace("\n", " "), file=sys.stderr)

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
