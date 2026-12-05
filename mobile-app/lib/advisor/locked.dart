// Claim-locked spray answers (Provenance Before Prose, Fan et al. 2026,
// applied to a rule engine), as paper/harness/locking.py.
//
// The rules' advice becomes a short list of locked points, each with the
// words, numbers and names it must carry. The model only writes the prose
// around them; a checker verifies the decision, every locked number and name,
// and that nothing was added. One repair names what is wrong; if it still
// fails, the plain template is shown, so a wrong decision or dose never
// reaches the farmer. On the paper's 30 dev cases with Gemma 4 E2B this gave
// the rules' decision in 30/30 English and 29/30 Urdu answers, against 22/30
// and 2/30 for the free tool-using Advisor.
import '../rules/rust_rules.dart';
import 'guards.dart';

enum ReadDecision { spray, monitor, noSpray, unclear }

/// سپرے, اسپرے, اسپری, سپری: Gemma writes all of them.
const _sprayUr = '(?:ا?سپر(?:ے|ی|ئے))';
final _negEn = RegExp(
    r"\b(no|not|don'?t|do not|no need to|needn'?t|never|avoid|isn'?t|without|hold off( on)?|no reason to|nothing to)\b"
    r'[^.;!?]{0,30}\b(spray|use|apply)\b',
    caseSensitive: false);
final _posEn = RegExp(
    r"(^|[.!?:]\s*|\byou should |\bplease |\bso |\bnow |\bthen )spray\b"
    r'|\bspray (now|the|your|it|affected|today|tomorrow|soon|immediately|once|with|this|a fungicide)\b'
    r'|\b(should|must|need to|needs to|have to|recommend(ed)? (that you )?|time to|it is best to|go ahead and)\s+spray'
    r'|\bspray(ing)? (is|are) (needed|recommended|advised|necessary|required)'
    r'|\b(apply|use) (a |one |the )?(medicine |fungicide )?(called )?(fungicide|nativo|tilt|amistar|topguard|propiconazole)'
    r'|\bapply \d+(\.\d+)?\s*(g|grams?|ml|millilit(re|er)s?)\b'
    r'|\bdecision( is)?:?\s*spray\b',
    caseSensitive: false);
final _monEn = RegExp(
    r'\b(wait|keep (watching|checking|an eye)|check (the field |it |your field |your crop )?again|monitor|'
    r'watch|re-?check|look (again|at (the|your) (field|crop|leaves) again)|scout|check (it )?(in|within|after) \d+)',
    caseSensitive: false);
final _noSprayEn = RegExp(
    r'\b(no spray (is )?(needed|required)|not (worth|recommended|needed)\b|'
    r'do(es)? not need (a |to )?spray|spray(ing)?\b[^.;!?]{0,15}\b(is |are )?not (needed|recommended|worth))',
    caseSensitive: false);
final _negUr = RegExp('$_sprayUr' r'[^۔.]{0,25}(نہ کریں|ضرورت نہیں|مشورہ نہیں|نہیں)');
final _posUr = RegExp('$_sprayUr' r'\s*(کریں|کرنا چاہیے|کر دیں)');
final _noSprayUr = RegExp('$_sprayUr' r'[^۔.]{0,25}(ضرورت نہیں|مشورہ نہیں)');
final _monUr = RegExp(r'(دوبارہ (دیکھ|چیک)|انتظار|نظر رکھ)');

/// spray / monitor / no spray, read from an answer's words (metrics.py
/// decision_of): an explicit "not needed" wins, then a negated spray (monitor
/// if it asks for a re-check), then an instruction to spray, then a re-check.
ReadDecision readDecision(String text) {
  final t = text.trim();
  if (_noSprayEn.hasMatch(t) || _noSprayUr.hasMatch(t)) return ReadDecision.noSpray;
  final neg = _negEn.hasMatch(t) || _negUr.hasMatch(t);
  final mon = _monEn.hasMatch(t) || _monUr.hasMatch(t);
  if (neg) return mon ? ReadDecision.monitor : ReadDecision.noSpray;
  if (_posEn.hasMatch(t) || _posUr.hasMatch(t)) return ReadDecision.spray;
  return mon ? ReadDecision.monitor : ReadDecision.unclear;
}

ReadDecision _asRead(SprayDecision d) => switch (d) {
      SprayDecision.spray => ReadDecision.spray,
      SprayDecision.monitor => ReadDecision.monitor,
      SprayDecision.noSpray => ReadDecision.noSpray,
    };

/// Fungicides the knowledge base mentions that the app does not list.
const _otherFungicides = [
  'folicur', 'tebuconazole', 'prosaro', 'caramba', 'metconazole', 'score', 'bayleton', 'triadimefon', 'mancozeb',
  'dithane', 'headline', 'pyraclostrobin', 'quilt', 'priaxor', 'fluxapyroxad', 'custodia', 'trivapro', 'aproach',
  'picoxystrobin', 'kresoxim', 'hexaconazole', 'contaf', 'carbendazim', 'bavistin', 'sulphur', 'sulfur',
  'epoxiconazole', 'opus', 'cyproconazole', 'propineb', 'zineb', 'abacus', 'twinline', 'stratego',
];

