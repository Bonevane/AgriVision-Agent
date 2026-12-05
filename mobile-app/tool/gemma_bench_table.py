"""Table of tool/gemma_bench.sh results (tool/out/gemma_bench_*.jsonl): one row per build and backend,
with whether each answer is word for word the original's. Run from mobile-app/tool/out; -v prints the differences."""
import json,collections,glob,sys
rows=[]
for f in sorted(glob.glob('gemma_bench_*.jsonl')):
    for l in open(f):
        if l.strip() and 'phase' in l: rows.append(json.loads(l))
by={}
cur=None
for r in rows:
    if r['phase']=='start': cur=(r['file'],r['backend']); d={'bytes':r['bytes']}
    elif r['phase']=='loaded': d['load']=r['load_ms']
    elif r['phase']=='prompt': d[r['id']]=r
    elif r['phase']=='done':
        d['peak']=r['mem_kb']['VmHWM']
        if all(k in d for k in ('en_short','ur_short','en_long_prefill')): by[cur]=d   # later complete runs win
orig={b:by[('gemma-4-E2B-it.litertlm',b)] for b in ('cpu','gpu')}
order=['gemma-4-E2B-it.litertlm','gemma-4-E2B-it-trim.litertlm','gemma-4-E2B-it-trim-text.litertlm','gemma-4-E2B-it-lite-text.litertlm']
print('| Build | backend | MB | load s | peak RAM GB | EN decode tok/s | UR decode tok/s | 1,519-token prompt, first token s | same text as original (EN/UR/long) |')
print('|---|---|---|---|---|---|---|---|---|')
for f in order:
    for b in ('cpu','gpu'):
        d=by.get((f,b))
        if not d: continue
        same=' '.join('yes' if d[i]['text']==orig[b][i]['text'] else 'no' for i in ('en_short','ur_short','en_long_prefill'))
        name={'gemma-4-E2B-it.litertlm':'original','gemma-4-E2B-it-trim.litertlm':'trim (vision)','gemma-4-E2B-it-trim-text.litertlm':'trim, text-only','gemma-4-E2B-it-lite-text.litertlm':'lite, text-only'}[f]
        print(f"| {name} | {b.upper()} | {d['bytes']/1e6:,.0f} | {d['load']/1000:.1f} | {d['peak']/1e6:.2f} | {d['en_short']['decode_tok_s']} | {d['ur_short']['decode_tok_s']} | {d['en_long_prefill']['ttft_ms']/1000:.1f} | {same} |")
if '-v' in sys.argv:
  for (f,b),d in by.items():
    for i in ('en_short','ur_short','en_long_prefill'):
        if d[i]['text']!=orig[b][i]['text']: print('\n',f,b,i,'\n  orig:',orig[b][i]['text'][:200].replace('\n',' '),'\n  this:',d[i]['text'][:200].replace('\n',' '))
