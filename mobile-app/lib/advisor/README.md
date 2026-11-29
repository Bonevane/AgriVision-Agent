# Advisor

The farmer build's chat: Gemma 4 E2B on the phone, answering from the app's
own data and rules through a small set of tools. Replaces
`lib/agent/wheat_agent_service.dart` (now used only by the research build's
Agent tab).

## How a question is answered

1. **Session** (`advisor.dart`). The system prompt (`prompt.dart`) carries the
   language, today's date and a one-line farm summary. If the language or the
   farm changed, or the conversation no longer fits, a new model session
   starts with the most recent question/answer pairs replayed (up to 30% of
   the 4,096-token context). Tool traffic is never replayed.
2. **Tools** (`tools.dart`). The model may call up to 3 tools a round, 3 rounds
   a question. Each tool reads the same stores and rules as the rest of the app
   and returns short facts (passages capped at 600 characters):

   | Tool | What it uses |
   |---|---|
   | `get_spray_advice` | `RustRules.advise` on the last scan, My field, the diary's last spray, the weather risk |
   | `get_farm_record` | My field, the diary, recent scans |
   | `check_photo` | The scan pipeline on an attached photo, then the rules |
   | `search_guide` | The rag_v4 knowledge base; refuses non-English queries |
   | `get_weather` | Rust infection model on the last 3 days, 5-day forecast (Open-Meteo) |
   | `web_search` | Research build only |

   A repeated call is refused; an unknown tool gets an error. Out of rounds,
   the model is told to answer with what it has.
3. **Checks** (`guards.dart`). Markdown is stripped. An empty answer, or one in
   the wrong language, is asked for once more. Any amount (g, ml, litres,
   گرام, ملی لیٹر...) whose number no tool returned is flagged, and the chat
   shows a warning under the answer.
4. **Events.** `Advisor.ask` streams `StepStarted`, `StepDone`, `AnswerReady`
   or `AdvisorFailed` (stopped, timeout, too many steps, model error). The chat
   screen shows each step live, then the answer with its cards (spray verdict,
   forecast, photo), guide sources and a listen button.

## Testing

- `test/advisor/`: the loop, tools, guards, compaction and chat screen,
  on a scripted model (`ScriptedModel`). Runs in CI.
- `tool/screens.sh only 4`: screenshots of the Advisor; the conversation scene
  runs the real loop and tools with scripted wording.
- `tool/advisor_eval.sh`: the evaluation on a phone with the real model
  (`eval_scenarios.dart`: 16 questions on a sample farm, Urdu and English).
  Writes `tool/out/advisor_eval_<date>.md`. Run it after any change to the
  prompt, the tools or the model, and add a scenario for every wrong answer
  seen on a phone.
