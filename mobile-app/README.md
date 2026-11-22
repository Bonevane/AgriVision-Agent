# AgriVision mobile app

Flutter Android app: on-device wheat disease detection (ONNX Runtime), Gemma 4 E2B agent
(LiteRT-LM), and offline retrieval over the `rag_v4` knowledge base. The Dart package keeps its
original name, `wheat_agent_mobile`.

## Flavours

The same code builds two apps. Config lives in `lib/app/flavor.dart`.

| Flavour | App name | Application id | What's in it |
|---|---|---|---|
| `research` (default) | AgriVision Research | `com.wheatagent.wheat_agent_mobile` | All classifiers and segmenters, switchable; Vision, Gemma Chat, Agent, Benchmark tabs; RAM badge |
| `farmer` | AgriVision | `com.wheatagent.wheat_agent_mobile.farmer` | ViT-Tiny + PIDNet-S only; Scan and Advisor. The farmer UI is built here |

Research keeps the original application id, so existing installs (and their downloaded Gemma
model) upgrade in place. The farmer app installs alongside it and downloads Gemma separately.

```bash
flutter run                                          # research
flutter run --flavor farmer -t lib/main_farmer.dart  # farmer
flutter build apk --release --flavor farmer -t lib/main_farmer.dart
```

Models that only research needs are tagged `flavors: [research]` in `pubspec.yaml`, so they are
not in the farmer APK. If you change `FlavorConfig.farmer`'s models, change those tags too.

Android only: there are no iOS schemes for the flavours.

## Tests

```bash
flutter analyze
flutter test
flutter test integration_test/rag_v4_device_test.dart -d <device>   # needs a phone
```

CI (`.github/workflows/mobile-app.yml` at the repo root) runs analyze and the unit/widget tests on
every push to `main` that touches `mobile-app/`.

## Notes

- `MEMORY_METHODOLOGY.md` and `POWER_METHODOLOGY.md`: how the Benchmark tab's memory and power
  numbers are measured.
