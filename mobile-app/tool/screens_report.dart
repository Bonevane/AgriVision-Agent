// Builds test_screens/out/report/index.html from the screenshot harness's
// shots and findings (test_screens/harness.dart), and compares each shot with
// the approved baseline in test_screens/baseline/.
//
//   dart run tool/screens_report.dart            build the report
//   dart run tool/screens_report.dart --approve  take the current shots as the baseline
//
// Usually run through tool/screens.sh.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

const _out = 'test_screens/out';
const _base = 'test_screens/baseline';
const _thumbWidth = 600;

Future<void> main(List<String> args) async {
  final metaDir = Directory('$_out/meta');
  if (!metaDir.existsSync()) {
    stderr.writeln('No shots yet: run tool/screens.sh first.');
    exit(1);
  }
  if (args.contains('--approve')) return _approve();

  final metas = metaDir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .map((f) => jsonDecode(f.readAsStringSync()) as Map<String, dynamic>)
      .toList()
    ..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));

  final report = Directory('$_out/report');
  if (report.existsSync()) report.deleteSync(recursive: true);
  for (final d in ['img', 'diff', 'fonts', 'icon']) {
    Directory('${report.path}/$d').createSync(recursive: true);
  }
  File('assets/fonts/GoogleSansFlex.ttf').copySync('${report.path}/fonts/GoogleSansFlex.ttf');
  const res = 'android/app/src/main/res';
  File('$res/mipmap-xxxhdpi/ic_launcher.png').copySync('${report.path}/icon/legacy.png');
  File('$res/mipmap-xxxhdpi/ic_launcher_foreground.png').copySync('${report.path}/icon/foreground.png');

  // Encode thumbnails and diffs in parallel isolates.
  final hasBaseline = Directory('$_base/shots').existsSync();
  final cores = math.max(2, Platform.numberOfProcessors - 1);
  final results = <String, Map<String, Object?>>{};
  for (var i = 0; i < metas.length; i += cores) {
    final batch = metas.skip(i).take(cores).map((m) => m['name'] as String).toList();
    final done = await Future.wait(batch.map((n) => Isolate.run(() => _process(n, report.path, hasBaseline))));
    for (var k = 0; k < batch.length; k++) {
      results[batch[k]] = done[k];
    }
  }

  final baselineNames = hasBaseline
      ? Directory('$_base/shots').listSync().map((f) => f.uri.pathSegments.last.replaceAll('.png', '')).toSet()
      : <String>{};
  final removed = baselineNames.difference(metas.map((m) => m['name'] as String).toSet()).toList()..sort();

  final shots = [
    for (final m in metas) {...m, ...results[m['name']]!},
  ];
  final data = jsonEncode({
    'generated': DateTime.now().toIso8601String(),
    'hasBaseline': hasBaseline,
    'removed': removed,
    'shots': shots,
  });
  File('${report.path}/index.html').writeAsStringSync(_page.replaceFirst('/*DATA*/null', data));

  final errors = shots.where((s) => (s['errors'] as List).isNotEmpty).length;
  final a11y = shots
      .where((s) => (s['checks'] as List).any((c) => (c as Map)['passed'] == false && c['accepted'] == null))
      .length;
  final changed = shots.where((s) => s['diff'] == 'changed' || s['diff'] == 'size').length;
  final added = shots.where((s) => s['diff'] == 'new').length;
  stdout.writeln('${shots.length} shots · $errors with layout errors · $a11y with accessibility findings'
      '${hasBaseline ? ' · $changed changed, $added new, ${removed.length} gone since the baseline' : ' · no baseline yet (tool/screens.sh approve)'}');
  stdout.writeln('Report: ${File('${report.path}/index.html').absolute.path}');
}

