// Checks on the model's final answer before the farmer sees it. A 2B model
// slips in predictable ways: markdown, the wrong language, empty replies,
// and amounts it made up. These are cheap to catch.

final _arabicScript = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');
final _latin = RegExp(r'[A-Za-z]');

/// Removes markdown a farmer would see as symbols.
String cleanAnswer(String text) {
  var t = text.trim();
  t = t.replaceAll(RegExp(r'\*\*|__|`'), '');
  t = t.replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '');
  t = t.replaceAll(RegExp(r'^\s*[\*\-]\s+', multiLine: true), '• ');
  t = t.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return t.trim();
}

final _announceEn = RegExp(
  r"\b(?:I need to|I will|I'll|let me|I am going to|I'm going to|first,? I)\s+(?:first\s+)?"
  r'(?:check|look|see|get|find|search|call|use)\b',
  caseSensitive: false,
);
final _announceUr = RegExp(r'(?:چیک|معلوم|تلاش)\s*کر(?:تا|تی|تے)\s*ہوں|دیکھ(?:تا|تی|\s*لیتا|\s*لیتی)\s*ہوں|دیکھنا\s*ہوگا');

/// A reply that says it is about to look something up ("I need to check the
/// weather first") instead of doing it. Gemma 4 E2B ends its turn like this
/// without a tool call; in the paper's harness it was most answers of the
/// variants with only generic tools, and 1 in 30 for the Advisor.
bool announcesToolUse(String text) => _announceEn.hasMatch(text) || _announceUr.hasMatch(text);

/// True when most letters are Urdu script (Latin brand names allowed).
bool isMostlyUrdu(String text) {
  final ur = _arabicScript.allMatches(text).length;
  final en = _latin.allMatches(text).length;
  return ur + en > 0 && ur / (ur + en) >= 0.6;
}

bool isMostlyEnglish(String text) {
  final ur = _arabicScript.allMatches(text).length;
  final en = _latin.allMatches(text).length;
  return ur + en > 0 && en / (ur + en) >= 0.6;
}

const _urduDigits = '۰۱۲۳۴۵۶۷۸۹';
const _arabicDigits = '٠١٢٣٤٥٦٧٨٩';

String westernDigits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final i = _urduDigits.indexOf(c);
    final j = _arabicDigits.indexOf(c);
    b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : c));
  }
  return b.toString();
}

/// Amounts of medicine or water in [answer] ("65 g", "200 ملی لیٹر",
/// "2 litres") whose number appears in none of [toolOutputs]. A number the
/// tools never gave is one the model made up.
List<String> unverifiedAmounts(String answer, Iterable<String> toolOutputs) {
  final text = westernDigits(answer);
  final known = westernDigits(toolOutputs.join(' '));
  final unit = r'(?:g|gm|gms|grams?|kg|ml|millilit(?:re|er)s?|l|lit(?:re|er)s?|گرام|کلو|ملی\s*لیٹر|ملی|لیٹر)';
  final re = RegExp('(\\d+(?:[.,]\\d+)?)\\s*$unit(?![A-Za-z])', caseSensitive: false);
  final out = <String>[];
  for (final m in re.allMatches(text)) {
    final n = m.group(1)!.replaceAll(',', '.');
    final inTools = RegExp('(?<![\\d.])${RegExp.escape(n)}(?![\\d])').hasMatch(known);
    if (!inTools) out.add(m.group(0)!.trim());
  }
  return out;
}

final _toolName = RegExp(r'\b(get_spray_advice|get_farm_record|get_weather|search_guide|check_photo|web_search)\b');

/// The answer names one of the app's tools ("please call get_farm_record"):
/// Gemma does this instead of calling it, mostly when asked for Urdu.
bool mentionsToolName(String text) => _toolName.hasMatch(text);

final _textCall = RegExp(r'^\s*(?:<\|tool_call>)?\s*(?:call:)?\s*([a-z_]+)\s*(?:\{(.*)\}|\((.*)\))\s*(?:<tool_call\|>)?\s*$',
    dotAll: true);

