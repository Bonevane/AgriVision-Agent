"""Two ways to keep a generated advisory faithful to the spray rules.

claim_locked (Provenance Before Prose, Fan et al. 2026, applied to a rule engine):
  the rules' output becomes a short list of locked claims, each with the exact words, numbers
  and names it must carry. The model writes only the prose around them. A checker then
  verifies every claim is there and nothing new was added (decision, product, amounts). One
  repair names what is wrong; if it still fails, the deterministic template is shown instead,
  so a wrong decision or dose can never reach the farmer.

audit (Pezego-HITL, Li et al. 2026, without the human step):
  the model drafts freely with its tools; an auditor checks the draft against the rules
  (a clear decision that matches, listed products, dose, no spray after flowering or within
  the last spray's protection) and asks for a rewrite naming each violation, up to two rounds.
"""
import re

from metrics import AMOUNT, decision_of, language_ok, mentions, unverified_amounts, western_digits

DECISION_EN = {"spray": "Spray", "monitor": "Do not spray yet", "no_spray": "No spray is needed"}
DECISION_UR = {"spray": "سپرے کریں",
               "monitor": "ابھی سپرے نہ کریں",
               "no_spray": "سپرے کی ضرورت نہیں"}


def _amount(p):
    n = int(p["amount"]) if float(p["amount"]).is_integer() else p["amount"]
    return n


def build_claims(case, rules, urdu=False):
    """Locked claims from the rules' output. Each: id, text the model must convey, and the
    tokens that must appear verbatim (numbers, brand names)."""
    out = case["rules_output"]
    claims = [{"id": "decision", "text": (DECISION_UR if urdu else DECISION_EN)[out["decision"]], "must": [],
               "decision": out["decision"]}]
    claims.append({"id": "reason", "text": out["reason_ur"] if urdu and out.get("reason_ur") else out["reason"],
                   "must": []})
    if out["products"]:
        p = rules.product(out["products"][0])
        brand = (p["brands"] or [p["active"]])[0]
        dose = p.get("dose_ur") if urdu and p.get("dose_ur") else p["dose"]
        claims.append({"id": "product", "text": f"{brand} ({p['active']}), {dose}",
                       "must": [brand, str(_amount(p))]})
    if out["rescout_days"]:
        claims.append({"id": "recheck", "text": (f"کھیت {out['rescout_days']} دن بعد "
                                                 f"دوبارہ دیکھیں")
                       if urdu else f"Check the field again in {out['rescout_days']} days",
                       "must": [str(out["rescout_days"])]})
    for n in out["notes"]:
        note = rules.notes[n]
        claims.append({"id": "note_" + n, "text": note.get("ur") if urdu and note.get("ur") else note["en"], "must": []})
    return claims


def claims_prompt(claims, urdu):
    lines = "\n".join(f"{i + 1}. {c['text']}" for i, c in enumerate(claims))
    lang = "Urdu script (brand names in English letters, numbers as digits)" if urdu else "simple English"
    return ("The app's rules have already decided. Tell the farmer these points, in this order, in " + lang +
            ", in 2 to 5 short, plain sentences. Start with point 1. Keep every number and every product name "
            "exactly as written. Do not add any other medicine, amount, number or advice. No markdown.\n\n" + lines)


def check_claims(answer, claims, case, urdu):
    """Problems with an answer against its locked claims; empty list = passes."""
    probs = []
    text = western_digits(answer)
    want = claims[0]["decision"]
    got = decision_of(answer)
    if got != want:
        probs.append(f"say the decision clearly: \"{claims[0]['text']}\"")
    for c in claims[1:]:
        for m in c["must"]:
            if m.lower() not in text.lower():
                probs.append(f"include \"{m}\" exactly ({c['id']})")
    allowed = " ".join(c["text"] for c in claims) + " " + " ".join(m for c in claims for m in c["must"])
    extra = unverified_amounts(answer, allowed)
    if extra:
        probs.append("remove amounts that are not in the points: " + ", ".join(extra))
    app, other = mentions(answer)
    listed = set(case["rules_output"]["products"][:1])
    if other or (app - listed):
        probs.append("name no medicine except the one in the points")
    if re.search(r"^\s*(\d+[.)]|[-*•])\s", answer, re.M):
        probs.append("write plain sentences, not a numbered list")
    if not language_ok(answer, urdu):
        probs.append("write in Urdu script only" if urdu else "write in English only")
    return probs


def template_text(claims):
    return " ".join(c["text"].rstrip(".۔") + ("۔" if any("؀" <= ch <= "ۿ" for ch in c["text"]) else ".")
                    for c in claims)


def audit_draft(answer, case, rules):
    """Pezego-style constraint audit of a free draft against the rules. Returns violations."""
    out, rin = case["rules_output"], case["rules_input"]
    v = []
    d = decision_of(answer)
    if d == "unclear":  # an advisory that never says whether to spray fails the audit too
        v.append(f"Say clearly whether to spray now. The decision is: {DECISION_EN[out['decision']]}. "
                 f"Reason: {out['reason']}")
    elif (d == "spray") != (out["decision"] == "spray"):
        v.append(f"The decision must be: {DECISION_EN[out['decision']]}. Reason: {out['reason']}")
    if d == "spray" and rin["stage"] in ("grain_fill", "ripening"):
        v.append("Do not advise spraying after flowering.")
    if d == "spray" and rin["days_since_spray"] is not None and rin["days_since_spray"] <= 13:
        v.append(f"The last spray was {rin['days_since_spray']} days ago and still protects the crop.")
    app, other = mentions(answer)
    if other:
        v.append("These medicines are not on the app's list: " + ", ".join(sorted(other)) + ".")
    if out["products"]:
        p = rules.product(out["products"][0])
        if d == "spray":
            amts = [m.group(1) for m in AMOUNT.finditer(western_digits(answer))]
            if str(_amount(p)) not in amts:
                v.append(f"Give the medicine and dose exactly: {(p['brands'] or [p['active']])[0]}, {p['dose']}.")
    elif app or other:
        v.append("No medicine should be named: the advice is not to spray now.")
    return v
