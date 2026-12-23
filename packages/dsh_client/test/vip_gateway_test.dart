// Native VIP-gateway connector: origin/key guards, Ibiyer's client-directory
// filter and endpoint fallback, stock-rc4-only provider profiles, atomic
// settings ops, failure classification, and a loopback mock-gateway connect.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dsh_client/dsh_client.dart';
import 'package:test/test.dart';

import 'support/fake_dsh.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

/// The spike's mock directory (`mock-gateway.mjs`), field for field.
Map<String, Object?> spikeDirectory() => {
  'schema_version': 1,
  'version': 'vip-v1',
  'data': [
    {
      'id': 'claude-sonnet-5-5',
      'enabled': true,
      'supported_endpoint_types': ['anthropic', 'openai'],
    },
    {
      'id': 'gpt-6.3-astra',
      'enabled': true,
      'supported_endpoint_types': ['openai'],
    },
    {
      'id': 'doubao-seedream-5-5',
      'enabled': true,
      'supported_endpoint_types': ['openai'],
    },
    {
      'id': 'claude-partial',
      'enabled': true,
      'supported_endpoint_types': ['openai'],
      'capabilities': {
        'input_modalities': ['text'],
      },
    },
    {
      'id': 'claude-explicit',
      'enabled': true,
      'capabilities': {
        'api': 'anthropic-messages',
        'input_modalities': ['text'],
      },
    },
    {
      'id': 'video-task',
      'enabled': true,
      'supported_endpoint_types': ['openai-video'],
    },
    {
      'id': 'disabled-claude',
      'enabled': false,
      'supported_endpoint_types': ['openai'],
    },
  ],
};

Map<String, Object?> _relayEntry(String id, Map<String, Object?> capabilities) => {
  'id': id,
  'enabled': true,
  'supported_endpoint_types': ['openai'],
  'capabilities': capabilities,
};

/// The real gateway's domestic text models (capabilities from the delivery
/// reports) plus overseas and media entries that must never become the default.
Map<String, Object?> domesticDirectory() => {
  'schema_version': 1,
  'version': 'relay-v1',
  'data': [
    _relayEntry('DeepSeek-V4.1-flash', {
      'api': 'openai-completions',
      'context_window': 1000000,
      'input_modalities': ['text', 'image'],
      'reasoning': {
        'mode': 'effort',
        'format': 'openai',
        'efforts': {'high': 'high', 'max': 'max'},
        'default_effort': 'high',
      },
    }),
    _relayEntry('GLM-5.3-Flash', {
      'api': 'openai-completions',
      'context_window': 1000000,
      'input_modalities': ['text', 'image'],
      'reasoning': {
        'mode': 'effort',
        'format': 'openai',
        'efforts': {'high': 'high', 'low': 'low', 'max': 'max'},
        'default_effort': 'max',
      },
    }),
    _relayEntry('DeepSeek-V4-Pro', {
      'api': 'openai-completions',
      'context_window': 1000000,
      'input_modalities': ['text'],
      'reasoning': {
        'mode': 'effort',
        'format': 'openai',
        'efforts': {'high': 'high', 'max': 'max'},
        'default_effort': 'high',
      },
    }),
    _relayEntry('Kimi-K3.1-Pro', {
      'api': 'openai-completions',
      'context_window': 1048576,
      'input_modalities': ['text', 'image'],
      'reasoning': {
        'mode': 'toggle',
        'format': 'deepseek',
        'efforts': {'high': 'high', 'off': null},
        'default_effort': 'high',
      },
    }),
    {
      'id': 'claude-sonnet-5-5',
      'enabled': true,
      'supported_endpoint_types': ['anthropic', 'openai'],
    },
    {
      'id': 'gpt-6.3-astra',
      'enabled': true,
      'supported_endpoint_types': ['openai'],
    },
    {
      'id': 'doubao-seedream-5-5',
      'enabled': true,
      'supported_endpoint_types': ['openai'],
    },
    {
      'id': 'Seedance-2.0',
      'enabled': true,
      'supported_endpoint_types': ['openai-video'],
    },
  ],
};

VipGatewayException gatewayFailure(void Function() body) {
  try {
    body();
  } on VipGatewayException catch (error) {
    return error;
  }
  fail('expected VipGatewayException');
}

Map<String, Object?> explicitEntry(
  String id, {
  required String api,
  Map<String, Object?> capabilities = const {},
  Map<String, Object?> extra = const {},
}) => {
  'id': id,
  'enabled': true,
  'capabilities': {'api': api, ...capabilities},
  ...extra,
};

Map<String, Object?> directoryOf(List<Object?> data) => {'schema_version': 1, 'version': 'test-v1', 'data': data};

