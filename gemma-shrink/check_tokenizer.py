"""Do the trimmed and original tokenizers split text into the same pieces? Trimmed ids are mapped
back through the *_keep_ids.npy that trim_vocab.py writes and must equal the original ids.

    check_tokenizer.py ORIG.spiece TRIM.spiece KEEP_IDS.npy [GENERAL_TEXT_DIR]

Get the .spiece files with litertlm_peek (dump_files_dir). App text: the knowledge base, case
questions, advice cards and app strings."""
import glob, json, sys, csv, os
import numpy as np, sentencepiece as spm
orig, trim, keep_path = sys.argv[1:4]
a = spm.SentencePieceProcessor(model_file=orig); b = spm.SentencePieceProcessor(model_file=trim)
keep = np.load(keep_path)
texts = {}
repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
for f in glob.glob(repo + '/mobile-app/assets/rag/v4/*.csv'):
    for row in csv.reader(open(f, encoding='utf-8')): texts.setdefault('kb', []).extend(row)
for l in open(repo + '/paper/cases/cases.jsonl', encoding='utf-8'):
    c = json.loads(l); texts.setdefault('cases_en', []).append(c['question_en']); texts.setdefault('cases_ur', []).append(c['question_ur'])
texts['advice'] = [v[k] for v in json.load(open(repo + '/mobile-app/assets/triage/advice.json', encoding='utf-8')).values() for k in ('en', 'ur')]
for arb in glob.glob(repo + '/mobile-app/lib/l10n/*.arb'):
    texts.setdefault('app_strings', []).extend(v for k, v in json.load(open(arb, encoding='utf-8')).items() if isinstance(v, str) and not k.startswith('@'))
sp = sys.argv[4] if len(sys.argv) > 4 else ''  # optional folder of general-text JSON lists (wiki_en, wiki_ur, roman_ur)
for f in (glob.glob(sp + '/*.json') if sp else []):
    d = json.load(open(f, encoding='utf-8')); texts[os.path.basename(f)[:-5]] = d if isinstance(d, list) and isinstance(d[0], str) else [x.get('text', '') if isinstance(x, dict) else str(x) for x in d]
texts['mixed'] = ['Spray Tilt 250 EC 200 ml فی ایکڑ, then check again in 7 days.', 'Café naïve façade – “quotes” … 25°C ±2 ₨500', '日本語 and emoji 🌾 fall back to bytes']
for k, v in texts.items():
    same = n = toks = 0; ex = None
    for t in v:
        if not t: continue
        ia = a.encode(t); ib = keep[b.encode(t)].tolist(); n += 1; toks += len(ia)
        if ia == ib: same += 1
        elif ex is None: ex = (t[:80], len(ia), len(ib))
    print(f'{k:14} {same}/{n} texts identical, {toks} tokens' + (f'  first diff: {ex}' if ex else ''))
