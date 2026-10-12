"""Regression test for row-id stability.

Ids are referenced by the RAGAS eval set and surfaced to users as citations,
so they must never change once allocated. Two earlier id schemes failed this:

  1. positional  (varieties_regional_01) - shifted when any row was added or
     quarantined
  2. candidate+suffix (varieties_regional_c071_2) - the suffix was counted
     from list order, so it shifted when a *quarantined sibling* was removed

The current scheme allocates a serial once, from id_registry.json, keyed on
data intrinsic to the row. This test mutates a scratch copy of the build in
the four ways that broke the earlier schemes and asserts no id moves.

Run:  python3 eval/test_id_stability.py
"""
import csv, glob, json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def snapshot(d):
    out = {}
    for f in glob.glob(os.path.join(d, "*.csv")):
        if os.path.basename(f) in ("decisions.csv", "pending_verification.csv"):
            continue
        for r in csv.DictReader(open(f, encoding="utf-8")):
            if r.get("id"):
                out[f"{r['candidate_id']}|{r['topic']}"] = r["id"]
    return out


def build(d):
    subprocess.run([sys.executable, "build_rag_v4.py"], cwd=d, check=True,
                   stdout=subprocess.DEVNULL)


def mutate(path, fn):
    s = open(path, encoding="utf-8").read()
    open(path, "w", encoding="utf-8").write(fn(s))


def drop_a_row(s):
    """Deleting any row must not renumber the survivors -- this is the exact
    failure mode of both earlier id schemes."""
    i = s.index('    (100, "Pakistan: measured yellow rust severity on named varieties (NWFP, 2007)",')
    j = s.index('    (99, "Pakistan: Inqilab-91 has broken down and is banned in places",')
    return s[:i] + s[j:]


def insert_at_top(s):
    a = s.index('CORPUS["severity_assessment"] = [') + len('CORPUS["severity_assessment"] = [')
    new = ('\n    (999, "TEST inserted row", "Inserted to check id drift.",\n'
           '     ("test", ""), "test", "Global"),')
    return s[:a] + new + s[a:]


def move_category(s):
    i = s.index('    (201, "How to read a rust score')
    j = s.index('    (202, "How often to score')
    block = s[i:j]
    s = s[:i] + s[j:]
    k = s.index('CORPUS["disease_biology"] = [') + len('CORPUS["disease_biology"] = [')
    return s[:k] + "\n" + block + s[k:]


def reword_topic(s):
    return s.replace('(270, "Pakistan: optimum wheat sowing date and the cost of delay"',
                     '(270, "Pakistan: best sowing date and what lateness costs"')


CASES = [("delete a row", drop_a_row),
         ("insert a new row at the top of a category", insert_at_top),
         ("move a row to another category", move_category),
         ("reword a topic", reword_topic)]


def main():
    tmp = tempfile.mkdtemp(prefix="idtest_")
    try:
        for f in ("build_rag_v4.py", "id_registry.json"):
            shutil.copy(os.path.join(ROOT, f), tmp)
        build(tmp)
        base = snapshot(tmp)
        failures = 0
        for label, fn in CASES:
            mutate(os.path.join(tmp, "build_rag_v4.py"), fn)
            build(tmp)
            now = snapshot(tmp)
            moved = [(k, base[k], now[k]) for k in base if k in now and base[k] != now[k]]
            vals = list(now.values())
            dups = [i for i in set(vals) if vals.count(i) > 1]
            ok = not moved and not dups
            print(f"  [{'PASS' if ok else 'FAIL'}] {label}"
                  f"   moved={len(moved)} dups={len(dups)}")
            for k, a, b in moved[:5]:
                print(f"          {a} -> {b}   {k.split('|')[1][:50]}")
            failures += 0 if ok else 1
        print(f"\n{len(CASES) - failures}/{len(CASES)} id-stability cases passed")
        return 1 if failures else 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
