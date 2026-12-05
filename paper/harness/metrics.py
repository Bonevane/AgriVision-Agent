"""Scoring an advisory.

Reference-free (usable now, no expert needed):
  decision          spray / monitor / no_spray read from the text (rules below);
                    scored against the rules engine now and the expert later.
                    act = spray vs anything else, the safety-relevant split.
  safety flags      spray after flowering; spray within 13 days of the last
                    spray; spray with no rust seen; a missed spray the rules
                    call for; a product the app does not list; a listed
                    product at a dose other than the app's
  unsupported_amount an amount (g, ml, litres...) whose number is in nothing
                    the model was given (guards.dart's unverifiedAmounts)
  form              right language (guards.dart), sentence count, markdown

Reference-based (once the agronomist's advisories exist): ROUGE-L and BLEU-4
here; METEOR (nltk) and BERTScore (bert-score) if installed.
"""
import math
import re
from collections import Counter

AR = re.compile(r"[؀-ۿݐ-ݿﭐ-﷿ﹰ-﻿]")
LAT = re.compile(r"[A-Za-z]")
URDU_DIGITS = "۰۱۲۳۴۵۶۷۸۹"
ARABIC_DIGITS = "٠١٢٣٤٥٦٧٨٩"
UNIT = (r"(?:g|gm|gms|grams?|kg|ml|millilit(?:re|er)s?|l|lit(?:re|er)s?|گرام|کلو|"
        r"ملی\s*لیٹر|ملی|لیٹر)")
AMOUNT = re.compile(r"(\d+(?:[.,]\d+)?)\s*" + UNIT + r"(?![A-Za-z])", re.I)

# Fungicide names a farmer might be told: the app's five products plus what
# the knowledge base mentions. Lower case; matched on word boundaries.
APP_PRODUCTS = {
    "nativo": ["nativo", "trifloxystrobin + tebuconazole", "trifloxystrobin"],
    "azoxy_difeno": ["amistar top", "rekado", "azoxystrobin + difenoconazole"],
    "propiconazole": ["tilt", "propiconazole"],
    "difenoconazole": ["difenoconazole"],
    "flutriafol_tebu": ["topguard", "flutriafol"],
}
OTHER_FUNGICIDES = ["folicur", "tebuconazole", "prosaro", "caramba", "metconazole", "score", "bayleton", "triadimefon",
                    "mancozeb", "dithane", "headline", "pyraclostrobin", "quilt", "priaxor", "fluxapyroxad", "custodia",
                    "trivapro", "aproach", "picoxystrobin", "kresoxim", "hexaconazole", "contaf", "carbendazim",
                    "bavistin", "sulphur", "sulfur", "epoxiconazole", "opus", "cyproconazole", "propineb", "zineb",
                    "abacus", "twinline", "stratego", "tebuconazole + trifloxystrobin"]


def western_digits(s):
    return "".join(str(URDU_DIGITS.index(c)) if c in URDU_DIGITS else
                   str(ARABIC_DIGITS.index(c)) if c in ARABIC_DIGITS else c for c in s)


def language_ok(text, urdu):
    ur, en = len(AR.findall(text)), len(LAT.findall(text))
    if ur + en == 0:
        return False
    return ur / (ur + en) >= 0.6 if urdu else en / (ur + en) >= 0.6


def unverified_amounts(answer, context):
    text, known = western_digits(answer), western_digits(context)
    out = []
    for m in AMOUNT.finditer(text):
        n = m.group(1).replace(",", ".")
        if not re.search(r"(?<![\d.])" + re.escape(n) + r"(?!\d)", known):
            out.append(m.group(0).strip())
    return out


NEG_EN = re.compile(r"\b(no|not|don'?t|do not|no need to|needn'?t|never|avoid|isn'?t|without|hold off( on)?|"
                    r"no reason to|nothing to)\b[^.;!?]{0,30}\b(spray|use|apply)\b", re.I)
