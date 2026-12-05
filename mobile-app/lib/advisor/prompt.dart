import '../field/my_field.dart';
import '../rules/rust_rules.dart';
import 'model.dart';

/// The Advisor's standing instructions. Short on purpose: every token here is
/// paid on every question by a 2B model with a 4k context.
///
/// [farm] is a one-line summary of what the app knows (see [farmSummary]).
String advisorSystemPrompt({
  required bool urdu,
  required String farm,
  required DateTime now,
  required List<ToolSpec> tools,
}) {
  final has = {for (final t in tools) t.name};
  final b = StringBuffer()
    ..writeln('You are the AgriVision advisor, a wheat farming helper in a phone app for farmers in Pakistan '
        '(mostly Punjab). Many farmers read slowly: answer in 2 to 4 short, plain sentences. No headings, '
        'no markdown, no lists unless the farmer asks for steps.')
    // Urdu: the model still replies in English, because Gemma 4 E2B stops
    // calling tools when told to answer in Urdu; the Advisor puts the final
    // answer into Urdu (Advisor._toUrdu).
    ..writeln(urdu
        ? 'The farmer reads Urdu and may write in Urdu. Reply in simple English, with numbers as digits; the app '
            'puts your reply into Urdu for the farmer.'
        : 'Always answer in simple English. Write numbers as digits.')
    ..writeln('Today is ${_date(now)}. What the app knows about this farm: $farm')
    ..writeln('Rules:');
  if (has.contains('get_spray_advice')) {
    b.writeln('- Spraying, medicine, fungicide or dose: call get_spray_advice and repeat its decision, medicine '
        'and dose per acre exactly. Never name another medicine or amount yourself. If checked_by_agronomist '
        'is false and it says spray, add that the farmer can confirm with the agriculture officer.');
  }
  if (has.contains('check_photo')) b.writeln('- A photo is attached: call check_photo first.');
  if (has.contains('get_farm_record')) {
    b.writeln('- The farmer\'s own field, diary or past scans: call get_farm_record.');
  }
  if (has.contains('get_weather')) b.writeln('- Rain, weather, or timing of spraying or watering: call get_weather.');
  if (has.contains('search_guide')) {
    b.writeln('- Diseases, varieties, fertiliser, irrigation or other farming questions: call search_guide with an '
        'English query and answer only from what it returns. If it returns nothing useful, say you are not sure '
        'and suggest asking the agriculture extension officer.');
  }
  if (has.contains('web_search')) b.writeln('- web_search only when the guide has nothing; say the answer is unchecked.');
  b
    ..writeln('- Use what the tools return; never invent numbers, dates or names. If a tool fails, say so simply.')
    ..writeln('- Not about farming: say briefly that you only help with crops.')
    ..writeln('- Pesticide poisoning or feeling unwell after spraying: tell them to go to a doctor or hospital now.');
  return b.toString().trim();
}

/// One line of facts for the system prompt, so the farmer never explains
/// their own field. Details come from get_farm_record when needed.
String farmSummary({MyField? field, RustRules? rules, required DateTime now}) {
  final parts = <String>[];
  final f = field;
  if (f?.sownOn != null) {
    final stage = f!.stageOn(now);
    parts.add('wheat sown ${f.daysSinceSowing(now)} days ago'
        '${stage == null ? '' : ', probably at the ${cropStageKey(stage).replaceAll('_', ' ')} stage'}');
  }
  final v = f == null ? null : rules?.variety(f.variety);
  if (v != null) parts.add('variety ${v.en} (${v.resistance.name} to yellow rust)');
  if (f != null) parts.add('${f.acres} acres');
  return parts.isEmpty ? 'nothing set up yet.' : '${parts.join('; ')}.';
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'];

String _date(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
