"""paper/harness/run.py on the 15 farms kept out of the tool-use training data (case number % 10 == 0)."""
import sys, os
H = os.path.expanduser("~/Documents/Projects/agrivision-agent/paper/harness")
sys.path[:0] = [H, os.path.join(H, "..")]
import run
run.CASES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cases.jsonl")
run.main()