void main() {
  group('origin and key guards', () {
    test('normalizes HTTPS origins and loopback HTTP only', () {
      expect(vipGatewayDefaultOrigin, 'https://api.rongsunai.com');
      expect(normalizeVipGatewayOrigin('https://api.rongsunai.com'), 'https://api.rongsunai.com');
      expect(normalizeVipGatewayOrigin('  https://Api.RongSunAI.com/  '), 'https://api.rongsunai.com');
      expect(normalizeVipGatewayOrigin('https://gateway.example:8443/'), 'https://gateway.example:8443');
      expect(normalizeVipGatewayOrigin('https://gateway.example:443'), 'https://gateway.example');
      expect(normalizeVipGatewayOrigin('http://127.0.0.1:39500'), 'http://127.0.0.1:39500');
      expect(normalizeVipGatewayOrigin('http://localhost:8080/'), 'http://localhost:8080');
      expect(normalizeVipGatewayOrigin('http://[::1]:8080'), 'http://[::1]:8080');
    });

    for (final raw in [
      '',
      '   ',
      'api.rongsunai.com',
      '//api.rongsunai.com',
      'ftp://gateway.example',
      'http://gateway.example',
      'http://localhost.evil.example',
      'http://127.0.0.1.evil.example',
      'https://user:pass@gateway.example',
      'https://user@gateway.example',
      'https://gateway.example/v1',
      'https://gateway.example?key=secret',
      'https://gateway.example#fragment',
      'https://gateway.example:99999',
      'https://gateway.example /',
      'https://gateway.example\\@evil.example',
      'https://gateway.example/\nnext',
    ]) {
      test('rejects unsafe origin: $raw', () {
        final error = gatewayFailure(() => normalizeVipGatewayOrigin(raw));
        expect(error.kind, VipGatewayFailureKind.invalidOrigin);
        expect(error.message, isNot(contains('secret')));
      });
    }

    test('trims a visible-ASCII key and refuses paste debris', () {
      expect(normalizeVipGatewayKey('  sk-mock-123  '), 'sk-mock-123');
      for (final raw in [
        '',
        '   ',
        'sk-mock 123',
        'sk-mock\n123',
        'sk-密钥',
        '"sk-mock"',
        "'sk-mock'",
        '`sk-mock`',
        'API_KEY=sk-mock',
      ]) {
        final error = gatewayFailure(() => normalizeVipGatewayKey(raw));
        expect(error.kind, VipGatewayFailureKind.invalidKey, reason: raw);
        if (raw.trim().length > 3) expect(error.message, isNot(contains(raw.trim())));
      }
    });
  });

  group('directory filter', () {
    test('the spike directory yields only the three declared/fallback chat models', () {
      final directory = parseVipGatewayDirectory(spikeDirectory());
      expect(directory.version, 'vip-v1');
      expect(directory.models.map((m) => m.id), ['claude-sonnet-5-5', 'gpt-6.3-astra', 'claude-explicit']);
      expect(directory.models.map((m) => m.api), [
        ProviderApi.openaiCompletions,
        ProviderApi.openaiCompletions,
        ProviderApi.anthropicMessages,
      ]);
      for (final model in directory.models.take(2)) {
        expect(model.name, model.id);
        expect(model.inputModalities, ['text', 'image']);
        expect(model.reasoningMode, 'effort');
        expect(model.reasoningEfforts, {'low': 'low', 'medium': 'medium', 'high': 'high'});
        expect(model.supportsReasoningEffort, isTrue);
        expect(model.contextWindow, isNull);
        expect(model.maxTokens, isNull);
      }
      final explicit = directory.models.last;
      expect(explicit.name, 'claude-explicit');
      expect(explicit.inputModalities, ['text']);
      expect(explicit.reasoningMode, isNull);
      expect(explicit.reasoningEfforts, isNull);
      expect(explicit.supportsReasoningEffort, isFalse);
    });

    test('endpoint fallback maps openai/openai-response and only claude*/gpt* ids', () {
      final directory = parseVipGatewayDirectory(
        directoryOf([
          {
            'id': 'gpt-plain',
            'enabled': true,
            'supported_endpoint_types': ['openai-response'],
          },
          {
            'id': 'claude_both',
            'enabled': true,
            'supported_endpoint_types': ['anthropic', 'openai-response', 'openai'],
          },
          {
            'id': 'GPT.Upper',
            'enabled': true,
            'supported_endpoint_types': ['openai'],
          },
          {
            'id': 'claude',
            'enabled': true,
            'supported_endpoint_types': ['openai'],
          },
          {
            'id': 'claude-response',
            'enabled': true,
            'supported_endpoint_types': ['openai-response'],
          },
          {
            'id': 'claude-plus',
            'enabled': true,
            'supported_endpoint_types': ['anthropic'],
          },
          {
            'id': 'claude-badtypes',
            'enabled': true,
            'supported_endpoint_types': ['openai', 5],
          },
          {'id': 'claude-missing', 'enabled': true},
          {
            'id': 'claude-nullcaps',
            'enabled': true,
            'capabilities': null,
            'supported_endpoint_types': ['openai'],
          },
          {
            'id': 'claude-partial',
            'enabled': true,
            'capabilities': {
              'input_modalities': ['text'],
            },
            'supported_endpoint_types': ['openai'],
          },
          {
            'id': 'custom-declared',
            'enabled': true,
            'capabilities': {'api': 'openai-responses'},
          },
          {
            'id': 'declared-unsupported',
            'enabled': true,
            'capabilities': {'api': 'google-generative-ai'},
          },
          {
            'id': 'gemini-3',
            'enabled': true,
            'supported_endpoint_types': ['openai'],
          },
          {
            'id': 'video',
            'enabled': true,
            'supported_endpoint_types': ['openai-video'],
          },
          {
            'id': 'disabled',
            'enabled': false,
            'supported_endpoint_types': ['openai'],
          },
        ]),
      );
      expect(directory.models.map((m) => (m.id, m.api)), [
        ('gpt-plain', ProviderApi.openaiResponses),
        ('claude_both', ProviderApi.openaiCompletions),
        ('GPT.Upper', ProviderApi.openaiCompletions),
        ('claude', ProviderApi.openaiCompletions),
        ('claude-response', ProviderApi.openaiResponses),
        ('claude-nullcaps', ProviderApi.openaiCompletions),
        ('custom-declared', ProviderApi.openaiResponses),
      ]);
      // Fallback models get the fixed multimodal + reasoning defaults; the
      // explicitly declared responses model gets neither guessed.
      for (final model in directory.models.where((m) => m.id != 'custom-declared')) {
        expect(model.inputModalities, ['text', 'image'], reason: model.id);
        expect(model.reasoningEfforts, {'low': 'low', 'medium': 'medium', 'high': 'high'}, reason: model.id);
        expect(model.reasoningMode, 'effort', reason: model.id);
      }
      final declared = directory.models.last;
      expect(declared.inputModalities, ['text']);
      expect(declared.reasoningEfforts, isNull);
      expect(declared.reasoningMode, isNull);
    });

    test('a declared protocol wins over endpoint aliases, and only declared entry fields are kept', () {
      final directory = parseVipGatewayDirectory(
        directoryOf([
          {
            'id': 'claude-alias',
            'enabled': true,
            'name': 'Alias Model',
            'supported_endpoint_types': ['openai'],
            'capabilities': {
              'api': 'openai-responses',
              'input_modalities': ['image', 'text', 'audio', 'text'],
            },
            'context_window': 131072,
            'max_tokens': 16384,
          },
          {
            'id': 'caps-window',
            'enabled': true,
            'capabilities': {'api': 'openai-completions', 'context_window': 65536, 'max_tokens': 4096},
          },
          {
            'id': 'bad-window',
            'enabled': true,
            'capabilities': {'api': 'openai-completions'},
            'context_window': -1,
            'max_tokens': 'many',
          },
        ]),
      );
      final alias = directory.models.first;
      expect(alias.api, ProviderApi.openaiResponses);
      expect(alias.name, 'Alias Model');
      expect(alias.inputModalities, ['image', 'text']);
      expect(alias.contextWindow, 131072);
      expect(alias.maxTokens, 16384);
      final capsWindow = directory.models[1];
      expect(capsWindow.name, 'caps-window', reason: 'a missing or empty name falls back to the id');
      expect(capsWindow.inputModalities, ['text']);
      expect(capsWindow.contextWindow, 65536);
      expect(capsWindow.maxTokens, 4096);
      final badWindow = directory.models.last;
      expect(badWindow.contextWindow, isNull);
      expect(badWindow.maxTokens, isNull);
    });
  });

  group('reasoning metadata', () {
    test('preserves declared levels and stock-compatible compat', () {
      final directory = parseVipGatewayDirectory(
        directoryOf([
          explicitEntry(
            'chat-effort',
            api: 'openai-completions',
            capabilities: {
              'reasoning': {
                'mode': 'effort',
                'format': 'openai',
                'efforts': {'off': null, 'low': 'low', 'medium': 'medium', 'high': 'high', 'max': 'max'},
                'default_effort': 'high',
              },
            },
          ),
          explicitEntry(
            'chat-custom-wire',
            api: 'openai-completions',
            capabilities: {
              'reasoning': {
                'mode': 'effort',
                'efforts': {'high': 'xhigh'},
                'default_effort': 'high',
              },
            },
          ),
          explicitEntry(
            'responses-effort',
            api: 'openai-responses',
            capabilities: {
              'reasoning': {
                'mode': 'effort',
                'format': 'openai',
                'efforts': {'low': 'low', 'high': 'high'},
                'default_effort': 'high',
              },
            },
          ),
          explicitEntry(
            'chat-toggle',
            api: 'openai-completions',
            capabilities: {
              'reasoning': {
                'mode': 'toggle',
                'format': 'deepseek',
                'efforts': {'off': null, 'high': 'high'},
                'default_effort': 'off',
              },
            },
          ),
          explicitEntry(
            'messages-effort',
            api: 'anthropic-messages',
            capabilities: {
              'reasoning': {
                'mode': 'effort',
                'format': 'openai',
                'efforts': {'low': 'low', 'high': 'high'},
                'default_effort': 'high',
              },
            },
          ),
          explicitEntry(
            'reasoning-none',
            api: 'openai-completions',
            capabilities: {
              'reasoning': {'mode': 'none'},
            },
          ),
          explicitEntry(
            'unknown-levels-only',
            api: 'openai-completions',
            capabilities: {
              'reasoning': {
                'mode': 'effort',
                'efforts': {'imaginary': 'x', 'off': null},
                'default_effort': 'off',
              },
            },
          ),
          explicitEntry(
            'invalid-reasoning',
            api: 'openai-completions',
            capabilities: {
              'reasoning': {
                'mode': 'effort',
                'efforts': {'high': 'high'},
              },
            },
          ),
        ]),
      );
      final profiles = buildVipGatewayProviders(origin: 'https://gateway.example', models: directory.models);
      List<Map<String, Object?>> modelsOf(String route) =>
          (profiles[route]!['models']! as List).cast<Map<String, Object?>>();
      final chat = {for (final m in modelsOf('ibiyer-gateway')) m['id'] as String: m};
      final responses = modelsOf('ibiyer-gateway-responses').single;
      final messages = modelsOf('ibiyer-gateway-messages').single;

      expect(chat['chat-effort']!['reasoningEfforts'], {
        'off': null,
        'low': 'low',
        'medium': 'medium',
        'high': 'high',
        'max': 'max',
      });
      expect(chat['chat-effort']!['compat'], {'supportsReasoningEffort': true});
      expect(chat['chat-custom-wire']!['reasoningEfforts'], {'high': 'xhigh'});
      expect(chat['chat-custom-wire']!['compat'], {'supportsReasoningEffort': true});
      expect(chat['chat-toggle']!['reasoningEfforts'], {'off': null, 'high': 'high'});
      expect(chat['chat-toggle']!.containsKey('compat'), isFalse, reason: 'toggle is not an effort declaration');
      expect(responses['reasoningEfforts'], {'low': 'low', 'high': 'high'});
      expect(responses.containsKey('compat'), isFalse, reason: 'compat is only written for openai-completions');
      expect(messages['reasoningEfforts'], {'low': 'low', 'high': 'high'});
      expect(messages.containsKey('compat'), isFalse);

      for (final id in ['reasoning-none', 'unknown-levels-only', 'invalid-reasoning']) {
        expect(chat[id]!.containsKey('reasoningEfforts'), isFalse, reason: id);
        expect(chat[id]!.containsKey('compat'), isFalse, reason: id);
        expect(chat[id]!['input'], ['text'], reason: id);
      }
    });

    test('an endpoint-only fallback declares low/medium/high effort with high default', () {
      final directory = parseVipGatewayDirectory(
        directoryOf([
          {
            'id': 'gpt-fallback',
            'enabled': true,
            'supported_endpoint_types': ['openai'],
          },
        ]),
      );
      final model = directory.models.single;
      expect(model.reasoningMode, 'effort');
      expect(model.reasoningEfforts, {'low': 'low', 'medium': 'medium', 'high': 'high'});
      final profile = buildVipGatewayProviders(origin: 'https://gateway.example', models: directory.models);
      final built = (profile['ibiyer-gateway']!['models']! as List).single as Map<String, Object?>;
      expect(built['reasoningEfforts'], {'low': 'low', 'medium': 'medium', 'high': 'high'});
      expect(built['compat'], {'supportsReasoningEffort': true});
      expect(built['input'], ['text', 'image']);
      expect(built.containsKey('defaultReasoning'), isFalse, reason: 'stock rc4 has no such field');
    });
  });

  group('default model selection', () {
    final models = parseVipGatewayDirectory(domesticDirectory()).models;
    VipGatewayModel of(String id) => models.firstWhere((model) => model.id == id);
    List<VipGatewayModel> without(Set<String> missing) => [
      for (final model in models)
        if (!missing.contains(model.id)) model,
    ];

    test('the relay directory keeps Kimi as a toggle with off/high efforts', () {
      final kimi = of('Kimi-K3.1-Pro');
      expect(kimi.api, ProviderApi.openaiCompletions);
      expect(kimi.reasoningMode, 'toggle');
      expect(kimi.reasoningEfforts, {'off': null, 'high': 'high'});
      expect(kimi.hasReasoningEffort('high'), isTrue);
      expect(kimi.hasReasoningEffort('max'), isFalse);
      expect(of('DeepSeek-V4-Pro').reasoningEfforts, {'high': 'high', 'max': 'max'});
    });

    test('prefers Kimi-K3.1-Pro when the current default is absent, official or from another provider', () {
      for (final (provider, model, effort) in [
        (null, null, null),
        ('deepseek-official', 'deepseek-flash', null),
        ('deepseek-official', 'deepseek-v4-pro', 'high'),
        ('custom-other', 'Kimi-K3.1-Pro', 'high'),
        ('ibiyer-gateway', 'removed-model', null),
      ]) {
        final picked = pickVipGatewayDefaultModel(
          models: models,
          currentProvider: provider,
          currentModel: model,
          currentReasoningEffort: effort,
        );
        expect(picked?.id, 'Kimi-K3.1-Pro', reason: '$provider/$model/$effort');
      }
    });

    test('falls back through the domestic text models in preference order', () {
      VipGatewayModel? pick(Set<String> missing) => pickVipGatewayDefaultModel(
        models: without(missing),
        currentProvider: 'deepseek-official',
        currentModel: 'deepseek-flash',
      );
      expect(pick({'Kimi-K3.1-Pro'})?.id, 'DeepSeek-V4-Pro');
      expect(pick({'Kimi-K3.1-Pro', 'DeepSeek-V4-Pro'})?.id, 'DeepSeek-V4.1-flash');
      expect(pick({'Kimi-K3.1-Pro', 'DeepSeek-V4-Pro', 'DeepSeek-V4.1-flash'})?.id, 'GLM-5.3-Flash');
      expect(
        pick({'Kimi-K3.1-Pro', 'DeepSeek-V4-Pro', 'DeepSeek-V4.1-flash', 'GLM-5.3-Flash'}),
        isNull,
        reason: 'only overseas/media chat models remain',
      );
    });

    test('never auto-selects overseas or media models, even with no current default', () {
      final overseasOnly = [
        for (final model in models)
          if (model.id == 'claude-sonnet-5-5' || model.id == 'gpt-6.3-astra') model,
      ];
      expect(pickVipGatewayDefaultModel(models: overseasOnly, currentProvider: null, currentModel: null), isNull);
      expect(
        pickVipGatewayDefaultModel(
          models: [of('claude-sonnet-5-5'), of('gpt-6.3-astra')],
          currentProvider: 'deepseek-official',
          currentModel: 'deepseek-flash',
        ),
        isNull,
      );
    });

    test('keeps a valid existing gateway chat selection across refresh', () {
      for (final (provider, model, effort) in [
        ('ibiyer-gateway', 'Kimi-K3.1-Pro', 'high'),
        ('ibiyer-gateway', 'Kimi-K3.1-Pro', null),
        ('ibiyer-gateway', 'DeepSeek-V4.1-flash', 'max'),
        ('ibiyer-gateway', 'claude-sonnet-5-5', 'high'),
        ('ibiyer-gateway', 'gpt-6.3-astra', null),
      ]) {
        expect(
          pickVipGatewayDefaultModel(
            models: models,
            currentProvider: provider,
            currentModel: model,
            currentReasoningEffort: effort,
          ),
          isNull,
          reason: '$provider/$model/$effort',
        );
      }
    });

    test('replaces stale gateway selections: wrong protocol route or undeclared effort', () {
      expect(
        pickVipGatewayDefaultModel(
          models: models,
          currentProvider: 'ibiyer-gateway-messages',
          currentModel: 'Kimi-K3.1-Pro',
        )?.id,
        'Kimi-K3.1-Pro',
      );
      expect(
        pickVipGatewayDefaultModel(
          models: models,
          currentProvider: 'ibiyer-gateway',
          currentModel: 'Kimi-K3.1-Pro',
          currentReasoningEffort: 'max',
        )?.id,
        'Kimi-K3.1-Pro',
      );
    });

    test('a domestic candidate outside the openai-completions route is not chosen for ibiyer-gateway', () {
      const responsesKimi = VipGatewayModel(
        id: 'Kimi-K3.1-Pro',
        name: 'Kimi-K3.1-Pro',
        api: ProviderApi.openaiResponses,
        inputModalities: ['text'],
        reasoningMode: 'effort',
        reasoningEfforts: {'high': 'high'},
      );
      expect(
        pickVipGatewayDefaultModel(
          models: [responsesKimi, of('DeepSeek-V4-Pro')],
          currentProvider: null,
          currentModel: null,
        )?.id,
        'DeepSeek-V4-Pro',
      );
      expect(
        pickVipGatewayDefaultModel(
          models: const [responsesKimi],
          currentProvider: 'deepseek-official',
          currentModel: 'deepseek-flash',
        ),
        isNull,
      );
    });

    test('default ops write provider/model, and High only when the model declared it', () {
      expect(vipGatewayDefaultModelOps(of('Kimi-K3.1-Pro')).map((op) => op.toJson()).toList(), [
        {
          'op': 'set',
          'path': ['provider'],
          'value': 'ibiyer-gateway',
        },
        {
          'op': 'set',
          'path': ['model'],
          'value': 'Kimi-K3.1-Pro',
        },
        {
          'op': 'set',
          'path': ['reasoningEffort'],
          'value': 'high',
        },
      ]);
      expect(vipGatewayDefaultModelOps(of('DeepSeek-V4-Pro')).last.toJson(), {
        'op': 'set',
        'path': ['reasoningEffort'],
        'value': 'high',
      });
      const noHigh = VipGatewayModel(
        id: 'some-domestic',
        name: 'some-domestic',
        api: ProviderApi.openaiCompletions,
        inputModalities: ['text'],
        reasoningEfforts: {'low': 'low'},
      );
      expect(vipGatewayDefaultModelOps(noHigh).map((op) => op.toJson()).toList(), [
        {
          'op': 'set',
          'path': ['provider'],
          'value': 'ibiyer-gateway',
        },
        {
          'op': 'set',
          'path': ['model'],
          'value': 'some-domestic',
        },
        {
          'op': 'unset',
          'path': ['reasoningEffort'],
        },
      ]);
      const noReasoning = VipGatewayModel(
        id: 'plain-domestic',
        name: 'plain-domestic',
        api: ProviderApi.openaiCompletions,
        inputModalities: ['text'],
      );
      expect(vipGatewayDefaultModelOps(noReasoning).last.toJson(), {
        'op': 'unset',
        'path': ['reasoningEffort'],
      });
      expect(
        [for (final op in vipGatewayDefaultModelOps(noHigh)) ...op.path],
        isNot(contains('rememberLastSelection')),
        reason: 'the fixed/remember mode stays untouched',
      );
    });
  });

  group('provider profiles and settings ops', () {
    test('builds only non-empty protocol groups with stock-only fields and route base URLs', () {
      final directory = parseVipGatewayDirectory(
        directoryOf([
          explicitEntry(
            'chat-model',
            api: 'openai-completions',
            capabilities: {
              'input_modalities': ['text', 'image'],
              'context_window': 1000,
              'max_tokens': 100,
              'reasoning': {
                'mode': 'effort',
                'format': 'openai',
                'efforts': {'low': 'low', 'high': 'high'},
                'default_effort': 'high',
              },
            },
            extra: {'context_window': 128000, 'max_tokens': 8192},
          ),
          explicitEntry(
            'resp-model',
            api: 'openai-responses',
            capabilities: {
              'context_window': 64000,
              'max_tokens': 4096,
              'input_modalities': ['text'],
            },
          ),
          explicitEntry('msg-model', api: 'anthropic-messages', extra: {'max_tokens': 0}),
          {
            'id': 'doubao-seedream-5-5',
            'enabled': true,
            'supported_endpoint_types': ['openai'],
          },
        ]),
      );
      final profiles = buildVipGatewayProviders(origin: 'https://gateway.example/', models: directory.models);
      expect(profiles.keys, ['ibiyer-gateway', 'ibiyer-gateway-responses', 'ibiyer-gateway-messages']);
      const profileKeys = {'displayName', 'api', 'baseURL', 'apiKeyEnv', 'models'};
      const modelKeys = {'id', 'name', 'contextWindow', 'maxTokens', 'input', 'reasoningEfforts', 'compat'};
      for (final entry in profiles.entries) {
        expect(entry.value.keys.toSet(), profileKeys, reason: entry.key);
        expect(entry.value['displayName'], '榕晟 AI (rongsunai)');
        expect(entry.value['apiKeyEnv'], 'IBIYER_GATEWAY_API_KEY');
        for (final model in entry.value['models']! as List) {
          expect((model as Map).keys.toSet().difference(modelKeys), isEmpty, reason: entry.key);
        }
      }
      expect(profiles['ibiyer-gateway']!['api'], 'openai-completions');
      expect(profiles['ibiyer-gateway']!['baseURL'], 'https://gateway.example/v1');
      expect(profiles['ibiyer-gateway-responses']!['api'], 'openai-responses');
      expect(profiles['ibiyer-gateway-responses']!['baseURL'], 'https://gateway.example/v1');
      expect(profiles['ibiyer-gateway-messages']!['api'], 'anthropic-messages');
      expect(profiles['ibiyer-gateway-messages']!['baseURL'], 'https://gateway.example');

      final chat = (profiles['ibiyer-gateway']!['models']! as List).single as Map<String, Object?>;
      expect(chat, {
        'id': 'chat-model',
        'name': 'chat-model',
        'contextWindow': 128000,
        'maxTokens': 8192,
        'input': ['text', 'image'],
        'reasoningEfforts': {'low': 'low', 'high': 'high'},
        'compat': {'supportsReasoningEffort': true},
      });
      final resp = (profiles['ibiyer-gateway-responses']!['models']! as List).single as Map<String, Object?>;
      expect(resp, {
        'id': 'resp-model',
        'name': 'resp-model',
        'contextWindow': 64000,
        'maxTokens': 4096,
        'input': ['text'],
      });
      final msg = (profiles['ibiyer-gateway-messages']!['models']! as List).single as Map<String, Object?>;
      expect(msg, {
        'id': 'msg-model',
        'name': 'msg-model',
        'input': ['text'],
      });

      final encoded = jsonEncode(profiles);
      for (final forbidden in [
        'modelDirectoryURL',
        'modelDirectoryVersion',
        'recommended',
        'supportsTools',
        'defaultReasoning',
        'reasoningToggle',
        'thinkingFormat',
        'apiKey"',
      ]) {
        expect(encoded.contains(forbidden), isFalse, reason: forbidden);
      }
    });

    test('empty protocol groups are omitted, so no unnecessary route is written', () {
      final directory = parseVipGatewayDirectory(directoryOf([explicitEntry('msg-only', api: 'anthropic-messages')]));
      final profiles = buildVipGatewayProviders(origin: 'https://gateway.example', models: directory.models);
      expect(profiles.keys, ['ibiyer-gateway-messages']);
    });

    test('ops set non-empty groups, unset emptied previously-owned routes, and ignore other providers', () {
      final profiles = {
        'ibiyer-gateway': {
          'displayName': 'x',
          'models': [1, 2],
        },
        'ibiyer-gateway-messages': {
          'displayName': 'x',
          'models': [3],
        },
      };
      final ops = vipGatewaySettingsOps(
        providers: profiles,
        existingRoutes: ['custom-mine', 'ibiyer-gateway', 'ibiyer-gateway-responses', 'ibiyer-gateway-messages'],
      );
      expect(ops.map((op) => op.toJson()).toList(), [
        {
          'op': 'set',
          'path': ['providers', 'ibiyer-gateway'],
          'value': profiles['ibiyer-gateway'],
        },
        {
          'op': 'unset',
          'path': ['providers', 'ibiyer-gateway-responses'],
        },
        {
          'op': 'set',
          'path': ['providers', 'ibiyer-gateway-messages'],
          'value': profiles['ibiyer-gateway-messages'],
        },
      ]);
      expect(jsonEncode(ops.map((op) => op.toJson()).toList()), isNot(contains('custom-mine')));

      final first = vipGatewaySettingsOps(providers: profiles, existingRoutes: const ['custom-mine']);
      expect(first.map((op) => op.op), ['set', 'set'], reason: 'no unset for routes this engine never had');
      final cleared = vipGatewaySettingsOps(
        providers: const {},
        existingRoutes: const ['ibiyer-gateway', 'ibiyer-gateway-responses', 'custom-mine'],
      );
      expect(cleared.map((op) => op.toJson()).toList(), [
        {
          'op': 'unset',
          'path': ['providers', 'ibiyer-gateway'],
        },
        {
          'op': 'unset',
          'path': ['providers', 'ibiyer-gateway-responses'],
        },
      ]);
    });
  });

  group('invalid directories', () {
    final cases = <String, Object?>{
      'not a map': ['nope'],
      'null': null,
      'missing schema_version': {'version': 'v1', 'data': []},
      'schema_version 2': {'schema_version': 2, 'version': 'v1', 'data': []},
      'schema_version string': {'schema_version': '1', 'version': 'v1', 'data': []},
      'schema_version double': {'schema_version': 1.0, 'version': 'v1', 'data': []},
      'missing version': {'schema_version': 1, 'data': []},
      'empty version': {'schema_version': 1, 'version': '', 'data': []},
      'non-string version': {'schema_version': 1, 'version': 3, 'data': []},
      'missing data': {'schema_version': 1, 'version': 'v1'},
      'data not a list': {'schema_version': 1, 'version': 'v1', 'data': {}},
      'null entry': directoryOf([null]),
      'entry is a string': directoryOf(['model']),
      'missing id': directoryOf([
        {'enabled': true},
      ]),
      'empty id': directoryOf([
        {'id': '', 'enabled': true},
      ]),
      'missing enabled': directoryOf([
        {'id': 'm'},
      ]),
      'non-boolean enabled': directoryOf([
        {'id': 'm', 'enabled': 'true'},
      ]),
      'duplicate ids incl. disabled': directoryOf([
        {
          'id': 'm',
          'enabled': true,
          'capabilities': {'api': 'openai-completions'},
        },
        {'id': 'm', 'enabled': false},
      ]),
      'disabled entry missing id': directoryOf([
        {'id': 'ok', 'enabled': false},
        {'enabled': false},
      ]),
    };
    cases.forEach((name, body) {
      test('rejects $name', () {
        final error = gatewayFailure(() => parseVipGatewayDirectory(body));
        expect(error.kind, VipGatewayFailureKind.invalidDirectory, reason: name);
        expect(error.message, isNot(contains('mock-key')));
      });
    });
    test('an empty data array is a valid (but empty) directory', () {
      expect(parseVipGatewayDirectory(directoryOf(const [])).models, isEmpty);
    });
  });

  group('HTTP failure classification', () {
    for (final (status, code, kind) in [
      (401, null, VipGatewayFailureKind.unauthorized),
      (401, 'invalid_api_key', VipGatewayFailureKind.unauthorized),
      (401, 'api_key_expired', VipGatewayFailureKind.keyExpired),
      (401, 'session_revoked', VipGatewayFailureKind.keyRevoked),
      (401, 'api_key_disabled', VipGatewayFailureKind.keyRevoked),
      (402, 'insufficient_quota', VipGatewayFailureKind.quota),
      (403, 'access_denied', VipGatewayFailureKind.forbidden),
      (429, 'rate_limit', VipGatewayFailureKind.rateLimited),
      (500, null, VipGatewayFailureKind.unavailable),
      (503, 'catalog_unavailable', VipGatewayFailureKind.unavailable),
      (302, null, VipGatewayFailureKind.redirect),
      (418, null, VipGatewayFailureKind.unavailable),
    ]) {
      test('HTTP $status ($code) kind=${kind.name}', () {
        final body = jsonEncode({
          if (code != null) 'error': {'code': code, 'message': 'server says mock-key leaked'},
        });
        final error = vipGatewayDirectoryHttpFailure(status, body);
        expect(error.kind, kind);
        expect(error.statusCode, status);
        expect(error.message, isNot(contains('mock-key')));
        expect(error.message, isNot(contains('server says')));
      });
    }
  });

  group('fetch transport boundary', () {
    test('requests exactly {origin}/v1/client/models with the trimmed key and no network for invalid input', () async {
      final transport = _FakeTransport(VipGatewayReply(200, jsonEncode(spikeDirectory())));
      final directory = await fetchVipGatewayDirectory(
        origin: 'https://gateway.example/',
        apiKey: '  sk-test  ',
        transport: transport,
      );
      expect(directory.models, hasLength(3));
      expect(transport.calls, hasLength(1));
      expect(transport.calls.single.url.toString(), 'https://gateway.example/v1/client/models');
      expect(transport.calls.single.apiKey, 'sk-test');

      await expectLater(
        fetchVipGatewayDirectory(origin: 'http://gateway.example', apiKey: 'sk-test', transport: transport),
        throwsA(isA<VipGatewayException>().having((e) => e.kind, 'kind', VipGatewayFailureKind.invalidOrigin)),
      );
      await expectLater(
        fetchVipGatewayDirectory(origin: 'https://gateway.example', apiKey: '   ', transport: transport),
        throwsA(isA<VipGatewayException>().having((e) => e.kind, 'kind', VipGatewayFailureKind.invalidKey)),
      );
      expect(transport.calls, hasLength(1), reason: 'guards run before the transport is touched');
    });

    test('transport diagnostics never reach the error text', () async {
      final secret = 'sk-secret-in-transport';
      final transport = _FakeTransport(
        const VipGatewayReply(200, '{}'),
        error: const SocketException('socket exploded sk-secret-in-transport'),
      );
      await expectLater(
        fetchVipGatewayDirectory(origin: 'https://gateway.example', apiKey: secret, transport: transport),
        throwsA(
          isA<VipGatewayException>()
              .having((e) => e.kind, 'kind', VipGatewayFailureKind.network)
              .having((e) => e.message, 'message', isNot(contains(secret)))
              .having((e) => e.message, 'message', isNot(contains('exploded'))),
        ),
      );
      final timeout = _FakeTransport(const VipGatewayReply(200, '{}'), error: TimeoutException('slow sk-secret'));
      await expectLater(
        fetchVipGatewayDirectory(origin: 'https://gateway.example', apiKey: secret, transport: timeout),
        throwsA(
          isA<VipGatewayException>()
              .having((e) => e.kind, 'kind', VipGatewayFailureKind.network)
              .having((e) => e.message, 'message', contains('超时')),
        ),
      );
    });

    test('malformed JSON and wrong schema are distinct failures and keep the key out', () async {
      final secret = 'mock-key-xyz';
      await expectLater(
        fetchVipGatewayDirectory(
          origin: 'https://gateway.example',
          apiKey: secret,
          transport: _FakeTransport(const VipGatewayReply(200, '<html>nope</html>')),
        ),
        throwsA(
          isA<VipGatewayException>()
              .having((e) => e.kind, 'kind', VipGatewayFailureKind.invalidResponse)
              .having((e) => e.message, 'message', isNot(contains(secret))),
        ),
      );
      await expectLater(
        fetchVipGatewayDirectory(
          origin: 'https://gateway.example',
          apiKey: secret,
          transport: _FakeTransport(const VipGatewayReply(200, '{"schema_version":2}')),
        ),
        throwsA(isA<VipGatewayException>().having((e) => e.kind, 'kind', VipGatewayFailureKind.invalidDirectory)),
      );
    });
  });

  group('connect against a loopback mock gateway and fake engine', () {
    late FakeDsh host;
    late _MockGateway gateway;
    late DshClient client;
    late Map<String, Object?> providers;
    late Map<String, Object?> defaultSettings;
    late bool includeDefaultNamespace;
    late List<Map<String, Object?>> mutations;

    Map<String, Object?> piAiView() => {
      'ns': 'llm-pi-ai',
      'autoGenerate': true,
      'applies': 'live',
      'secrets': <Object?>[],
      'schema': <String, Object?>{},
      'revision': 7,
      'value': {'providers': providers},
      'user': {
        'providers': {
          for (final entry in providers.entries) entry.key: {'displayName': 'user'},
        },
      },
      'base': <String, Object?>{},
    };

    Map<String, Object?> defaultView() => {
      'ns': vipGatewayDefaultModelNs,
      'autoGenerate': true,
      'applies': 'live',
      'secrets': <Object?>[],
      'schema': <String, Object?>{},
      'revision': 3,
      'value': defaultSettings,
      'user': defaultSettings,
      'base': {'provider': 'deepseek-official', 'model': 'deepseek-flash'},
    };

    setUp(() async {
      host = await FakeDsh.start();
      gateway = await _MockGateway.start(directory: spikeDirectory());
      includeDefaultNamespace = true;
      defaultSettings = {'provider': 'deepseek-official', 'model': 'deepseek-flash'};
      mutations = [];
      providers = {
        'legacy-user': {
          'displayName': 'Legacy',
          'api': 'openai-completions',
          'baseURL': 'https://legacy.example/v1',
          'apiKeyEnv': 'LEGACY_KEY',
          'models': [
            {'id': 'legacy-model'},
          ],
        },
        'ibiyer-gateway-responses': {
          'displayName': 'Stale',
          'api': 'openai-responses',
          'baseURL': 'https://stale.example/v1',
          'models': [
            {'id': 'stale-model'},
          ],
        },
      };
      host.handlers['settings/describe'] = (_) => {
        'ok': true,
        'value': {
          'writable': true,
          'namespaces': [piAiView(), if (includeDefaultNamespace) defaultView()],
        },
      };
      host.handlers['settings/mutate'] = (args) {
        mutations.add(args);
        if (args['ns'] == vipGatewayDefaultModelNs) {
          final next = {...defaultSettings};
          for (final op in (args['ops'] as List).cast<Map<String, Object?>>()) {
            final key = (op['path'] as List).single as String;
            if (op['op'] == 'set') {
              next[key] = op['value'];
            } else {
              next.remove(key);
            }
          }
          defaultSettings = next;
          return {'ok': true, 'value': defaultView()};
        }
        final ops = (args['ops'] as List).cast<Map<String, Object?>>();
        final next = {...providers};
        for (final op in ops) {
          final route = (op['path'] as List)[1] as String;
          if (op['op'] == 'set') {
            next[route] = op['value']! as Map<String, Object?>;
          } else {
            next.remove(route);
          }
        }
        providers = next;
        return {'ok': true, 'value': piAiView()};
      };
      host.handlers['credentials/set'] = (_) => {'ok': true, 'value': null};
      host.handlers['credentials/describe'] = (_) => {
        'ok': true,
        'value': {
          'IBIYER_GATEWAY_API_KEY': {'configured': true, 'writable': true, 'source': 'file'},
        },
      };
      host.handlers['llm/listProviders'] = (_) => {
        'ok': true,
        'value': [
          for (final id in [
            'deepseek-official',
            'ibiyer-gateway',
            'ibiyer-gateway-responses',
            'ibiyer-gateway-messages',
            'legacy-user',
          ])
            {'id': id, 'name': id},
        ],
      };
    });

    tearDown(() async {
      await gateway.close();
      await host.close();
    });

    Future<DshClient> connectClient() async {
      final connected = await DshClient.connect(baseUri: host.baseUri, token: FakeDsh.token, muxOptions: fastMux);
      addTearDown(connected.close);
      return connected;
    }

    test('fetch -> filter -> settings/mutate -> credentials/set -> listProviders/describe', () async {
      client = await connectClient();
      final result = await VipGatewayConnector(client).connect(origin: gateway.uri, apiKey: 'mock-key');

      // Phone-side HTTP request carries the Bearer key and nothing else secret.
      expect(gateway.requests, hasLength(1));
      expect(gateway.requests.single.method, 'GET');
      expect(gateway.requests.single.path, '/v1/client/models');
      expect(gateway.requests.single.authorization, 'Bearer mock-key');
      expect(gateway.requests.single.accept, 'application/json');

      expect(result.origin, gateway.uri);
      expect(result.directoryVersion, 'vip-v1');
      expect(result.models.map((m) => m.id), ['claude-sonnet-5-5', 'gpt-6.3-astra', 'claude-explicit']);
      expect(result.providers.keys, ['ibiyer-gateway', 'ibiyer-gateway-messages']);
      expect(result.modelCount('ibiyer-gateway'), 2);
      expect(result.modelCount('ibiyer-gateway-responses'), 0);
      expect(result.modelCount('ibiyer-gateway-messages'), 1);
      expect(result.registeredProviders, containsAll(['ibiyer-gateway', 'ibiyer-gateway-messages']));
      expect(result.credentialConfigured, isTrue);
      expect(
        result.defaultOutcome,
        VipGatewayDefaultOutcome.kept,
        reason: 'the spike directory has no domestic text model to pick',
      );
      expect(result.defaultModel, isNull);

      final methods = [for (final call in host.rpcCalls) call['method']];
      expect(methods, [
        'settings/describe',
        'settings/mutate',
        'credentials/set',
        'llm/listProviders',
        'credentials/describe',
        'settings/describe',
      ]);
      Map<String, Object?> argsOf(String method) =>
          ((host.rpcCalls.firstWhere((call) => call['method'] == method)['payload'] as Map)['args'] as Map)
              .cast<String, Object?>();

      final mutate = argsOf('settings/mutate');
      expect(mutate['ns'], 'llm-pi-ai');
      expect(mutate.containsKey('expectedRevision'), isFalse);
      final ops = (mutate['ops'] as List).cast<Map<String, Object?>>();
      expect(ops.map((op) => [op['op'], ...(op['path'] as List)]).toList(), [
        ['set', 'providers', 'ibiyer-gateway'],
        ['unset', 'providers', 'ibiyer-gateway-responses'],
        ['set', 'providers', 'ibiyer-gateway-messages'],
      ]);
      expect(ops.first['value'], {
        'displayName': '榕晟 AI (rongsunai)',
        'api': 'openai-completions',
        'baseURL': '${gateway.uri}/v1',
        'apiKeyEnv': 'IBIYER_GATEWAY_API_KEY',
        'models': [
          {
            'id': 'claude-sonnet-5-5',
            'name': 'claude-sonnet-5-5',
            'input': ['text', 'image'],
            'reasoningEfforts': {'low': 'low', 'medium': 'medium', 'high': 'high'},
            'compat': {'supportsReasoningEffort': true},
          },
          {
            'id': 'gpt-6.3-astra',
            'name': 'gpt-6.3-astra',
            'input': ['text', 'image'],
            'reasoningEfforts': {'low': 'low', 'medium': 'medium', 'high': 'high'},
            'compat': {'supportsReasoningEffort': true},
          },
        ],
      });
      expect(ops.last['value'], {
        'displayName': '榕晟 AI (rongsunai)',
        'api': 'anthropic-messages',
        'baseURL': gateway.uri,
        'apiKeyEnv': 'IBIYER_GATEWAY_API_KEY',
        'models': [
          {
            'id': 'claude-explicit',
            'name': 'claude-explicit',
            'input': ['text'],
          },
        ],
      });

      // No model, directory name or extra field leaks into the provider write.
      final written = jsonEncode(mutate);
      for (final forbidden in [
        'claude-partial',
        'doubao-seedream-5-5',
        'video-task',
        'disabled-claude',
        'modelDirectoryURL',
        'recommended',
        'defaultReasoning',
        'reasoningToggle',
        'mock-key',
      ]) {
        expect(written.contains(forbidden), isFalse, reason: forbidden);
      }

      expect(argsOf('credentials/set'), {'ref': 'IBIYER_GATEWAY_API_KEY', 'value': 'mock-key'});
      expect(
        mutations.where((mutation) => mutation['ns'] == vipGatewayDefaultModelNs),
        isEmpty,
        reason: 'overseas-only directory never touches the global default',
      );
      expect(defaultSettings, {'provider': 'deepseek-official', 'model': 'deepseek-flash'});
      for (final call in host.rpcCalls) {
        if (call['method'] == 'credentials/set') continue;
        expect(jsonEncode(call), isNot(contains('mock-key')), reason: 'only credentials/set may carry the key');
      }
    });

    test('a refused directory probe writes nothing: no settings read, mutate or credential', () async {
      client = await connectClient();
      gateway
        ..statusCode = 401
        ..body = jsonEncode({
          'error': {'code': 'api_key_expired', 'message': 'expired key mock-key'},
        });
      await expectLater(
        VipGatewayConnector(client).connect(origin: gateway.uri, apiKey: 'mock-key'),
        throwsA(
          isA<VipGatewayException>()
              .having((e) => e.kind, 'kind', VipGatewayFailureKind.keyExpired)
              .having((e) => e.message, 'message', isNot(contains('mock-key'))),
        ),
      );
      expect(gateway.requests, hasLength(1));
      expect(host.rpcCalls, isEmpty);
      expect(providers.keys, ['legacy-user', 'ibiyer-gateway-responses']);
    });

    test('a directory with no usable chat models makes no writes', () async {
      client = await connectClient();
      gateway.directory = {
        'schema_version': 1,
        'version': 'empty-v1',
        'data': [
          {
            'id': 'doubao-seedream-5-5',
            'enabled': true,
            'supported_endpoint_types': ['openai'],
          },
          {
            'id': 'claude-partial',
            'enabled': true,
            'capabilities': {
              'input_modalities': ['text'],
            },
          },
        ],
      };
      await expectLater(
        VipGatewayConnector(client).connect(origin: gateway.uri, apiKey: 'mock-key'),
        throwsA(isA<VipGatewayException>().having((e) => e.kind, 'kind', VipGatewayFailureKind.noModels)),
      );
      expect(host.rpcCalls, isEmpty);
    });

    test('a domestic directory installs Kimi-K3.1-Pro High as the global default', () async {
      client = await connectClient();
      gateway.directory = domesticDirectory();
      final result = await VipGatewayConnector(client).connect(origin: gateway.uri, apiKey: 'mock-key');
      expect(result.defaultOutcome, VipGatewayDefaultOutcome.applied);
      expect(result.defaultModel?.id, 'Kimi-K3.1-Pro');
      expect(
        result.models.map((model) => model.id),
        containsAll([
          'Kimi-K3.1-Pro',
          'DeepSeek-V4-Pro',
          'DeepSeek-V4.1-flash',
          'GLM-5.3-Flash',
          'claude-sonnet-5-5',
          'gpt-6.3-astra',
        ]),
      );
      final defaultMutation = mutations.singleWhere((mutation) => mutation['ns'] == vipGatewayDefaultModelNs);
      expect(defaultMutation, {
        'ns': 'agent-default-model',
        'ops': [
          {
            'op': 'set',
            'path': ['provider'],
            'value': 'ibiyer-gateway',
          },
          {
            'op': 'set',
            'path': ['model'],
            'value': 'Kimi-K3.1-Pro',
          },
          {
            'op': 'set',
            'path': ['reasoningEffort'],
            'value': 'high',
          },
        ],
      });
      expect(defaultSettings, {'provider': 'ibiyer-gateway', 'model': 'Kimi-K3.1-Pro', 'reasoningEffort': 'high'});
      expect(jsonEncode(defaultMutation), isNot(contains('mock-key')));

      // Kimi carries its toggle efforts, with no effort-mode compat flag.
      final providerOps = (mutations.firstWhere((mutation) => mutation['ns'] == piAiSettingsNs)['ops'] as List)
          .cast<Map<String, Object?>>();
      final gatewayProfile =
          providerOps.firstWhere((op) => op['op'] == 'set' && (op['path'] as List).last == 'ibiyer-gateway')['value']!
              as Map;
      final kimi = (gatewayProfile['models'] as List).cast<Map<String, Object?>>().firstWhere(
        (model) => model['id'] == 'Kimi-K3.1-Pro',
      );
      expect(kimi['reasoningEfforts'], {'off': null, 'high': 'high'});
      expect(kimi.containsKey('compat'), isFalse);

      expect(
        [for (final call in host.rpcCalls) call['method']],
        [
          'settings/describe',
          'settings/mutate',
          'credentials/set',
          'llm/listProviders',
          'credentials/describe',
          'settings/describe',
          'settings/mutate',
        ],
      );

      // Refreshing the same gateway keeps the now-valid gateway selection.
      mutations.clear();
      final refreshed = await VipGatewayConnector(client).connect(origin: gateway.uri, apiKey: 'mock-key');
      expect(refreshed.defaultOutcome, VipGatewayDefaultOutcome.kept);
      expect(refreshed.defaultModel, isNull);
      expect(mutations.where((mutation) => mutation['ns'] == vipGatewayDefaultModelNs), isEmpty);
      expect(defaultSettings, {'provider': 'ibiyer-gateway', 'model': 'Kimi-K3.1-Pro', 'reasoningEffort': 'high'});
    });

    test('a Kimi-less directory falls back to DeepSeek-V4-Pro High', () async {
      client = await connectClient();
      final directory = domesticDirectory();
      (directory['data']! as List).removeWhere((entry) => (entry as Map)['id'] == 'Kimi-K3.1-Pro');
      gateway.directory = directory;
      final result = await VipGatewayConnector(client).connect(origin: gateway.uri, apiKey: 'mock-key');
      expect(result.defaultOutcome, VipGatewayDefaultOutcome.applied);
      expect(result.defaultModel?.id, 'DeepSeek-V4-Pro');
      expect(defaultSettings, {'provider': 'ibiyer-gateway', 'model': 'DeepSeek-V4-Pro', 'reasoningEffort': 'high'});
    });

    test('refresh keeps an existing valid gateway chat selection instead of Kimi', () async {
      defaultSettings = {'provider': 'ibiyer-gateway', 'model': 'claude-sonnet-5-5', 'reasoningEffort': 'high'};
      client = await connectClient();
      gateway.directory = domesticDirectory();
      final result = await VipGatewayConnector(client).connect(origin: gateway.uri, apiKey: 'mock-key');
      expect(result.defaultOutcome, VipGatewayDefaultOutcome.kept);
      expect(result.defaultModel, isNull);
      expect(mutations.where((mutation) => mutation['ns'] == vipGatewayDefaultModelNs), isEmpty);
      expect(defaultSettings, {'provider': 'ibiyer-gateway', 'model': 'claude-sonnet-5-5', 'reasoningEffort': 'high'});
    });

    test('without the agent-default-model namespace the connect still succeeds', () async {
      includeDefaultNamespace = false;
      client = await connectClient();
      gateway.directory = domesticDirectory();
      final result = await VipGatewayConnector(client).connect(origin: gateway.uri, apiKey: 'mock-key');
      expect(result.credentialConfigured, isTrue);
      expect(result.defaultOutcome, VipGatewayDefaultOutcome.unavailable);
      expect(result.defaultModel, isNull);
      expect(mutations.where((mutation) => mutation['ns'] == vipGatewayDefaultModelNs), isEmpty);
    });
  });

  group('real loopback HTTP behaviour', () {
    test('a redirect is not followed and no Authorization reaches the destination', () async {
      final target = await _MockGateway.start(body: jsonEncode(spikeDirectory()));
      final origin = await _MockGateway.start(
        statusCode: 302,
        body: '',
        headers: {'location': '${target.uri}/v1/client/models'},
      );
      addTearDown(origin.close);
      addTearDown(target.close);
      await expectLater(
        fetchVipGatewayDirectory(origin: origin.uri, apiKey: 'mock-key'),
        throwsA(
          isA<VipGatewayException>()
              .having((e) => e.kind, 'kind', VipGatewayFailureKind.redirect)
              .having((e) => e.statusCode, 'status', 302),
        ),
      );
      expect(origin.requests, hasLength(1));
      expect(target.requests, isEmpty);
    });

    test('oversized directory replies are refused while reading', () async {
      final server = await _MockGateway.start(body: 'x' * (vipGatewayMaxDirectoryBytes + 1));
      addTearDown(server.close);
      await expectLater(
        fetchVipGatewayDirectory(origin: server.uri, apiKey: 'mock-key'),
        throwsA(isA<VipGatewayException>().having((e) => e.kind, 'kind', VipGatewayFailureKind.invalidResponse)),
      );
    });

    test('a closed loopback port is a redacted network failure', () async {
      final probe = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close(force: true);
      await expectLater(
        fetchVipGatewayDirectory(origin: 'http://127.0.0.1:$port', apiKey: 'mock-key'),
        throwsA(
          isA<VipGatewayException>()
              .having((e) => e.kind, 'kind', VipGatewayFailureKind.network)
              .having((e) => e.message, 'message', isNot(contains('mock-key'))),
        ),
      );
    });
  });
}

