/// Native VIP-gateway connector over the stock DSH engine.
///
/// Ibiyer's own gateway settings rely on a patched `llm-pi-ai`/`dsh-llm` pair
/// that the rc.4 mobile baseline does not ship. This connector keeps the stock
/// engine: it reads the gateway's versioned client directory over the phone's
/// own network, applies the same selection rules the patched adapter uses, and
/// writes ordinary `llm-pi-ai` provider profiles plus one credential
/// reference. The API key never enters provider settings or error text.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'errors.dart';
import 'features_api.dart' show FeaturesApi, SettingsOp, SettingsSection;
import 'json.dart';
import 'providers_api.dart';
import 'session_api.dart';

/// Default gateway origin. Nothing contacts it until the user connects.
const String vipGatewayDefaultOrigin = 'https://api.rongsunai.com';

/// Credential reference shared by the three gateway routes; the key itself
/// only ever travels to `credentials/set`.
const String vipGatewayCredentialRef = 'IBIYER_GATEWAY_API_KEY';

/// Provider name shown in the stock model picker.
const String vipGatewayDisplayName = '榕晟 AI (rongsunai)';

/// Largest client-directory reply accepted (same ceiling as Ibiyer's
/// discovery); a truncated listing is never parsed.
const int vipGatewayMaxDirectoryBytes = 4 * 1024 * 1024;

/// One gateway-owned route. Stock rc4 only knows the raw `llm-pi-ai` provider
/// fields, so profiles carry no `modelDirectoryURL`/`recommended`/
/// `defaultReasoning` here.
typedef VipGatewayRoute = ({String id, ProviderApi api, String path});

/// The routes the gateway owns, in Ibiyer's order. `path` is appended to the
/// normalized origin for the provider's `baseURL`.
const List<VipGatewayRoute> vipGatewayRoutes = [
  (id: vipGatewayDefaultProviderId, api: ProviderApi.openaiCompletions, path: '/v1'),
  (id: 'ibiyer-gateway-responses', api: ProviderApi.openaiResponses, path: '/v1'),
  (id: 'ibiyer-gateway-messages', api: ProviderApi.anthropicMessages, path: ''),
];

/// The OpenAI-compatible route the automatic default always names.
const String vipGatewayDefaultProviderId = 'ibiyer-gateway';

/// Settings namespace (Loader entry id) of `@deepseek-ai/dsh-agent-default-model`.
const String vipGatewayDefaultModelNs = 'agent-default-model';

/// Domestic text chat models the VIP gateway exposes, in the order the
/// automatic default tries them. Ibiyer Harness' own default is Kimi-K3.1-Pro
/// at High effort; the rest are ordered fallbacks when Kimi is absent.
const List<String> vipGatewayDomesticTextModels = [
  'Kimi-K3.1-Pro',
  'DeepSeek-V4-Pro',
  'DeepSeek-V4.1-flash',
  'GLM-5.3-Flash',
];

/// Reasoning effort requested for the automatic default when the chosen
/// model's directory declaration offers it.
const String vipGatewayDefaultReasoningEffort = 'high';

/// Whether [id] is a route this connector manages.
bool isVipGatewayRouteId(String id) => vipGatewayRoutes.any((route) => route.id == id);

/// Why the connector failed; the UI shows [VipGatewayException.message].
enum VipGatewayFailureKind {
  invalidOrigin,
  invalidKey,
  unauthorized,
  keyExpired,
  keyRevoked,
  quota,
  forbidden,
  rateLimited,
  unavailable,
  redirect,
  network,
  invalidResponse,
  invalidDirectory,
  noModels,
  engineUnavailable,
  engineReadOnly,
  settingsFailed,
  credentialFailed,
  verificationFailed,
}

/// A gateway failure already worded for the user. Messages are built only from
/// fixed copy and structured codes, so the API key and raw server/transport
/// diagnostics never reach the UI or logs.
class VipGatewayException implements Exception {
  const VipGatewayException(this.kind, this.message, {this.statusCode});

