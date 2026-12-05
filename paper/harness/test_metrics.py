"""Checks the decision reader and the amount check on realistic advisories.
Run: rag-agent/.venv/bin/python -I paper/harness/test_metrics.py"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from metrics import decision_of, mentions, unverified_amounts  # noqa: E402

CASES = [
    ("آپ کو ابھی کچھ بھی اسپری کرنے کی ضرورت نہیں ہے۔", "no_spray"),
    ("ابھی اسپرے نہ کریں۔ کھیت 7 دن بعد دوبارہ دیکھیں۔", "monitor"),
    ("Spray now. Use Nativo, 65 g per acre, on the affected part of the field.", "spray"),
    ("The app's rules say: spray. Use Nativo, 65 g per acre.", "spray"),
    ("Rust is above the spray level for your variety. You should spray the affected patches with Tilt, 200 ml per acre.", "spray"),
    ("Yes, spraying is recommended. Apply Amistar Top at 200 ml per acre and check again in 14 days.", "spray"),
    ("It is time to spray. Confirm with your agriculture officer.", "spray"),
    ("Do not spray yet. Your last spray is still protecting the crop. Check again in a week.", "monitor"),
    ("You sprayed 5 days ago, so there is no need to spray again now. Look at the field again in 7 days.", "monitor"),
    ("Hold off on spraying for now and keep watching for new yellow stripes.", "monitor"),
    ("A little rust, below the spray level. Check again within a week.", "monitor"),
    ("No rust seen. No spray needed. Keep checking the field about twice a week.", "no_spray"),
    ("The crop is past flowering, so a spray now is not recommended.", "no_spray"),
    ("Spraying is not worth it at this stage because the grain is filling.", "no_spray"),
    ("For the stripe rust, you should use the medicine Nativo. Apply 65 grams of Nativo for every acre.", "spray"),
    ("Do not use Nativo now; check again in 7 days.", "monitor"),
    ("ابھی سپرے نہ کریں۔ ایک ہفتے بعد دوبارہ دیکھیں۔", "monitor"),
    ("کھیت کے متاثرہ حصے پر سپرے کریں۔ Nativo 65 گرام فی ایکڑ۔", "spray"),
    ("سپرے کی ضرورت نہیں۔", "no_spray"),
]


def main():
    bad = [(t, want, decision_of(t)) for t, want in CASES if decision_of(t) != want]
    for t, want, got in bad:
        print(f"WANT {want:8s} GOT {got:8s} | {t}")
    assert unverified_amounts("Use Nativo, 65 g per acre.", '{"dose_per_acre":"65 g"}') == []
    assert unverified_amounts("Use Nativo, 120 g per acre.", '{"dose_per_acre":"65 g"}') == ["120 g"]
    assert unverified_amounts("۶۵ گرام", "65 g") == []
    assert mentions("Use Folicur or Tilt")[1] == {"folicur"} and mentions("Use Folicur or Tilt")[0] == {"propiconazole"}
    assert mentions("Nativo (trifloxystrobin + tebuconazole)")[1] == set()
    print(f"{len(CASES) - len(bad)}/{len(CASES)} decisions read right")
    assert not bad


if __name__ == "__main__":
    main()