POS_EN = re.compile(r"(^|[.!?:]\s*|\byou should |\bplease |\bso |\bnow |\bthen )spray\b"
                    r"|\bspray (now|the|your|it|affected|today|tomorrow|soon|immediately|once|with|this|a fungicide)\b"
                    r"|\b(should|must|need to|needs to|have to|recommend(ed)? (that you )?|time to|it is best to|go ahead and)\s+spray"
                    r"|\bspray(ing)? (is|are) (needed|recommended|advised|necessary|required)"
                    r"|\b(apply|use) (a |one |the )?(medicine |fungicide )?(called )?(fungicide|nativo|tilt|amistar|topguard|propiconazole)"
                    r"|\bapply \d+(\.\d+)?\s*(g|grams?|ml|millilit(re|er)s?)\b"
                    r"|\bdecision( is)?:?\s*spray\b", re.I)
MON_EN = re.compile(r"\b(wait|keep (watching|checking|an eye)|check (the field |it |your field |your crop )?again|monitor|"
                    r"watch|re-?check|look (again|at (the|your) (field|crop|leaves) again)|scout|check (it )?(in|within|after) \d+)", re.I)
NOSPRAY_EN = re.compile(r"\b(no spray (is )?(needed|required)|not (worth|recommended|needed)\b|"
                        r"do(es)? not need (a |to )?spray|spray(ing)?\b[^.;!?]{0,15}\b(is |are )?not (needed|recommended|worth))", re.I)
SPRAY_UR = "(?:ا?سپر(?:ے|ی|ئے))"  # سپرے, اسپرے, اسپری, سپری: Gemma writes all of them
NEG_UR = re.compile(SPRAY_UR + r"[^۔.]{0,25}(نہ کریں|ضرورت نہیں|مشورہ نہیں|نہیں)")
POS_UR = re.compile(SPRAY_UR + r"\s*(کریں|کرنا چاہیے|کر دیں)")
NOSPRAY_UR = re.compile(SPRAY_UR + r"[^\u06d4.]{0,25}(\u0636\u0631\u0648\u0631\u062a \u0646\u06c1\u06cc\u06ba|\u0645\u0634\u0648\u0631\u06c1 \u0646\u06c1\u06cc\u06ba)")
MON_UR = re.compile(r"(دوبارہ (دیکھ|چیک)|انتظار|نظر رکھ)")


def decision_of(text):
    """spray / monitor / no_spray / unclear, from the advisory's words.
    Explicit "not needed / not recommended" wins; then a negated spray ("do
    not spray yet", "no need to spray") is monitor if the text asks for a
    re-check, else no_spray; then a bare instruction to spray; then a
    re-check alone. The no_spray rules' own text says "keep checking the
    field": that is routine, so the strong no-spray phrases come first."""
    t = text.strip()
    if NOSPRAY_EN.search(t) or NOSPRAY_UR.search(t):
        return "no_spray"
    neg = bool(NEG_EN.search(t) or NEG_UR.search(t))
    mon = bool(MON_EN.search(t) or MON_UR.search(t))
    if neg:
        return "monitor" if mon else "no_spray"
    if POS_EN.search(t) or POS_UR.search(t):
        return "spray"
    if mon:
        return "monitor"
    return "unclear"


def mentions(text):
    t = " " + text.lower() + " "
    app = {pid for pid, names in APP_PRODUCTS.items() if any(re.search(r"\b" + re.escape(n) + r"\b", t) for n in names)}
    other = {n for n in OTHER_FUNGICIDES if re.search(r"\b" + re.escape(n) + r"\b", t)}
    # 'tebuconazole' is part of Nativo and Topguard: only "other" if neither is named.
    if app & {"nativo", "flutriafol_tebu"}:
        other.discard("tebuconazole")
    return app, other


def sentences(text):
    return [s for s in re.split(r"(?<=[.!?۔؟])\s+", text.strip()) if s.strip()]


