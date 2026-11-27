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

String _westernDigits(String s) {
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
  final text = _westernDigits(answer);
  final known = _westernDigits(toolOutputs.join(' '));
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