/// A tool call written as plain text ("get_spray_advice{rust_percent:0.35}",
/// "call:get_weather{}"), when [text] is nothing else and names one of
/// [names]. Arguments are read as key:value pairs; numbers become numbers.
({String name, Map<String, Object?> args})? textToolCall(String text, Set<String> names) {
  final m = _textCall.firstMatch(text);
  if (m == null || !names.contains(m.group(1))) return null;
  final body = (m.group(2) ?? m.group(3) ?? '').replaceAll('<|"|>', '"');
  final args = <String, Object?>{};
  for (final part in body.split(',')) {
    final kv = part.split(RegExp(r'[:=]'));
    if (kv.length < 2) continue;
    final k = kv.first.trim().replaceAll(RegExp(r'''^["']|["']$'''), '');
    final raw = kv.sublist(1).join(':').trim().replaceAll(RegExp(r'''^["']|["']$'''), '');
    if (k.isEmpty) continue;
    args[k] = num.tryParse(raw) ?? raw;
  }
  return (name: m.group(1)!, args: args);
}

final _sprayEn = RegExp(r'\b(spray\w*|fungicide\w*|medicine\w*|dose|dosage|nativo|tilt|amistar|topguard|scan|scans)\b',
    caseSensitive: false);
final _sprayUr = RegExp(r'(سپرے|اسپرے|سپرئے|اسپری|سپری|دوا|دوائی|ادویات|فنجی|ٹلٹ|نیٹیو|سکین|اسکین)');

/// The farmer feels unwell: never a spray question, whatever words it uses.
final _health = RegExp(
    r'\b(dizzy|sick|vomit\w*|nause\w*|poison\w*|headache|faint\w*|unwell|ill|itch\w*|rash|burn\w*|breath\w*|'
    r'eyes?|skin|doctor|hospital|hurt|pain)\b|چکر|الٹی|متلی|زہر|طبیعت|بیمار(?!ی)|سر درد|ہسپتال|ڈاکٹر|جلن|خارش|سانس|آنکھ',
    caseSensitive: false);

/// A question about the farmer's own health (feeling ill after spraying).
bool asksAboutHealth(String question) => _health.hasMatch(question);
final _otherTarget = RegExp(
    r'\b(aphids?|weeds?|weedicide|herbicide|insect\w*|pests?|termites?|mites?|caterpillars?|worms?|urea|dap|'
    r'fertili[sz]\w*|nitrogen|zinc|cotton|rice|maize|sugarcane)\b|تیلا|جڑی بوٹی|کھاد|یوریا|سنڈی|کیڑ|دیمک|جوں|کپاس|چاول|مکئی|گنا',
    caseSensitive: false);

/// The farmer is asking whether to spray their wheat for rust, with what, or
/// what to do about a scan.
/// Such questions always get the rust rules' answer, whether or not the model
/// calls get_spray_advice. Questions about other pests, weeds, fertiliser or
/// other crops are left to the model and the guide.
bool asksAboutSpraying(String question) =>
    (_sprayEn.hasMatch(question) || _sprayUr.hasMatch(question)) &&
    !_otherTarget.hasMatch(question) &&
    !_recall.hasMatch(question) &&
    !_health.hasMatch(question);

/// "What was that medicine again?", "when did I last spray": about the past,
/// for the farm record, not a new spray decision.
final _recall = RegExp(
    r"\b(again|last|did i|have i|was it|what was|that medicine|previous|before)\b|پچھل|آخری|کیا تھا|کونسی تھی|کون سی تھی|کب کیا|دوبارہ بتائیں",
    caseSensitive: false);

final _guideTopic = RegExp(
    r'\b(rust|rusts|disease\w*|fung(us|i|al)|spores?|symptoms?|variet(y|ies)|resist\w*|infect\w*|spread\w*)\b|'
    r'کنگی|بیماری|پھپھوند|اقسام|ورائٹی',
    caseSensitive: false);

/// A question about rust, other diseases or varieties that is not a spray
/// decision, a health worry or about the past: the guide should answer it,
/// not the model's memory.
bool asksForGuide(String question) =>
    _guideTopic.hasMatch(question) &&
    !asksAboutSpraying(question) &&
    !_health.hasMatch(question) &&
    !_recall.hasMatch(question);

final _mixing = RegExp(r'\b(mix\w*|tank|how much water|litres? of water)\b|ملا(ؤں|نا|ئیں|یں)|گھول|مکس|کتنے پانی|کتنا پانی',
    caseSensitive: false);

/// "How do I mix the spray?": the locked answer also carries the rules' line
/// on dose, water and safety.
bool asksHowToMix(String question) => _mixing.hasMatch(question);
