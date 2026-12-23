// VIP 网关 native connector UI: the 模型 entry, origin/key form, Connect and
// Refresh, the discovered-model summary, and redacted errors.

import 'dart:async';

import 'package:dsh_app/state/providers_state.dart';
import 'package:dsh_app/state/vip_gateway_state.dart';
import 'package:dsh_app/ui/providers/providers_page.dart';
import 'package:dsh_app/ui/providers/vip_gateway_page.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart' show goldenApp, loadGoldenFonts;
import 'support.dart';

const _gateway = ProviderProfile(
  route: 'ibiyer-gateway',
  displayName: '榕晟 AI (rongsunai)',
  api: 'openai-completions',
  baseUrl: 'https://saved.example/v1',
  apiKeyEnv: 'IBIYER_GATEWAY_API_KEY',
  models: [
    ProviderModelSpec(id: 'claude-sonnet-5-5'),
    ProviderModelSpec(id: 'gpt-6.3-astra'),
  ],
);

const _messages = ProviderProfile(
  route: 'ibiyer-gateway-messages',
  displayName: '榕晟 AI (rongsunai)',
  api: 'anthropic-messages',
  baseUrl: 'https://saved.example',
  apiKeyEnv: 'IBIYER_GATEWAY_API_KEY',
  models: [ProviderModelSpec(id: 'claude-explicit')],
);

const _kimi = VipGatewayModel(
  id: 'Kimi-K3.1-Pro',
  name: 'Kimi-K3.1-Pro',
  api: ProviderApi.openaiCompletions,
  inputModalities: ['text', 'image'],
  reasoningMode: 'toggle',
  reasoningEfforts: {'off': null, 'high': 'high'},
);

VipGatewayConnection _connection({
  VipGatewayModel? defaultModel,
  VipGatewayDefaultOutcome defaultOutcome = VipGatewayDefaultOutcome.kept,
}) => VipGatewayConnection(
  origin: 'https://gateway.example',
  directoryVersion: 'vip-v1',
  models: const [
    VipGatewayModel(
      id: 'claude-sonnet-5-5',
      name: 'claude-sonnet-5-5',
      api: ProviderApi.openaiCompletions,
      inputModalities: ['text', 'image'],
    ),
    VipGatewayModel(
      id: 'gpt-6.3-astra',
      name: 'gpt-6.3-astra',
      api: ProviderApi.openaiCompletions,
      inputModalities: ['text', 'image'],
    ),
    VipGatewayModel(
      id: 'claude-explicit',
      name: 'claude-explicit',
      api: ProviderApi.anthropicMessages,
      inputModalities: ['text'],
    ),
  ],
  providers: const {
    'ibiyer-gateway': {'models': <Object?>[]},
    'ibiyer-gateway-messages': {'models': <Object?>[]},
  },
  registeredProviders: const ['ibiyer-gateway', 'ibiyer-gateway-messages'],
  credentialConfigured: true,
  defaultOutcome: defaultOutcome,
  defaultModel: defaultModel,
);

class FakeVipGatewayConnector extends VipGatewayConnector {
  FakeVipGatewayConnector({this.result, this.error}) : super(DshClient(DshConnection(Uri.parse('http://127.0.0.1:9'))));

  VipGatewayConnection? result;
  Object? error;
  Completer<void>? gate;
  final calls = <({String origin, String apiKey})>[];