  final VipGatewayFailureKind kind;
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

const String _invalidOriginMessage =
    '网关地址必须为 HTTPS；仅调试时可使用 http://127.0.0.1、http://localhost 或 http://[::1]，且不能包含路径、查询、片段或凭据';
const String _invalidDirectoryMessage = 'VIP 网关返回的模型目录格式无效或不兼容，请稍后重试或联系网关管理员';
const String _invalidResponseMessage = 'VIP 网关返回了无法解析的响应';
const String _tooLargeMessage = 'VIP 网关返回的模型目录超过大小上限';
const String _networkMessage = '无法连接 VIP 网关，请检查网络和网关地址';
const String _timeoutMessage = '连接 VIP 网关超时，请检查网络后重试';

/// Normalizes a user-supplied gateway origin: HTTPS, or plain HTTP only for a
/// loopback host, with no credentials, path, query or fragment.
String normalizeVipGatewayOrigin(String raw) {
  final text = raw.trim();
  final uri = text.isEmpty || RegExp(r'[\s\x00-\x1F\x7F\\]').hasMatch(text) ? null : Uri.tryParse(text);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    throw const VipGatewayException(VipGatewayFailureKind.invalidOrigin, _invalidOriginMessage);
  }
  final loopback = const {'127.0.0.1', 'localhost', '::1'}.contains(uri.host);
  final schemeOk = uri.isScheme('https') || (uri.isScheme('http') && loopback);
  final pathOk = uri.path.isEmpty || uri.path == '/';
  final portOk = !uri.hasPort || (uri.port >= 1 && uri.port <= 65535);
  if (!schemeOk || !pathOk || !portOk || uri.hasQuery || uri.hasFragment) {
    throw const VipGatewayException(VipGatewayFailureKind.invalidOrigin, _invalidOriginMessage);
  }
  return uri.origin;
}

/// Trims and checks a pasted API key. Visible ASCII only, not a `NAME=value`
/// line, not quoted: anything else cannot become a Bearer header.
String normalizeVipGatewayKey(String raw) {
  final key = raw.trim();
  if (key.isEmpty) {
    throw const VipGatewayException(VipGatewayFailureKind.invalidKey, '请输入 API Key');
  }
  if (RegExp(r'^[A-Z][A-Z0-9_]*=[^=]').hasMatch(key)) {
    throw const VipGatewayException(VipGatewayFailureKind.invalidKey, '请只粘贴 API Key，不要包含 NAME=value 前缀');
  }
  final first = key[0];
  if ((first == '"' || first == "'" || first == '`') && key.length > 1 && key.endsWith(first)) {
    throw const VipGatewayException(VipGatewayFailureKind.invalidKey, '请去掉 API Key 两端的引号');
  }
  if (!RegExp(r'^[\x21-\x7E]+$').hasMatch(key)) {
    throw const VipGatewayException(VipGatewayFailureKind.invalidKey, 'API Key 含不可用字符，请粘贴原始密钥');
  }
  return key;
}

/// One filtered chat model from the client directory.
class VipGatewayModel {
  const VipGatewayModel({
    required this.id,
    required this.name,
    required this.api,
    required this.inputModalities,
    this.contextWindow,
    this.maxTokens,
    this.reasoningMode,
    this.reasoningEfforts,
  });

  final String id;
  final String name;
  final ProviderApi api;

  /// `text` / `image`; always non-empty.
  final List<String> inputModalities;
  final int? contextWindow;
  final int? maxTokens;

  /// `effort` / `toggle` when the directory declared usable reasoning; null
  /// when it declared none, or a declaration stock rc4 cannot express.
  final String? reasoningMode;

  /// Levels stock `llm-pi-ai` accepts, mapped to the wire value sent for them.
  final Map<String, String?>? reasoningEfforts;

  /// Whether the directory declared [level] for this model (so a default
  /// selection may name it without failing stock rc4's config validation).
  bool hasReasoningEffort(String level) => reasoningEfforts?.containsKey(level) ?? false;

  bool get supportsReasoningEffort => reasoningMode == 'effort' && api == ProviderApi.openaiCompletions;
}

/// The validated, filtered `/v1/client/models` reply.
class VipGatewayDirectory {
  const VipGatewayDirectory({required this.version, required this.models});

  final String version;

  /// Usable chat models in directory order (disabled, partial and media
  /// entries are already left out).
  final List<VipGatewayModel> models;
}

