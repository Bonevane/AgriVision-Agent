import json, sys, urllib.request, urllib.parse, time
ds, cfg, n, out = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
texts = []
for off in range(int(sys.argv[5]) if len(sys.argv) > 5 else 0, 10**9, 100):
    u = "https://datasets-server.huggingface.co/rows?" + urllib.parse.urlencode({"dataset": ds, "config": cfg, "split": "train", "offset": off, "length": 100})
    try:
        j = json.load(urllib.request.urlopen(u, timeout=60))
    except Exception as e:
        print("err", e, file=sys.stderr); time.sleep(3); continue
    texts += [r["row"]["text"] for r in j["rows"]]
    if len(texts) >= n or not j["rows"]: break
json.dump(texts[:n], open(out, "w"), ensure_ascii=False)
print(cfg, len(texts[:n]), sum(map(len, texts[:n])))