/// Thumbnail and baseline comparison for one shot (runs in an isolate).
Map<String, Object?> _process(String name, String reportPath, bool hasBaseline) {
  final png = File('$_out/shots/$name.png');
  final shot = img.decodePng(png.readAsBytesSync())!;
  final thumb = img.copyResize(shot, width: _thumbWidth, interpolation: img.Interpolation.average);
  File('$reportPath/img/$name.jpg').writeAsBytesSync(img.encodeJpg(thumb, quality: 84));

  var diff = hasBaseline ? 'new' : 'none';
  double changedShare = 0;
  final basePng = File('$_base/shots/$name.png');
  if (hasBaseline && basePng.existsSync()) {
    final base = img.decodePng(basePng.readAsBytesSync())!;
    if (base.width != shot.width || base.height != shot.height) {
      diff = 'size';
    } else {
      // Grey copy of the new shot, with every pixel that changed in red.
      final out = img.Image(width: shot.width, height: shot.height);
      var changed = 0;
      for (var y = 0; y < shot.height; y++) {
        for (var x = 0; x < shot.width; x++) {
          final a = shot.getPixel(x, y), b = base.getPixel(x, y);
          final d = math.max((a.r - b.r).abs(), math.max((a.g - b.g).abs(), (a.b - b.b).abs()));
          if (d > 24) {
            changed++;
            out.setPixelRgb(x, y, 230, 30, 30);
          } else {
            final g = (0.3 * a.r + 0.59 * a.g + 0.11 * a.b);
            final v = (235 + (g - 235) * 0.25).round().clamp(0, 255);
            out.setPixelRgb(x, y, v, v, v);
          }
        }
      }
      changedShare = changed / (shot.width * shot.height);
      if (changed > 40) {
        diff = 'changed';
        final small = img.copyResize(out, width: _thumbWidth, interpolation: img.Interpolation.average);
        File('$reportPath/diff/$name.jpg').writeAsBytesSync(img.encodeJpg(small, quality: 84));
      } else {
        diff = 'same';
      }
    }
  }
  return {'diff': diff, 'changedShare': changedShare};
}

void _approve() {
  final base = Directory(_base);
  if (base.existsSync()) base.deleteSync(recursive: true);
  for (final d in ['shots', 'meta']) {
    final to = Directory('$_base/$d')..createSync(recursive: true);
    for (final f in Directory('$_out/$d').listSync().whereType<File>()) {
      f.copySync('${to.path}/${f.uri.pathSegments.last}');
    }
  }
  stdout.writeln('Baseline set: ${Directory('$_base/shots').listSync().length} shots in $_base.');
}