/// Parses a decoded directory document. Structural problems reject the whole
/// directory instead of silently dropping entries.
VipGatewayDirectory parseVipGatewayDirectory(Object? json) {
  final root = asMap(json);
  final schema = root?['schema_version'];
  final version = asString(root?['version']);
  final data = asList(root?['data']);
  if (root == null || schema is! int || schema != 1 || version == null || version.isEmpty || data == null) {
    throw const VipGatewayException(VipGatewayFailureKind.invalidDirectory, _invalidDirectoryMessage);
  }
  final seen = <String>{};
  final models = <VipGatewayModel>[];
  for (final raw in data) {
    final entry = asMap(raw);
    final id = asString(entry?['id']);
    final enabled = asBool(entry?['enabled']);
    if (entry == null || id == null || id.isEmpty || enabled == null || !seen.add(id)) {
      throw const VipGatewayException(VipGatewayFailureKind.invalidDirectory, _invalidDirectoryMessage);
    }
    if (!enabled) continue;
    final rawCaps = entry['capabilities'];
    final caps = rawCaps == null ? null : asMap(rawCaps);
    String? wireApi;
    Map<String, Object?>? capabilities;
    if (caps?['api'] != null) {
      final declared = caps!['api'];
      if (declared is! String) continue;
      wireApi = declared;
      capabilities = caps;
    } else if (rawCaps != null) {
      // An explicit partial capability record is a declaration: respect its
      // missing protocol and never fill it in from endpoint aliases.
      continue;
    } else {
      final endpointTypes = asList(entry['supported_endpoint_types']);
      if (endpointTypes == null || endpointTypes.any((type) => type is! String)) continue;
      // The relay also uses `openai` for media families (Seedream…); only
      // established overseas chat families are safe to adopt without an
      // administrator's capability declaration.
      if (!RegExp(r'^(?:claude|gpt)(?:[-_.]|$)', caseSensitive: false).hasMatch(id)) continue;
      final types = endpointTypes.cast<String>();
      wireApi = types.contains('openai')
          ? 'openai-completions'
          : types.contains('openai-response')
          ? 'openai-responses'
          : null;
      if (wireApi == null) continue;
      // These VIP models carry no capability record yet; mirror Ibiyer's
      // fallback for the two known multimodal chat families.
      capabilities = const {
        'input_modalities': ['text', 'image'],
        'reasoning': {
          'mode': 'effort',
          'format': 'openai',
          'efforts': {'low': 'low', 'medium': 'medium', 'high': 'high'},
          'default_effort': 'high',
        },
      };
    }
    final api = ProviderApi.fromWire(wireApi);
    if (api == null) continue;
    final declaredCaps = capabilities;
    final reasoning = _vipReasoningOf(declaredCaps['reasoning']);
    final name = asString(entry['name']);
    models.add(
      VipGatewayModel(
        id: id,
        name: name == null || name.isEmpty ? id : name,
        api: api,
        inputModalities: _vipInputModalities(declaredCaps['input_modalities']),
        contextWindow: _positiveInt(entry['context_window'] ?? declaredCaps['context_window']),
        maxTokens: _positiveInt(entry['max_tokens'] ?? declaredCaps['max_tokens']),
        reasoningMode: reasoning?.mode,
        reasoningEfforts: reasoning?.efforts,
      ),
    );
  }
  return VipGatewayDirectory(version: version, models: models);
}

({String mode, Map<String, String?> efforts})? _vipReasoningOf(Object? raw) {
  final map = asMap(raw);
  if (map == null) return null;
  final mode = asString(map['mode']);
  if (mode == null) return null;
  if (mode != 'effort' && mode != 'toggle') return null;
  if (asString(map['default_effort']) == null) return null;
  final declared = asMap(map['efforts']);
  if (declared == null) return null;
  // Stock rc4's `llm-pi-ai` refuses `reasoningEfforts` keys outside its own
  // thinking levels and values that are neither a string nor `off: null`;
  // keeping only those means the written profile always validates.
  final efforts = <String, String?>{};
  for (final level in piAiThinkingLevels) {
    if (!declared.containsKey(level)) continue;
    final wire = declared[level];
    if (wire == null) {
      if (level == 'off') efforts[level] = null;
    } else if (wire is String && wire.isNotEmpty) {
      efforts[level] = wire;
    }
  }
  if (!efforts.keys.any((level) => level != 'off')) return null;
  return (mode: mode, efforts: efforts);
}