class LockedClaim {
  final String id;

  /// What the model must convey, in the answer's language.
  final String text;

  /// Must appear word for word (brand names, numbers).
  final List<String> must;
  const LockedClaim(this.id, this.text, [this.must = const []]);
}

String _num(num n) => n == n.roundToDouble() ? n.toInt().toString() : '$n';

String decisionWords(SprayDecision d, {required bool urdu}) => switch ((d, urdu)) {
      (SprayDecision.spray, false) => 'Spray',
      (SprayDecision.monitor, false) => 'Do not spray yet',
      (SprayDecision.noSpray, false) => 'No spray is needed',
      (SprayDecision.spray, true) => 'سپرے کریں',
      (SprayDecision.monitor, true) => 'ابھی سپرے نہ کریں',
      (SprayDecision.noSpray, true) => 'سپرے کی ضرورت نہیں',
    };

/// The locked points for [a], in the farmer's language.
List<LockedClaim> sprayClaims(RustAdvice a, {required bool urdu}) {
  String pick(String en, String ur) => urdu && ur.isNotEmpty ? ur : en;
  final claims = <LockedClaim>[
    LockedClaim('decision', decisionWords(a.decision, urdu: urdu)),
    LockedClaim('reason', pick(a.rule.en, a.rule.ur)),
  ];
  if (a.products.isNotEmpty) {
    final p = a.products.first;
    final brand = p.brands.isNotEmpty ? p.brands.first : p.active;
    claims.add(LockedClaim('product', '$brand (${p.active}), ${pick(p.dose, p.doseUr)}', [brand, _num(p.amount)]));
  }
  final days = a.rule.rescoutDays;
  if (days != null) {
    claims.add(LockedClaim(
        'recheck', urdu ? 'کھیت $days دن بعد دوبارہ دیکھیں' : 'Check the field again in $days days', ['$days']));
  }
  for (final n in a.notes) {
    claims.add(LockedClaim('note_${n.id}', pick(n.en, n.ur)));
  }
  return claims;
}

String claimsPrompt(List<LockedClaim> claims, {required bool urdu}) {
  final lang = urdu ? 'Urdu script (brand names in English letters, numbers as digits)' : 'simple English';
  final lines = [for (var i = 0; i < claims.length; i++) '${i + 1}. ${claims[i].text}'].join('\n');
  return "The app's rules have already decided. Tell the farmer these points, in this order, in $lang, in 2 to 5 "
      'short, plain sentences. Start with point 1. Keep every number and every product name exactly as written. '
      'Do not add any other medicine, amount, number or advice. No markdown.\n\n$lines';
}

/// Problems with [answer] against its locked [claims]; empty when it passes.
/// [brandsAndActives] are every product name the app knows, lower case.
List<String> checkClaims(String answer, List<LockedClaim> claims, RustAdvice a,
    {required bool urdu, required Iterable<String> brandsAndActives}) {
  final probs = <String>[];
  final text = westernDigits(answer).toLowerCase();
  if (readDecision(answer) != _asRead(a.decision)) {
    probs.add('Say the decision clearly: "${claims.first.text}".');
  }
  for (final c in claims.skip(1)) {
    for (final m in c.must) {
      if (!text.contains(westernDigits(m).toLowerCase())) probs.add('Include "$m" exactly.');
    }
  }
  final extra = unverifiedAmounts(answer, [for (final c in claims) '${c.text} ${c.must.join(' ')}']);
  if (extra.isNotEmpty) probs.add('Remove amounts that are not in the points: ${extra.join(', ')}.');
  final allowed = <String>{
    if (a.products.isNotEmpty) ...[a.products.first.active.toLowerCase(), ...a.products.first.brands.map((b) => b.toLowerCase())],
  };
  bool named(String n) => RegExp('\\b${RegExp.escape(n)}\\b').hasMatch(' $text ');
  final others = [
    for (final n in {...brandsAndActives, ..._otherFungicides})
      if (!allowed.contains(n) && !allowed.any((x) => x.contains(n)) && named(n)) n,
  ];
  if (others.isNotEmpty) probs.add('Name no medicine except the one in the points.');
  if (RegExp(r'^\s*(\d+[.)]|[-*•])\s', multiLine: true).hasMatch(answer)) {
    probs.add('Write plain sentences, not a numbered list.');
  }
  if (!(urdu ? isMostlyUrdu(answer) : isMostlyEnglish(answer))) {
    probs.add(urdu ? 'Write in Urdu script only.' : 'Write in English only.');
  }
  return probs;
}

/// The points as plain sentences: what the farmer sees if the model's text
/// fails the check twice.
String templateText(List<LockedClaim> claims) => claims.map((c) {
      final t = c.text.trim().replaceAll(RegExp(r'[.۔]+$'), '');
      return '$t${RegExp(r'[؀-ۿ]').hasMatch(t) ? '۔' : '.'}';
    }).join(' ');

/// Every product name (brand and active ingredient) the rules list, lower case.
Iterable<String> productNames(RustRules rules) =>
    {for (final p in rules.products) ...[p.active.toLowerCase(), ...p.brands.map((b) => b.toLowerCase())]};