class _FakeTransport implements VipGatewayTransport {
  _FakeTransport(this.reply, {this.error});

  final VipGatewayReply reply;
  final Object? error;
  final calls = <({Uri url, String apiKey, Duration timeout})>[];

  @override
  Future<VipGatewayReply> fetchClientDirectory({
    required Uri url,
    required String apiKey,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    calls.add((url: url, apiKey: apiKey, timeout: timeout));
    if (error != null) throw error!;
    return reply;
  }
}

/// Loopback stand-in for the VIP gateway directory endpoint.
class _MockGateway {
  _MockGateway._(this._server);

  final HttpServer _server;
  final requests = <({String method, String path, String? authorization, String? accept})>[];
  Object? directory;
  String? body;
  int statusCode = 200;
  Map<String, String> headers = const {};

  String get uri => 'http://127.0.0.1:${_server.port}';

  static Future<_MockGateway> start({
    Object? directory,
    String? body,
    int statusCode = 200,
    Map<String, String> headers = const {},
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final gateway = _MockGateway._(server)
      ..directory = directory
      ..body = body
      ..statusCode = statusCode
      ..headers = headers;
    server.listen(gateway._handle);
    return gateway;
  }

  Future<void> _handle(HttpRequest request) async {
    requests.add((
      method: request.method,
      path: request.uri.path,
      authorization: request.headers.value(HttpHeaders.authorizationHeader),
      accept: request.headers.value(HttpHeaders.acceptHeader),
    ));
    final response = request.response;
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    headers.forEach(response.headers.set);
    final encoded = body ?? jsonEncode(directory);
    response.write(encoded);
    await response.close();
  }

  Future<void> close() => _server.close(force: true);
}