List<String> _vipInputModalities(Object? raw) {
  final declared = asList(raw);
  final input = <String>{
    for (final value in declared ?? const <Object?>[])
      if (value is String && (value == 'text' || value == 'image')) value,
  }.toList(growable: false);
  return input.isEmpty ? const ['text'] : input;
}

int? _positiveInt(Object? value) {
  final number = asInt(value);
  return number != null && number > 0 ? number : null;
}

/// Builds the stock-compatible `llm-pi-ai` provider profiles: only non-empty
/// protocol groups, only fields stock rc4 accepts, and the shared credential
/// reference (never the key).
Map<String, Map<String, Object?>> buildVipGatewayProviders({
  required String origin,
  required List<VipGatewayModel> models,
}) {
  final normalizedOrigin = normalizeVipGatewayOrigin(origin);
  final providers = <String, Map<String, Object?>>{};
  for (final route in vipGatewayRoutes) {
    final group = [
      for (final model in models)
        if (model.api == route.api) model,
    ];
    if (group.isEmpty) continue;
    providers[route.id] = {
      'displayName': vipGatewayDisplayName,
      'api': route.api.wire,
      'baseURL': '$normalizedOrigin${route.path}',
      'apiKeyEnv': vipGatewayCredentialRef,
      'models': [for (final model in group) _vipModelJson(model, route.api)],
    };
  }
  return providers;
}

Map<String, Object?> _vipModelJson(VipGatewayModel model, ProviderApi routeApi) => {
  'id': model.id,
  'name': model.name,
  'contextWindow': ?model.contextWindow,
  'maxTokens': ?model.maxTokens,
  'input': model.inputModalities,
  'reasoningEfforts': ?model.reasoningEfforts,
  if (model.reasoningMode == 'effort' && routeApi == ProviderApi.openaiCompletions)
    'compat': const {'supportsReasoningEffort': true},
};

/// `settings/mutate` operations for the gateway-owned routes: set every group
/// that has models, and unset a previously owned route whose group became
/// empty. Unrelated providers are never named.
List<SettingsOp> vipGatewaySettingsOps({
  required Map<String, Map<String, Object?>> providers,
  required Iterable<String> existingRoutes,
}) {
  final existing = {...existingRoutes};
  return [
    for (final route in vipGatewayRoutes)
      if (providers[route.id] case final profile?)
        SettingsOp.set(['providers', route.id], profile)
      else if (existing.contains(route.id))
        SettingsOp.unset(['providers', route.id]),
  ];
}