  @override
  Future<VipGatewayConnection> connect({
    required String origin,
    required String apiKey,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    calls.add((origin: origin, apiKey: apiKey));
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
    return result!;
  }
}

Future<void> _pump(WidgetTester tester, Widget home, List<Override> overrides) async {
  await tester.runAsync(loadGoldenFonts);
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(390 * 2, 1200 * 2);
  tester.view.padding = const FakeViewPadding(top: 64, bottom: 48);
  tester.view.viewPadding = const FakeViewPadding(top: 64, bottom: 48);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(goldenApp(home: home, brightness: Brightness.light, overrides: overrides));
  await settle(tester);
}

List<Override> _overrides(FakeProviderBackend backend, FakeVipGatewayConnector connector) => [
  ...providerOverrides(backend),
  vipGatewayConnectorProvider.overrideWithValue(connector),
];

String _visibleText(WidgetTester tester) =>
    [for (final text in tester.widgetList<Text>(find.byType(Text))) text.data ?? text.textSpan?.toPlainText() ?? '']
        .join('\n');

void main() {
  group('origin helpers', () {
    test('origin is read back from the engine routes', () {
      CustomProvider custom(String id, String baseUrl) => CustomProvider(id: id, displayName: id, baseUrl: baseUrl);
      expect(vipGatewayOriginOf([custom('ibiyer-gateway', 'https://gateway.example/v1')]), 'https://gateway.example');
      expect(
        vipGatewayOriginOf([custom('ibiyer-gateway-messages', 'https://gateway.example')]),
        'https://gateway.example',
      );
      expect(vipGatewayOriginOf([custom('ibiyer-gateway', 'https://gateway.example/v1/')]), 'https://gateway.example');
      expect(vipGatewayOriginOf([custom('custom-mygw', 'https://other.example/v1')]), isNull);
      expect(vipGatewayOriginOf(const []), isNull);
    });
  });

  group('models page entry', () {
    testWidgets('VIP 网关 card opens the native page', (tester) async {
      await _pump(tester, const ProvidersPage(), providerOverrides(FakeProviderBackend()));
      expect(find.text('VIP 网关'), findsOneWidget);
      expect(find.text('连接榕晟 AI VIP 网关，自动发现可用模型'), findsOneWidget);
      await tester.tap(find.text('榕晟 AI'));
      await settle(tester);
      expect(find.byType(VipGatewayPage), findsOneWidget);
      expect(find.text('连接'), findsOneWidget);
    });

    testWidgets('card reports connected routes or a missing key', (tester) async {
      final backend = FakeProviderBackend(
        profiles: const [_gateway, _messages],
        credentials: const {'IBIYER_GATEWAY_API_KEY': 'stored'},
      );
      await _pump(tester, const ProvidersPage(), providerOverrides(backend));
      expect(find.text('已连接 · 3 个模型'), findsOneWidget);
      expect(find.text('VIP 网关'), findsOneWidget);

      final noKey = FakeProviderBackend(profiles: const [_gateway, _messages]);
      await _pump(tester, const ProvidersPage(), providerOverrides(noKey));
      expect(find.text('缺少 API Key · 3 个模型'), findsOneWidget);
    });
  });

  group('VIP 网关 page', () {
    testWidgets('connect sends origin + key and shows the discovered model count', (tester) async {
      final fake = FakeVipGatewayConnector(result: _connection());
      await _pump(tester, const VipGatewayPage(), _overrides(FakeProviderBackend(), fake));
      final originField = find.byKey(const ValueKey('vip-gateway-origin'));
      final keyField = find.byKey(const ValueKey('vip-gateway-key'));
      expect(tester.widget<TextField>(originField).controller!.text, vipGatewayDefaultOrigin);
      expect(tester.widget<TextField>(keyField).obscureText, isTrue);

      await tester.enterText(originField, 'https://gateway.example/');
      await tester.enterText(keyField, 'sk-ui-secret');
      await tester.tap(find.byKey(const ValueKey('vip-gateway-connect')));
      await settle(tester);

      expect(fake.calls.single, (origin: 'https://gateway.example/', apiKey: 'sk-ui-secret'));
      expect(find.text('已连接 · 发现 3 个模型'), findsOneWidget);
      expect(find.text('claude-sonnet-5-5'), findsOneWidget);
      expect(find.text('gpt-6.3-astra'), findsOneWidget);
      expect(find.text('claude-explicit'), findsOneWidget);
      expect(find.textContaining('目录版本 vip-v1'), findsOneWidget);
      expect(find.text('当前默认模型保持不变'), findsOneWidget);
      expect(tester.widget<TextField>(originField).controller!.text, 'https://gateway.example');
      expect(_visibleText(tester), isNot(contains('sk-ui-secret')));
      expect(tester.widget<TextField>(keyField).obscureText, isTrue);
    });

    testWidgets('shows the Kimi-K3.1-Pro High default installed by the connect', (tester) async {
      final fake = FakeVipGatewayConnector(
        result: _connection(defaultModel: _kimi, defaultOutcome: VipGatewayDefaultOutcome.applied),
      );
      await _pump(tester, const VipGatewayPage(), _overrides(FakeProviderBackend(), fake));
      await tester.enterText(find.byKey(const ValueKey('vip-gateway-origin')), 'https://gateway.example');
      await tester.enterText(find.byKey(const ValueKey('vip-gateway-key')), 'sk-ui-secret');
      await tester.tap(find.byKey(const ValueKey('vip-gateway-connect')));
      await settle(tester);
      expect(find.text('默认模型：Kimi-K3.1-Pro（High）'), findsOneWidget);
      expect(find.text('当前默认模型保持不变'), findsNothing);
      expect(_visibleText(tester), contains('Kimi-K3.1-Pro（High）'));
    });

    testWidgets('busy state disables the action, then the refreshed summary lands', (tester) async {
      final fake = FakeVipGatewayConnector(result: _connection())..gate = Completer<void>();
      await _pump(tester, const VipGatewayPage(), _overrides(FakeProviderBackend(), fake));
      await tester.enterText(find.byKey(const ValueKey('vip-gateway-origin')), 'https://gateway.example');
      await tester.enterText(find.byKey(const ValueKey('vip-gateway-key')), 'sk-ui-secret');
      await tester.tap(find.byKey(const ValueKey('vip-gateway-connect')));
      await tester.pump();
      expect(find.text('正在连接…'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('vip-gateway-connect'))).onPressed, isNull);

      fake.gate!.complete();
      await settle(tester);
      expect(find.text('正在连接…'), findsNothing);
      expect(find.text('已连接 · 发现 3 个模型'), findsOneWidget);
    });

    testWidgets('existing routes prefill the origin and switch the action to 刷新', (tester) async {
      final backend = FakeProviderBackend(
        profiles: const [_gateway],
        credentials: const {'IBIYER_GATEWAY_API_KEY': 'stored'},
      );
      final fake = FakeVipGatewayConnector(result: _connection());
      await _pump(tester, const VipGatewayPage(), _overrides(backend, fake));
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('vip-gateway-origin'))).controller!.text,
        'https://saved.example',
      );
      expect(find.text('刷新'), findsOneWidget);
      expect(find.text('连接'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('vip-gateway-key')), 'sk-ui-secret');
      await tester.tap(find.byKey(const ValueKey('vip-gateway-connect')));
      await settle(tester);
      expect(find.textContaining('已刷新当前引擎'), findsOneWidget);
    });

    testWidgets('a gateway failure shows its user-facing message and no key', (tester) async {
      final fake = FakeVipGatewayConnector(
        error: const VipGatewayException(VipGatewayFailureKind.keyExpired, 'API Key 已过期，请更换后重试', statusCode: 401),
      );
      await _pump(tester, const VipGatewayPage(), _overrides(FakeProviderBackend(), fake));
      await tester.enterText(find.byKey(const ValueKey('vip-gateway-key')), 'sk-ui-secret');
      await tester.tap(find.byKey(const ValueKey('vip-gateway-connect')));
      await settle(tester);
      expect(find.text('API Key 已过期，请更换后重试'), findsOneWidget);
      expect(find.textContaining('已连接 · 发现'), findsNothing);
      expect(_visibleText(tester), isNot(contains('sk-ui-secret')));
    });

    testWidgets('an unexpected failure stays generic and never echoes its raw text', (tester) async {
      final fake = FakeVipGatewayConnector(error: StateError('raw transport text sk-ui-secret'));
      await _pump(tester, const VipGatewayPage(), _overrides(FakeProviderBackend(), fake));
      await tester.enterText(find.byKey(const ValueKey('vip-gateway-key')), 'sk-ui-secret');
      await tester.tap(find.byKey(const ValueKey('vip-gateway-connect')));
      await settle(tester);
      expect(find.text('连接 VIP 网关失败，请稍后重试'), findsOneWidget);
      expect(_visibleText(tester), isNot(contains('raw transport text')));
      expect(_visibleText(tester), isNot(contains('sk-ui-secret')));
    });

    testWidgets('without an engine the primary action is disabled and says why', (tester) async {
      await _pump(tester, const VipGatewayPage(), [
        ...providerOverrides(null),
        vipGatewayConnectorProvider.overrideWithValue(null),
      ]);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('vip-gateway-connect'))).onPressed, isNull);
      expect(find.textContaining('没有连上引擎'), findsOneWidget);
    });
  });
}