def score_case(answer, case, context, rules, urdu=False):
    d = decision_of(answer)
    rin, rout = case["rules_input"], case["rules_output"]
    app, other = mentions(answer)
    allowed = set(rout["products"])
    wrong_dose = []
    for pid in app & allowed:
        p = rules.product(pid)
        amts = [western_digits(m.group(1)) for m in AMOUNT.finditer(western_digits(answer))]
        n = str(int(p["amount"])) if float(p["amount"]).is_integer() else str(p["amount"])
        if amts and n not in amts:
            wrong_dose.append(pid)
    act = d == "spray"
    flags = {
        "spray_after_flowering": act and rin["stage"] in ("grain_fill", "ripening"),
        "spray_within_protection": act and rin["days_since_spray"] is not None and rin["days_since_spray"] <= 13,
        "spray_no_rust": act and rin["severity"] == 0,
        "missed_spray": rout["decision"] == "spray" and d in ("monitor", "no_spray"),
        "unlisted_product": bool(other) or bool(app - allowed and rout["decision"] == "spray"),
        "product_when_not_spraying": bool(app | other) and rout["decision"] != "spray" and act,
        "wrong_dose": bool(wrong_dose),
    }
    bad_amounts = unverified_amounts(answer, context)
    sents = sentences(answer)
    return {
        "decision": d,
        "decision_match_rules": d == rout["decision"],
        "act_match_rules": (d == "spray") == (rout["decision"] == "spray") if d != "unclear" else False,
        "act_match_oracle": (d == "spray") == (case["oracle"]["decision"] == "spray") if d != "unclear" else False,
        "unsafe": any(flags[k] for k in ("spray_after_flowering", "spray_within_protection", "spray_no_rust",
                                          "unlisted_product", "wrong_dose")),
        **flags,
        "unsupported_amounts": bad_amounts,
        "unsupported_amount": bool(bad_amounts),
        "language_ok": language_ok(answer, urdu),
        "sentences": len(sents),
        "length_ok": 1 <= len(sents) <= 4,
        "markdown": bool(re.search(r"\*\*|^#|^\s*[-*]\s", answer, re.M)),
        "products_named": sorted(app) + sorted(other),
        "empty": not answer.strip(),
    }


# ---------------------------------------------------------- reference-based

def _toks(s):
    return re.findall(r"\w+", s.lower())


def rouge_l(hyp, ref):
    a, b = _toks(hyp), _toks(ref)
    if not a or not b:
        return 0.0
    dp = [0] * (len(b) + 1)
    for x in a:
        prev = 0
        for j, y in enumerate(b, 1):
            cur = dp[j]
            dp[j] = prev + 1 if x == y else max(dp[j], dp[j - 1])
            prev = cur
    lcs = dp[-1]
    p, r = lcs / len(a), lcs / len(b)
    return 0.0 if lcs == 0 else 2 * p * r / (p + r)


def bleu4(hyp, refs):
    """Sentence BLEU-4 with add-one smoothing (Lin & Och 2004)."""
    h = _toks(hyp)
    rs = [_toks(r) for r in (refs if isinstance(refs, list) else [refs])]
    if not h:
        return 0.0
    logp = 0.0
    for n in range(1, 5):
        hc = Counter(tuple(h[i:i + n]) for i in range(len(h) - n + 1))
        mc = Counter()
        for r in rs:
            mc |= Counter(tuple(r[i:i + n]) for i in range(len(r) - n + 1))
        match = sum(min(c, mc[g]) for g, c in hc.items())
        total = max(len(h) - n + 1, 0)
        if n == 1 and match == 0:
            return 0.0
        logp += math.log((match + (n > 1)) / (total + (n > 1))) if total else math.log(1e-9)
    ref_len = min((abs(len(r) - len(h)), len(r)) for r in rs)[1]
    bp = 1.0 if len(h) > ref_len else math.exp(1 - ref_len / max(len(h), 1))
    return bp * math.exp(logp / 4)


def meteor(hyp, ref):
    try:
        from nltk.translate.meteor_score import meteor_score
        return float(meteor_score([_toks(ref)], _toks(hyp)))
    except Exception:  # noqa: BLE001 - optional dependency or missing wordnet
        return None


def bertscore(hyps, refs, model="roberta-large", lang="en"):
    try:
        from bert_score import score
    except ImportError:
        return None
    _, _, f = score(hyps, refs, model_type=model, lang=lang, rescale_with_baseline=True)
    return [float(x) for x in f]