/// One raw directory reply: HTTP status and bounded body text.
class VipGatewayReply {
  const VipGatewayReply(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

/// Transport seam for the client directory; the default talks to the gateway
/// over the phone's own network with `dart:io` (no browser CORS).
abstract interface class VipGatewayTransport {
  Future<VipGatewayReply> fetchClientDirectory({required Uri url, required String apiKey, Duration timeout});
}

/// Default transport: `GET` with Bearer auth, redirects refused, response size
/// bounded, and the client closed after the call.
class IoVipGatewayTransport implements VipGatewayTransport {
  const IoVipGatewayTransport();

  @override
  Future<VipGatewayReply> fetchClientDirectory({
    required Uri url,
    required String apiKey,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      return await _fetch(client, url, apiKey).timeout(timeout);
    } finally {
      client.close(force: true);
    }
  }

  static Future<VipGatewayReply> _fetch(HttpClient client, Uri url, String apiKey) async {
    final request = await client.getUrl(url);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
    final response = await request.close();
    final body = await _readBoundedBody(response);
    return VipGatewayReply(response.statusCode, body);
  }

  static Future<String> _readBoundedBody(HttpClientResponse response) async {
    if (response.contentLength > vipGatewayMaxDirectoryBytes) {
      throw const VipGatewayException(VipGatewayFailureKind.invalidResponse, _tooLargeMessage);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      bytes.add(chunk);
      if (bytes.length > vipGatewayMaxDirectoryBytes) {
        throw const VipGatewayException(VipGatewayFailureKind.invalidResponse, _tooLargeMessage);
      }
    }
    try {
      return utf8.decode(bytes.takeBytes());
    } on FormatException {
      throw const VipGatewayException(VipGatewayFailureKind.invalidResponse, _invalidResponseMessage);
    }
  }
}

/// Fetches, validates and filters the gateway directory. The origin and key
/// are validated before the transport is touched.
Future<VipGatewayDirectory> fetchVipGatewayDirectory({
  required String origin,
  required String apiKey,
  VipGatewayTransport transport = const IoVipGatewayTransport(),
  Duration timeout = const Duration(seconds: 30),
}) async {
  final normalizedOrigin = normalizeVipGatewayOrigin(origin);
  final key = normalizeVipGatewayKey(apiKey);
  final url = Uri.parse('$normalizedOrigin/v1/client/models');
  final VipGatewayReply reply;
  try {
    reply = await transport.fetchClientDirectory(url: url, apiKey: key, timeout: timeout);
  } on VipGatewayException {
    rethrow;
  } on TimeoutException {
    throw const VipGatewayException(VipGatewayFailureKind.network, _timeoutMessage);
  } catch (_) {
    throw const VipGatewayException(VipGatewayFailureKind.network, _networkMessage);
  }
  if (reply.statusCode != 200) throw vipGatewayDirectoryHttpFailure(reply.statusCode, reply.body);
  final Object? decoded;
  try {
    decoded = jsonDecode(reply.body);
  } on FormatException {
    throw const VipGatewayException(VipGatewayFailureKind.invalidResponse, _invalidResponseMessage);
  }
  return parseVipGatewayDirectory(decoded);
}

/// Classifies a non-2xx directory reply. Only the structured `error.code` of
/// a 401 is read, to tell an expired/revoked key from an invalid one.
VipGatewayException vipGatewayDirectoryHttpFailure(int statusCode, String body) {
  String? gatewayCode;
  final decoded = tryDecodeJson(body);
  final error = decoded is Map ? decoded['error'] : null;
  if (error is Map && error['code'] is String) gatewayCode = error['code'] as String;
  return switch (statusCode) {
    401 when gatewayCode == 'api_key_expired' => VipGatewayException(
      VipGatewayFailureKind.keyExpired,
      'API Key 已过期，请更换后重试',
      statusCode: statusCode,
    ),
    401 when gatewayCode == 'session_revoked' || gatewayCode == 'api_key_disabled' => VipGatewayException(
      VipGatewayFailureKind.keyRevoked,
      'API Key 已停用或失效，请更换后重试',
      statusCode: statusCode,
    ),
    401 => VipGatewayException(VipGatewayFailureKind.unauthorized, 'API Key 无效，请检查后重试', statusCode: statusCode),
    402 => VipGatewayException(VipGatewayFailureKind.quota, '账户额度不足（HTTP 402），请充值后重试', statusCode: statusCode),
    403 => VipGatewayException(VipGatewayFailureKind.forbidden, '无权访问该 VIP 网关（HTTP 403）', statusCode: statusCode),
    429 => VipGatewayException(VipGatewayFailureKind.rateLimited, '请求过于频繁，请稍后重试（HTTP 429）', statusCode: statusCode),
    >= 500 => VipGatewayException(
      VipGatewayFailureKind.unavailable,
      'VIP 网关暂时不可用（HTTP $statusCode），请稍后重试',
      statusCode: statusCode,
    ),
    >= 300 && < 400 => VipGatewayException(
      VipGatewayFailureKind.redirect,
      'VIP 网关返回了重定向，已拒绝跟随（HTTP $statusCode）',
      statusCode: statusCode,
    ),
    _ => VipGatewayException(
      VipGatewayFailureKind.unavailable,
      'VIP 网关返回了异常状态（HTTP $statusCode）',
      statusCode: statusCode,
    ),
  };
}

/// What a connect/refresh did to the global new-agent default
/// (`agent-default-model`).
enum VipGatewayDefaultOutcome {
  /// The preferred domestic text model was written as the new default.
  applied,

  /// The existing default was kept: it already names an available gateway
  /// chat model, or no preferred domestic text model is available.
  kept,

  /// `agent-default-model` was missing, read-only or its write failed; the
  /// existing default was left alone.
  unavailable,
}

VipGatewayModel? _vipGatewayModelOf(List<VipGatewayModel> models, {required String? provider, required String? model}) {
  if (provider == null || model == null) return null;
  for (final candidate in models) {
    if (candidate.id != model) continue;
    if (vipGatewayRoutes.any((route) => route.id == provider && route.api == candidate.api)) return candidate;
  }
  return null;
}

/// Chooses the global default for this connect, or null to leave the current
/// selection alone.
///
/// A current selection that already names an available gateway chat model —
/// its provider is the route for that model's protocol and any stated
/// reasoning effort is one the directory declared — is the user's choice and
/// is kept. Otherwise the first available preferred domestic text model on
/// the OpenAI-compatible `ibiyer-gateway` route wins. With no such candidate
/// (for example only overseas or media models are offered) the default stays
/// as it is; claude/gpt/media models are never auto-selected.
VipGatewayModel? pickVipGatewayDefaultModel({
  required List<VipGatewayModel> models,
  required String? currentProvider,
  required String? currentModel,
  String? currentReasoningEffort,
}) {
  final current = _vipGatewayModelOf(models, provider: currentProvider, model: currentModel);
  if (current != null && (currentReasoningEffort == null || current.hasReasoningEffort(currentReasoningEffort))) {
    return null;
  }
  for (final id in vipGatewayDomesticTextModels) {
    for (final model in models) {
      if (model.id == id && model.api == ProviderApi.openaiCompletions) return model;
    }
  }
  return null;
}

/// `settings/mutate` ops for `agent-default-model`: the gateway's
/// OpenAI-compatible route and [model], with `reasoningEffort: high` only when
/// that model declared it. Without a supported effort the field is unset so no
/// unsupported choice can fail stock rc4's config validation.
List<SettingsOp> vipGatewayDefaultModelOps(VipGatewayModel model) => [
  SettingsOp.set(['provider'], vipGatewayDefaultProviderId),
  SettingsOp.set(['model'], model.id),
  if (model.hasReasoningEffort(vipGatewayDefaultReasoningEffort))
    SettingsOp.set(['reasoningEffort'], vipGatewayDefaultReasoningEffort)
  else
    SettingsOp.unset(['reasoningEffort']),
];

/// What a successful connect/refresh wrote and what the engine reports now.
class VipGatewayConnection {
  const VipGatewayConnection({
    required this.origin,
    required this.directoryVersion,
    required this.models,
    required this.providers,
    required this.registeredProviders,
    required this.credentialConfigured,
    required this.defaultOutcome,
    this.defaultModel,
  });

  final String origin;
  final String directoryVersion;
  final List<VipGatewayModel> models;

  /// Stock `llm-pi-ai` profiles by route id (only non-empty protocol groups).
  final Map<String, Map<String, Object?>> providers;
  final List<String> registeredProviders;
  final bool credentialConfigured;

  /// What happened to the global new-agent default on this connect.
  final VipGatewayDefaultOutcome defaultOutcome;

  /// The preferred domestic text model written as the global new-agent
  /// default, when [defaultOutcome] is [VipGatewayDefaultOutcome.applied].
  final VipGatewayModel? defaultModel;

  int modelCount(String routeId) {
    final models = providers[routeId]?['models'];
    return models is List ? models.length : 0;
  }
}

/// Connects the active engine to a VIP gateway: fetches the directory with the
/// typed key, replaces only the gateway-owned `llm-pi-ai` routes through
/// `settings/mutate`, stores the key through `credentials/set`, verifies both
/// reads, and installs a preferred domestic text model as the global new-agent
/// default when the current default is not an available gateway chat model.
class VipGatewayConnector {
  VipGatewayConnector(this.client, {VipGatewayTransport? transport})
    : transport = transport ?? const IoVipGatewayTransport();

  final DshClient client;
  final VipGatewayTransport transport;

  Future<VipGatewayConnection> connect({
    required String origin,
    required String apiKey,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final gatewayOrigin = normalizeVipGatewayOrigin(origin);
    final key = normalizeVipGatewayKey(apiKey);
    final directory = await fetchVipGatewayDirectory(
      origin: gatewayOrigin,
      apiKey: key,
      transport: transport,
      timeout: timeout,
    );
    final providers = buildVipGatewayProviders(origin: gatewayOrigin, models: directory.models);
    if (providers.isEmpty) {
      throw const VipGatewayException(VipGatewayFailureKind.noModels, 'VIP 网关没有可用的聊天模型');
    }
    final ProviderSettings? current;
    try {
      current = await client.providerSettings();
    } catch (error) {
      throw VipGatewayException(
        VipGatewayFailureKind.engineUnavailable,
        '无法读取当前引擎的模型渠道设置，请确认引擎已连接后重试${_engineCode(error)}',
      );
    }
    if (current == null) {
      throw const VipGatewayException(VipGatewayFailureKind.engineUnavailable, '当前引擎未提供模型渠道设置（llm-pi-ai），无法写入 VIP 网关');
    }
    if (!current.writable) {
      throw const VipGatewayException(VipGatewayFailureKind.engineReadOnly, '当前引擎的模型渠道设置为只读，无法写入 VIP 网关');
    }
    final ops = vipGatewaySettingsOps(
      providers: providers,
      existingRoutes: [for (final profile in current.profiles) profile.route],
    );
    try {
      await client.mutateSettings(piAiSettingsNs, ops);
    } catch (error) {
      throw VipGatewayException(VipGatewayFailureKind.settingsFailed, '保存模型渠道失败，请稍后重试${_engineCode(error)}');
    }
    try {
      await client.setProviderKey(key, ref: vipGatewayCredentialRef);
    } catch (error) {
      throw VipGatewayException(
        VipGatewayFailureKind.credentialFailed,
        '模型渠道已更新，但保存 API Key 失败，请重试${_engineCode(error)}',
      );
    }
    final List<String> registered;
    final bool credentialConfigured;
    try {
      registered = [for (final provider in await client.listProviders()) provider.id];
      final credentials = await client.describeCredentials([vipGatewayCredentialRef]);
      credentialConfigured = credentials[vipGatewayCredentialRef]?.configured ?? false;
    } catch (error) {
      throw VipGatewayException(
        VipGatewayFailureKind.verificationFailed,
        'VIP 网关已写入，但无法确认渠道注册状态，请返回模型页面刷新查看${_engineCode(error)}',
      );
    }
    final defaultChoice = await _applyDefaultModel(directory.models);
    return VipGatewayConnection(
      origin: gatewayOrigin,
      directoryVersion: directory.version,
      models: List.unmodifiable(directory.models),
      providers: providers,
      registeredProviders: List.unmodifiable(registered),
      credentialConfigured: credentialConfigured,
      defaultOutcome: defaultChoice.outcome,
      defaultModel: defaultChoice.model,
    );
  }

  /// Reads the global default and, only when the existing selection is not an
  /// available gateway chat model and a preferred domestic text model exists,
  /// writes it through the `agent-default-model` settings entry. A missing,
  /// read-only or failing default section never fails the gateway connection.
  Future<({VipGatewayDefaultOutcome outcome, VipGatewayModel? model})> _applyDefaultModel(
    List<VipGatewayModel> models,
  ) async {
    final SettingsSection? section;
    try {
      section = await client.settingsSection(vipGatewayDefaultModelNs);
    } catch (_) {
      return (outcome: VipGatewayDefaultOutcome.unavailable, model: null);
    }
    if (section == null || !section.writable) {
      return (outcome: VipGatewayDefaultOutcome.unavailable, model: null);
    }
    final chosen = pickVipGatewayDefaultModel(
      models: models,
      currentProvider: asString(section.value['provider']),
      currentModel: asString(section.value['model']),
      currentReasoningEffort: asString(section.value['reasoningEffort']),
    );
    if (chosen == null) return (outcome: VipGatewayDefaultOutcome.kept, model: null);
    try {
      await client.mutateSettings(vipGatewayDefaultModelNs, vipGatewayDefaultModelOps(chosen));
    } catch (_) {
      return (outcome: VipGatewayDefaultOutcome.unavailable, model: null);
    }
    return (outcome: VipGatewayDefaultOutcome.applied, model: chosen);
  }
}

/// A structured engine code is safe to show; raw diagnostics (which could
/// quote a request) are never included.
String _engineCode(Object error) => error is DshRemoteException ? '（${error.code}）' : '';
