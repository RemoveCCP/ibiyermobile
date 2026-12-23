// The Ibiyer Harness identity put on the app's embedded DSH Web: the logo
// (the bundled ibiyer-logo.png as a data URI), the sidebar/hero marks and
// name, the page title and the visible DeepSeek Harness copy. The page
// behaviour is run under node against the DOM model in
// test/web/support/brand_harness.mjs (React rerenders, route changes, the
// first-run preview modal, protected inputs); the WebView tests check the
// script reaches only DSH Web pages, under both layouts, with the real asset.

// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/ui/web/web_brand.dart';
import 'package:dsh_app/ui/web/web_view_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../chat/support/harness.dart';
import 'support/fake_webview.dart';

final _url = Uri.parse('http://127.0.0.1:3080/?token=t');
const _brandMarker = 'window.__dshAppBranding=';

late FakeWebViewPlatform _platform;

String? _node() {
  for (final dir in (Platform.environment['PATH'] ?? '').split(':')) {
    if (dir.isNotEmpty && File('$dir/node').existsSync()) return '$dir/node';
  }
  return null;
}

Future<void> _pump(WidgetTester tester, {bool dshWeb = true, bool phoneLayout = true}) async {
  await tester.pumpWidget(testApp(WebViewPage(url: _url, title: '网页', dshWeb: dshWeb, phoneLayout: phoneLayout)));
  for (var i = 0; i < 20 && _platform.controller.loads.isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
  _platform.controller.finish();
  await tester.pump();
}

Future<String?> _brandScript(WidgetTester tester) async {
  for (var i = 0; i < 80; i++) {
    final scripts = _platform.controller.scripts.where((s) => s.startsWith(_brandMarker));
    if (scripts.isNotEmpty) return scripts.last;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump();
  }
  return null;
}

void main() {
  setUp(() => WebViewPlatform.instance = _platform = FakeWebViewPlatform());

  group('WebBrand', () {
    test('the data URI carries the PNG bytes', () {
      const png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
      expect(WebBrand.logoDataUri(png), 'data:image/png;base64,${base64Encode(png)}');
    });

    test('the script config names the brand, title and stock copy to replace', () {
      final script = WebBrand.script(script: '/* page script */', logo: 'data:image/png;base64,AA==');
      expect(script.split('\n').first, startsWith(_brandMarker));
      final config = jsonDecode(
        script.split('\n').first.substring(_brandMarker.length, script.split('\n').first.length - 1),
      ) as Map<String, dynamic>;
      expect(config, {
        'logo': 'data:image/png;base64,AA==',
        'name': 'Ibiyer办公',
        'title': 'Ibiyer办公',
        'from': 'DeepSeek Harness',
      });
      expect(script, endsWith('/* page script */'));
    });

    test('the page script targets the official brand hooks and title', () {
      final js = File(WebBrand.scriptAsset).readAsStringSync();
      for (final hook in ['_brandMark', '_brandName', '_railMark', '_fishHitbox']) {
        expect(js, contains(hook), reason: hook);
      }
      expect(js, contains('document.title'));
      expect(js, isNot(contains('eval(')), reason: 'the page CSP allows no eval');
    });
  });

  group('WebViewPage injects the brand', () {
    testWidgets('with the bundled logo asset, under the phone layout', (tester) async {
      await _pump(tester);
      final script = await _brandScript(tester);
      expect(script, isNotNull, reason: 'the brand bridge was not injected');
      final firstLine = script!.split('\n').first;
      final config = jsonDecode(firstLine.substring(_brandMarker.length, firstLine.length - 1)) as Map<String, dynamic>;
      final png = File(WebBrand.logoAsset).readAsBytesSync();
      expect(png.sublist(0, 8), [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], reason: 'ibiyer-logo.png is a PNG');
      expect(config['logo'], WebBrand.logoDataUri(png));
      expect((config['logo'] as String).length, greaterThan(100000), reason: 'the real logo, not a placeholder');
      expect(config['name'], 'Ibiyer办公');
      expect(config['title'], 'Ibiyer办公');
      expect(config['from'], 'DeepSeek Harness');
      for (final hook in ['_brandMark', '_brandName', '_railMark', '_fishHitbox']) {
        expect(script, contains(hook), reason: hook);
      }
    });

    testWidgets('with the official layout too (phone layout off)', (tester) async {
      await _pump(tester, phoneLayout: false);
      expect(await _brandScript(tester), isNotNull);
    });

    testWidgets('never on a page that is not DSH Web', (tester) async {
      await _pump(tester, dshWeb: false);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      expect(_platform.controller.scripts.where((s) => s.contains('__dshAppBranding')), isEmpty);
    });
  });

  final node = _node();
  test(
    'the page script re-brands rerenders, route changes and the preview modal',
    skip: node == null ? 'node is not installed' : null,
    () async {
      final result = await Process.run(node!, ['test/web/support/brand_harness.mjs', WebBrand.scriptAsset]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final out = jsonDecode(result.stdout as String) as Map<String, dynamic>;

      final phases = <String, String>{
        'initial': 'Ibiyer办公',
        'reinjected': 'Ibiyer办公',
        'rerender': '新对话 — Ibiyer办公',
        'styleReset': '新对话 — Ibiyer办公',
        'navigation': '另一个对话 — Ibiyer办公',
      };

      Map<String, dynamic> host(Map<String, dynamic> snap, String key) => snap[key] as Map<String, dynamic>;
      List<dynamic> others(Map<String, dynamic> h) => h['others'] as List<dynamic>;

      for (final MapEntry(key: phase, value: title) in phases.entries) {
        final snap = out[phase] as Map<String, dynamic>;
        expect(snap['title'], title, reason: phase);
        expect(snap['hosts'], {'brandMarks': 1, 'railMarks': 1, 'brandNames': 1, 'heroes': 1}, reason: phase);

        for (final key in ['brandMark', 'railMark', 'hero']) {
          final h = host(snap, key);
          final ours = h['ours'] as List<dynamic>;
          expect(ours, hasLength(1), reason: '$phase $key: one mark, no duplicates');
          final mark = ours.single as Map<String, dynamic>;
          final size = key == 'hero' ? 34 : 24;
          expect(mark['tag'], 'IMG', reason: '$phase $key');
          expect(mark['kind'], key == 'hero' ? 'hero' : 'mark', reason: '$phase $key');
          expect((mark['src'] as String).startsWith('data:image/png;base64,'), isTrue, reason: '$phase $key');
          expect(mark['width'], size, reason: '$phase $key');
          expect(mark['height'], size, reason: '$phase $key');
          expect(others(h), isNotEmpty, reason: '$phase $key: the stock mark is still mounted (React)');
          for (final other in others(h)) {
            expect((other as Map<String, dynamic>)['display'], 'none', reason: '$phase $key keeps React nodes hidden');
          }
        }

        final name = host(snap, 'brandName');
        final nameNode = (name['ours'] as List<dynamic>).single as Map<String, dynamic>;
        expect(nameNode['tag'], 'SPAN', reason: phase);
        expect(nameNode['text'], 'Ibiyer办公', reason: phase);
        expect(name['visibleText'], 'Ibiyer办公', reason: phase);
        for (final other in others(name)) {
          expect(
            (other as Map<String, dynamic>)['display'],
            'none',
            reason: '$phase brandName keeps React nodes hidden',
          );
        }

        final modal = (snap['modal'] as List<dynamic>).cast<String>();
        expect(modal, hasLength(3), reason: phase);
        for (final paragraph in modal) {
          expect(paragraph, isNot(contains('DeepSeek Harness')), reason: '$phase preview modal');
          expect(paragraph, contains('Ibiyer办公'), reason: '$phase preview modal');
        }
        final protected = snap['protected'] as Map<String, dynamic>;
        expect(protected['textarea'], 'DeepSeek Harness 输入框', reason: phase);
        expect(protected['script'], 'const brand = "DeepSeek Harness";', reason: phase);
        expect(protected['style'], '.x::after { content: "DeepSeek Harness"; }', reason: phase);
        expect(protected['code'], 'DeepSeek Harness in code', reason: phase);
        expect(protected['editable'], 'DeepSeek Harness 可编辑', reason: phase);
        expect(snap['chat'], '普通回复里的 DeepSeek Harness 文本', reason: '$phase chat content is not UI copy to rewrite');
      }

      final initial = out['initial'] as Map<String, dynamic>;
      final reinjected = out['reinjected'] as Map<String, dynamic>;
      expect(reinjected['hosts'], initial['hosts'], reason: 'a second injection adds nothing');
      expect((reinjected['brandName'] as Map<String, dynamic>)['visibleText'], 'Ibiyer办公');
      expect((reinjected['brandMark'] as Map<String, dynamic>)['ours'], hasLength(1));

      final rerender = out['rerender'] as Map<String, dynamic>;
      expect(rerender['extraModal'], ['Ibiyer办公 再次提示']);
      final rerenderModal = (rerender['modal'] as List<dynamic>).cast<String>();
      expect(
        rerenderModal.first,
        'Ibiyer办公 目前的 0.2 版本仍处于预览阶段，还有许多地方需要持续改进和打磨。 Ibiyer办公',
        reason: 'a characterData change in place is rewritten too',
      );
      expect(
        (host(rerender, 'brandName')['others'] as List<dynamic>).every(
          (o) => (o as Map<String, dynamic>)['display'] == 'none',
        ),
        isTrue,
        reason: 'a child appended after the overlay is hidden',
      );

      final navigation = out['navigation'] as Map<String, dynamic>;
      expect(navigation['extraModal'], ['Ibiyer办公 再次提示', '路由之后的 Ibiyer办公 提示']);
      expect(host(navigation, 'brandName')['visibleText'], 'Ibiyer办公');

      // The observer settles after a few batches; a self-feeding replacement
      // (or hiding loop) would have blown the harness's 500-callback guard.
      expect(out['callbacks'], lessThan(50));
    },
  );
}