const _page = r'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>AgriVision Screens</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Noto+Naskh+Arabic&display=swap">
<style>
/* Layout: a review board of phone screens grouped by the farmer's path; Urdu beside English; findings on each card. */
@font-face { font-family: "Google Sans Flex"; src: url("fonts/GoogleSansFlex.ttf") format("truetype"); font-weight: 100 1000; font-display: swap; }
:root {
  --bg: #F8FAF0; --surface: #ECEFE4; --ink: #191D16; --muted: #43493F; --line: #C3C8BB;
  --primary: #2E6B36; --on-primary: #FFFFFF; --frame: #191D16;
  --err-bg: #FFDAD6; --err: #93000A; --warn-bg: #FFDF9C; --warn: #5C4300; --chg-bg: #D3E4FF; --chg: #0B3A66; --ok-bg: #CDEBC9; --ok: #1D4D22;
  --sans: "Google Sans Flex", "Segoe UI", system-ui, sans-serif; --urdu: "Noto Naskh Arabic", serif;
}
@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) {
  --bg: #11140F; --surface: #1D211A; --ink: #E1E4D9; --muted: #C3C8BB; --line: #43493F; --primary: #98D89A; --on-primary: #00390F; --frame: #2E322A;
  --err-bg: #5C1414; --err: #FFDAD6; --warn-bg: #3F2E00; --warn: #FFDF9C; --chg-bg: #0B2D52; --chg: #D3E4FF; --ok-bg: #1F3A1F; --ok: #CDEBC9; color-scheme: dark } }
:root[data-theme="dark"] {
  --bg: #11140F; --surface: #1D211A; --ink: #E1E4D9; --muted: #C3C8BB; --line: #43493F; --primary: #98D89A; --on-primary: #00390F; --frame: #2E322A;
  --err-bg: #5C1414; --err: #FFDAD6; --warn-bg: #3F2E00; --warn: #FFDF9C; --chg-bg: #0B2D52; --chg: #D3E4FF; --ok-bg: #1F3A1F; --ok: #CDEBC9; color-scheme: dark }
* { box-sizing: border-box }
body { background: var(--bg); color: var(--ink); font: 400 16px/1.5 var(--sans); margin: 0 }
.wrap { max-width: 1280px; margin: 0 auto; padding-left: max(16px, env(safe-area-inset-left, 0px)); padding-right: max(16px, env(safe-area-inset-right, 0px)); padding-block: 28px 64px }
header.top { display: flex; gap: 18px; align-items: center; flex-wrap: wrap }
.appicon { width: 72px; height: 72px; border-radius: 50%; background: #2E6B36 url(icon/foreground.png) center / 150% no-repeat; flex: none }
h1 { font-size: clamp(26px, 4vw, 40px); line-height: 1.1; margin: 0; font-weight: 650; text-wrap: balance }
h1 .ur { font-family: var(--urdu); font-weight: 400; color: var(--primary); margin-inline-start: 10px; font-size: .8em }
.lede { color: var(--muted); margin: 4px 0 0; max-width: 72ch }
.stats { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 18px }
.stat { border-radius: 14px; padding: 8px 14px; background: var(--surface); font-size: 14px }
.stat b { font-size: 20px; font-variant-numeric: tabular-nums; margin-inline-end: 6px }
.stat.err { background: var(--err-bg); color: var(--err) } .stat.warn { background: var(--warn-bg); color: var(--warn) } .stat.chg { background: var(--chg-bg); color: var(--chg) }
.bar { position: sticky; top: env(safe-area-inset-top, 0px); z-index: 5; background: var(--bg); display: flex; flex-wrap: wrap; gap: 10px 18px; align-items: center; padding-block: 12px; margin-top: 16px; border-bottom: 1px solid var(--line) }
body::before { content: ""; position: fixed; inset: 0 0 auto; height: env(safe-area-inset-top, 0px); z-index: 10; background: var(--bg) }
.group { display: inline-flex; gap: 3px; align-items: center }
.group .lbl { font-size: 13px; color: var(--muted); margin-inline-end: 6px }
.group button { font: 600 14px/1 var(--sans); border: 0; background: var(--surface); color: var(--ink); padding: 10px 13px; cursor: pointer; border-radius: 6px }
.group button:first-of-type { border-start-start-radius: 20px; border-end-start-radius: 20px }
.group button:last-of-type { border-start-end-radius: 20px; border-end-end-radius: 20px }
.group button[aria-pressed="true"] { background: var(--primary); color: var(--on-primary); border-radius: 20px }
.group button .u { font-family: var(--urdu); font-weight: 400 }
button:focus-visible, a:focus-visible, .shot:focus-visible { outline: 3px solid var(--primary); outline-offset: 2px }
section { padding-top: 34px }
section h2 { font-size: 24px; margin: 0 0 14px; font-weight: 650 }
.grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 400px), 1fr)); gap: 30px 24px; align-items: start }
.grid.one { grid-template-columns: repeat(auto-fill, minmax(min(100%, 230px), 1fr)) }
.card { min-width: 0 }
.pair { display: grid; grid-template-columns: repeat(var(--n, 2), 1fr); gap: 10px; align-items: start }
.shot { display: block; position: relative; border-radius: 22px; overflow: hidden; border: 5px solid var(--frame); background: var(--frame); max-height: 780px; cursor: zoom-in; padding: 0; width: 100% }
.shot img { width: 100%; display: block }
.shot .fold { position: absolute; left: 0; right: 0; border-top: 2px dashed #E1E4D9; pointer-events: none }
.shot .fold span { position: absolute; inset-inline-end: 6px; top: 2px; font: 600 10px var(--sans); color: #fff; background: rgba(0,0,0,.55); padding: 1px 6px; border-radius: 6px }
.shot .more { position: absolute; inset: auto 0 0; padding: 26px 0 8px; text-align: center; font: 600 12px var(--sans); color: #fff; background: linear-gradient(transparent, rgba(0,0,0,.7)) }
.shot .tag { position: absolute; top: 8px; inset-inline-start: 8px; font: 700 11px var(--sans); padding: 3px 8px; border-radius: 8px }
.tag.err { background: var(--err-bg); color: var(--err) } .tag.warn { background: var(--warn-bg); color: var(--warn) } .tag.chg { background: var(--chg-bg); color: var(--chg) }
.card h3 { margin: 10px 2px 0; font-size: 17px; font-weight: 650 }
.card .meta { margin: 0 2px; font-size: 12px; color: var(--muted); font-variant-numeric: tabular-nums }
.card p { margin: 4px 2px 0; color: var(--muted); font-size: 14px; line-height: 1.45 }
.finds { margin: 8px 2px 0; display: grid; gap: 6px }
.find { font-size: 13px; border-radius: 12px; padding: 6px 10px; line-height: 1.4 }
.find.err { background: var(--err-bg); color: var(--err) } .find.warn { background: var(--warn-bg); color: var(--warn) } .find.ok { background: var(--surface); color: var(--muted) }
.find details summary { cursor: pointer; font-weight: 600 }
.find pre { white-space: pre-wrap; font: 12px/1.4 ui-monospace, monospace; margin: 6px 0 0; max-height: 180px; overflow: auto }
.empty { color: var(--muted); padding: 40px 0 }
.icons { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 300px), 1fr)); gap: 24px; align-items: start }
.launcher { background: var(--surface); border-radius: 28px; padding: 20px; display: flex; gap: 20px; flex-wrap: wrap; align-items: end }
.launcher figure { margin: 0; text-align: center; font-size: 13px; color: var(--muted) }
.launcher .ic { width: 72px; height: 72px; margin: 0 auto 6px; background: #2E6B36 url(icon/foreground.png) center / 150% no-repeat }
dialog { border: 0; padding: 0; background: transparent; width: min(96vw, 560px); max-height: 94vh }
dialog::backdrop { background: rgba(10, 12, 9, .85) }
dialog .cap { color: #fff; font-weight: 600; padding: 8px 4px; display: flex; justify-content: space-between; gap: 10px; align-items: center; flex-wrap: wrap }
dialog .cap .btns { display: flex; gap: 6px }
dialog button { font: 600 14px var(--sans); background: #fff; color: #191D16; border: 0; border-radius: 999px; padding: 8px 14px; cursor: pointer }
dialog button[aria-pressed="true"] { background: #98D89A }
dialog img { width: 100%; display: block; border-radius: 16px }
</style>
</head>
<body>
<div class="wrap">
  <header class="top">
    <div class="appicon" role="img" aria-label="App icon"></div>
    <div>
      <h1>AgriVision screens <span class="ur" lang="ur" dir="rtl">ایگری وژن</span></h1>
      <p class="lede" id="lede"></p>
    </div>
  </header>
  <div class="stats" id="stats"></div>
  <div class="bar" id="bar"></div>
  <main id="main"></main>
  <section id="icons-sec">
    <h2>App icon</h2>
    <div class="launcher">
      <figure><div class="ic" style="border-radius:50%"></div>Circle</figure>
      <figure><div class="ic" style="border-radius:30%"></div>Squircle</figure>
      <figure><div class="ic" style="border-radius:16%"></div>Rounded</figure>
      <figure><img src="icon/legacy.png" alt="Legacy icon" style="width:72px;height:72px;display:block;margin:0 auto 6px">Older phones</figure>
    </div>
  </section>
</div>
<dialog id="lb" aria-label="Screen at full length">
  <div class="cap"><span id="lb-cap"></span><span class="btns"><button type="button" id="lb-diff" aria-pressed="false" hidden>Show changes</button><button type="button" id="lb-close">Close</button></span></div>
  <img id="lb-img" alt="">
</dialog>
<script>
const DATA = /*DATA*/null;
const state = { lang: 'both', device: null, scale: null, view: 'all' };
try { Object.assign(state, JSON.parse(localStorage.getItem('screens-view') || '{}')); } catch (e) {}
const uniq = a => [...new Set(a)];
const devices = uniq(DATA.shots.map(s => s.device));
const scales = uniq(DATA.shots.map(s => s.scale)).sort();
if (!devices.includes(state.device)) state.device = devices.includes('phone') ? 'phone' : devices[0];
if (!scales.includes(state.scale)) state.scale = scales[0];
const errorsOf = s => s.errors.length;
const a11yOf = s => s.checks.filter(c => c.passed === false && !c.accepted);
const acceptedOf = s => s.checks.filter(c => c.passed === false && c.accepted);
const changedOf = s => s.diff === 'changed' || s.diff === 'size' || s.diff === 'new';
const esc = t => String(t).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
const checkName = { 'tap-target': 'Tap targets under 48 dp', labels: 'Buttons without a label', contrast: 'Text contrast too low' };

function stats() {
  const s = DATA.shots;
  const items = [
    ['', new Set(s.map(x => x.id)).size, 'screens'],
    ['', s.length, 'shots'],
    ['err', s.filter(errorsOf).length, 'with layout errors'],
    ['warn', s.filter(x => a11yOf(x).length).length, 'with accessibility findings'],
  ];
  if (DATA.hasBaseline) items.push(['chg', s.filter(changedOf).length, 'changed since approval']);
  document.getElementById('stats').innerHTML = items.map(([k, n, t]) => `<div class="stat ${k}"><b>${n}</b>${t}</div>`).join('');
  const when = new Date(DATA.generated).toLocaleString();
  document.getElementById('lede').textContent = `Every farmer screen rendered from the Flutter code with the real fonts and icons. ` +
    `Dashed line: where the phone screen ends. Built ${when}.` + (DATA.hasBaseline ? '' : ' No baseline approved yet, so nothing is marked as changed.');
}

function bar() {
  const grp = (label, key, opts) => `<div class="group" role="group" aria-label="${label}"><span class="lbl">${label}</span>` +
    opts.map(([v, t]) => `<button type="button" data-k="${key}" data-v="${v}" aria-pressed="${String(state[key]) === String(v)}">${t}</button>`).join('') + '</div>';
  let h = grp('Language', 'lang', [['both', 'Both'], ['ur', '<span class="u" lang="ur">اردو</span>'], ['en', 'English']]);
  if (devices.length > 1) h += grp('Phone', 'device', devices.map(d => [d, { small: 'Small 360', phone: 'Regular 390', large: 'Large 412' }[d] || d]));
  if (scales.length > 1) h += grp('Text', 'scale', scales.map(s => [s, s + '×']));
  h += grp('Show', 'view', [['all', 'All'], ['issues', 'Issues'], ...(DATA.hasBaseline ? [['changed', 'Changed']] : [])]);
  const el = document.getElementById('bar');
  el.innerHTML = h;
  el.querySelectorAll('button').forEach(b => b.onclick = () => {
    const v = b.dataset.v; state[b.dataset.k] = b.dataset.k === 'scale' ? Number(v) : v;
    try { localStorage.setItem('screens-view', JSON.stringify(state)); } catch (e) {}
    bar(); render();
  });
}

function shotHtml(s) {
  const fold = s.height > s.viewport[1] + 1 ? `<div class="fold" style="top:${(s.viewport[1] / s.height * 100).toFixed(2)}%"><span>end of screen</span></div>` : '';
  const tall = (s.viewport[0] ? s.height / s.viewport[0] : 0) > 2.05;
  const tag = errorsOf(s) ? '<span class="tag err">Layout error</span>' : a11yOf(s).length ? `<span class="tag warn">${a11yOf(s).length} finding${a11yOf(s).length > 1 ? 's' : ''}</span>` : changedOf(s) ? `<span class="tag chg">${s.diff === 'new' ? 'New' : 'Changed'}</span>` : '';
  const lang = s.locale === 'ur' ? 'Urdu' : 'English';
  return `<button type="button" class="shot" data-name="${s.name}" aria-label="${esc(s.title)}, ${lang}, open full length"><img src="img/${s.name}.jpg" alt="${esc(s.title)}, ${lang}" loading="lazy">${fold}${tag}${tall ? '<span class="more">Tap to see all</span>' : ''}</button>`;
}

function findsHtml(list) {
  const out = [];
  for (const s of list) {
    const lang = s.locale === 'ur' ? 'Urdu' : 'English';
    for (const e of s.errors) out.push(`<div class="find err"><b>${lang}:</b> ${esc(e)}</div>`);
    for (const c of a11yOf(s)) out.push(`<div class="find warn"><details><summary>${lang}: ${checkName[c.id] || c.id}</summary><pre>${esc(c.reason)}</pre></details></div>`);
    for (const c of acceptedOf(s)) out.push(`<div class="find ok"><details><summary>${lang}: ${checkName[c.id] || c.id} (accepted)</summary>${esc(c.accepted)}<pre>${esc(c.reason)}</pre></details></div>`);
  }
  return out.length ? `<div class="finds">${out.join('')}</div>` : '';
}

function render() {
  const langs = state.lang === 'both' ? ['ur', 'en'] : [state.lang];
  const pool = DATA.shots.filter(s => s.id.startsWith('90_') || (s.device === state.device && s.scale === state.scale));
  const ids = uniq(pool.map(s => s.id));
  const sections = {};
  for (const id of ids) {
    let shots = langs.map(l => pool.find(s => s.id === id && s.locale === l)).filter(Boolean);
    if (!shots.length) shots = pool.filter(s => s.id === id);
    if (state.view === 'issues' && !shots.some(s => errorsOf(s) || a11yOf(s).length)) continue;
    if (state.view === 'changed' && !shots.some(changedOf)) continue;
    (sections[shots[0].section] ||= []).push(shots);
  }
  const main = document.getElementById('main');
  const names = Object.keys(sections);
  if (!names.length) { main.innerHTML = '<p class="empty">Nothing to show with these filters.</p>'; return; }
  main.innerHTML = names.map(sec => `<section><h2>${esc(sec)}</h2><div class="grid ${langs.length === 1 ? 'one' : ''}">` +
    sections[sec].map(shots => { const s = shots[0];
      return `<article class="card"><div class="pair" style="--n:${shots.length}">${shots.map(shotHtml).join('')}</div>` +
        `<h3>${esc(s.title)}</h3><div class="meta">${s.viewport[0]}×${s.viewport[1]} dp · text ${s.scale}×${s.height > s.viewport[1] + 1 ? ` · ${Math.round(s.height)} dp long` : ''}</div>` +
        (s.note ? `<p>${esc(s.note)}</p>` : '') + findsHtml(shots) + '</article>'; }).join('') + '</div></section>').join('');
  main.querySelectorAll('.shot').forEach(b => b.onclick = () => open(b.dataset.name));
}

const lb = document.getElementById('lb'), lbImg = document.getElementById('lb-img'), lbDiff = document.getElementById('lb-diff');
let current = null;
function open(name) {
  current = DATA.shots.find(s => s.name === name);
  lbDiff.hidden = current.diff !== 'changed';
  lbDiff.setAttribute('aria-pressed', 'false');
  lbImg.src = `img/${name}.jpg`;
  lbImg.alt = current.title;
  document.getElementById('lb-cap').textContent = `${current.title} · ${current.locale === 'ur' ? 'Urdu' : 'English'} · ${current.device} · ${current.scale}×`;
  lb.showModal();
}
lbDiff.onclick = () => { const on = lbDiff.getAttribute('aria-pressed') !== 'true'; lbDiff.setAttribute('aria-pressed', String(on)); lbImg.src = `${on ? 'diff' : 'img'}/${current.name}.jpg`; };
document.getElementById('lb-close').onclick = () => lb.close();
lb.addEventListener('click', e => { if (e.target === lb) lb.close(); });

stats(); bar(); render();
</script>
</body>
</html>
''';
