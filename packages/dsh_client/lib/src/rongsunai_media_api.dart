/// Native RongsunAI image/video generation client.
///
/// This path deliberately does not use the DSH Go media plugin. It asks the
/// public RongsunAI pricing catalogue for available media models, then talks
/// directly to the same RongsunAI origin with the user's API Key. Only the raw
/// OpenAI-compatible wire shapes are handled here; UI state lives in the app.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const String rongsunaiMediaOrigin = 'https://api.rongsunai.com';
const String rongsunaiMediaKeyStorage = 'rongsunai_media_api_key';

enum RongsunaiMediaKind { image, video }

/// JSON body accepted by live RongsunAI `/v1/videos` for text-to-video.
Map<String, Object?> rongsunaiVideoTaskRequest({
  required String model,
  required String prompt,
  required String seconds,
  required String ratio,
}) => {
  'model': model,
  'prompt': prompt,
  'seconds': seconds,
  'metadata': {'ratio': ratio},
};

class RongsunaiMediaModel {
  const RongsunaiMediaModel({required this.id, required this.label, required this.kind});

  final String id;
  final String label;
  final RongsunaiMediaKind kind;
}

class RongsunaiMediaCatalog {
  const RongsunaiMediaCatalog({required this.images, required this.videos});

  final List<RongsunaiMediaModel> images;
  final List<RongsunaiMediaModel> videos;

  List<RongsunaiMediaModel> of(RongsunaiMediaKind kind) => kind == RongsunaiMediaKind.image ? images : videos;

  String defaultModelOf(RongsunaiMediaKind kind) {
    final models = of(kind);
    if (models.isEmpty) return '';
    if (kind == RongsunaiMediaKind.video && models.any((m) => m.id == 'Seedance-2.5')) return 'Seedance-2.5';
    return models.first.id;
  }

  static const fallback = RongsunaiMediaCatalog(
    images: [RongsunaiMediaModel(id: 'doubao-seedream-5-5', label: 'Seedream 5.5', kind: RongsunaiMediaKind.image)],
    videos: [
      RongsunaiMediaModel(id: 'Seedance-2.5', label: 'Seedance 2.5', kind: RongsunaiMediaKind.video),
      RongsunaiMediaModel(id: 'Seedance-2.0', label: 'Seedance 2.0', kind: RongsunaiMediaKind.video),
      RongsunaiMediaModel(id: 'Seedance-2.0-Fast', label: 'Seedance 2.0 Fast', kind: RongsunaiMediaKind.video),
      RongsunaiMediaModel(id: 'Seedance-2.0-Mini', label: 'Seedance 2.0 Mini', kind: RongsunaiMediaKind.video),
      RongsunaiMediaModel(id: 'Wan3.0-Video', label: 'Wan 3.0 Video', kind: RongsunaiMediaKind.video),
      RongsunaiMediaModel(id: 'Wan3.0-Video-Prime', label: 'Wan 3.0 Video Prime', kind: RongsunaiMediaKind.video),
      RongsunaiMediaModel(id: 'MiniMax-H3', label: 'MiniMax H3', kind: RongsunaiMediaKind.video),
      RongsunaiMediaModel(id: 'MiniMax-H3-Max', label: 'MiniMax H3 Max', kind: RongsunaiMediaKind.video),
    ],
  );
}

String _friendlyMediaLabel(String id) => switch (id) {
  'doubao-seedream-5-5' => 'Seedream 5.5',
  'Seedance-2.5' => 'Seedance 2.5',
  'Seedance-2.0' => 'Seedance 2.0',
  'Seedance-2.0-Fast' => 'Seedance 2.0 Fast',
  'Seedance-2.0-Mini' => 'Seedance 2.0 Mini',
  'Wan3.0-Video' => 'Wan 3.0 Video',
  'Wan3.0-Video-Prime' => 'Wan 3.0 Video Prime',
  'MiniMax-H3' => 'MiniMax H3',
  'MiniMax-H3-Max' => 'MiniMax H3 Max',
  _ => id,
};

/// Parses New API's public `/api/pricing` reply into image/video model lists.
RongsunaiMediaCatalog parseRongsunaiMediaCatalog(Object? json) {
  final root = json is Map ? json : null;
  final data = root?['data'];
  if (data is! List) throw const RongsunaiMediaException('RongsunAI 返回的生成模型目录格式无效');
  final seen = <String>{};
  final images = <RongsunaiMediaModel>[];
  final videos = <RongsunaiMediaModel>[];
  for (final raw in data) {
    if (raw is! Map) continue;
    final id = raw['model_name'];
    if (id is! String || id.isEmpty || !seen.add(id)) continue;
    final endpoint = raw['supported_endpoint_types'];
    final types = endpoint is List ? endpoint.whereType<String>().toSet() : const <String>{};
    final lower = id.toLowerCase();
    if (types.contains('openai-video') || lower.contains('seedance') || lower.startsWith('wan3') || lower.startsWith('minimax-h3')) {
      videos.add(RongsunaiMediaModel(id: id, label: _friendlyMediaLabel(id), kind: RongsunaiMediaKind.video));
    } else if (types.contains('image-generation') || lower.contains('seedream')) {
      images.add(RongsunaiMediaModel(id: id, label: _friendlyMediaLabel(id), kind: RongsunaiMediaKind.image));
    }
  }
  if (images.isEmpty && videos.isEmpty) throw const RongsunaiMediaException('RongsunAI 当前没有可用的生图或生视频模型');
  return RongsunaiMediaCatalog(images: List.unmodifiable(images), videos: List.unmodifiable(videos));
}

class RongsunaiMediaException implements Exception {
  const RongsunaiMediaException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

RongsunaiMediaException _httpFailure(int status) => RongsunaiMediaException(
  switch (status) {
    400 => 'RongsunAI 无法处理这次生成请求，请检查提示词和参数（HTTP 400）',
    401 => 'RongsunAI API Key 无效或已失效，请重新填写（HTTP 401）',
    402 => 'RongsunAI 账户额度不足，请充值后重试（HTTP 402）',
    403 => '没有使用该 RongsunAI 模型的权限（HTTP 403）',
    404 => 'RongsunAI 未提供这个生成接口或模型不存在（HTTP 404）',
    429 => 'RongsunAI 请求过于频繁或额度已用尽，请稍后重试（HTTP 429）',
    >= 500 => 'RongsunAI 服务暂时不可用（HTTP $status），请稍后重试',
    _ => 'RongsunAI 返回了异常状态（HTTP $status）',
  },
  statusCode: status,
);

String _serverMessage(String body) {
  final decoded = _tryDecodeJson(body);
  if (decoded is Map) {
    final error = decoded['error'];
    if (error is Map && error['message'] is String) return (error['message'] as String).trim();
  }
  return '';
}

Object? _tryDecodeJson(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

class RongsunaiGeneratedImage {
  const RongsunaiGeneratedImage({this.url, this.base64Bytes});
  final String? url;
  final Uint8List? base64Bytes;
}

class RongsunaiMediaTask {
  const RongsunaiMediaTask({required this.id, required this.status, required this.progress, this.error, this.model});
  final String id;
  final String status;
  final int progress;
  final String? error;
  final String? model;

  bool get completed => status == 'completed';
  bool get failed => status == 'failed';
}

abstract interface class RongsunaiMediaTransport {
  Future<RongsunaiMediaCatalog> fetchCatalog({Duration timeout});
  Future<RongsunaiGeneratedImage> generateImage({
    required String origin,
    required String apiKey,
    required String model,
    required String prompt,
    required String size,
    Duration timeout,
  });
  Future<RongsunaiMediaTask> startVideo({
    required String origin,
    required String apiKey,
    required String model,
    required String prompt,
    required String seconds,
    required String ratio,
    Duration timeout,
  });
  Future<RongsunaiMediaTask> fetchVideo({
    required String origin,
    required String apiKey,
    required String taskId,
    Duration timeout,
  });
  Future<Uint8List> fetchVideoContent({
    required String origin,
    required String apiKey,
    required String taskId,
    Duration timeout,
  });
}

class IoRongsunaiMediaTransport implements RongsunaiMediaTransport {
  const IoRongsunaiMediaTransport();

  @override
  Future<RongsunaiMediaCatalog> fetchCatalog({Duration timeout = const Duration(seconds: 20)}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(Uri.parse('$rongsunaiMediaOrigin/api/pricing'));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(timeout);
      final body = await _readText(response).timeout(timeout);
      if (response.statusCode != 200) throw _httpFailure(response.statusCode);
      return parseRongsunaiMediaCatalog(_tryDecodeJson(body));
    } on RongsunaiMediaException {
      rethrow;
    } on TimeoutException {
      throw const RongsunaiMediaException('连接 RongsunAI 超时，请检查网络后重试');
    } catch (_) {
      throw const RongsunaiMediaException('无法连接 RongsunAI，请检查网络后重试');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<RongsunaiGeneratedImage> generateImage({
    required String origin,
    required String apiKey,
    required String model,
    required String prompt,
    required String size,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.postUrl(Uri.parse('${_origin(origin)}/v1/images/generations'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.add(utf8.encode(jsonEncode({
        'model': model,
        'prompt': prompt,
        'n': 1,
        'size': size,
        'response_format': 'url',
      })));
      final response = await request.close().timeout(timeout);
      final body = await _readText(response).timeout(timeout);
      if (response.statusCode != 200) throw _httpFailure(response.statusCode);
      final decoded = _tryDecodeJson(body);
      final data = decoded is Map ? decoded['data'] : null;
      final first = data is List && data.isNotEmpty && data.first is Map ? data.first as Map : null;
      final url = first?['url'] is String && (first!['url'] as String).isNotEmpty ? first['url'] as String : null;
      final b64 = first?['b64_json'] is String ? first!['b64_json'] as String : null;
      if (b64 != null) {
        try {
          return RongsunaiGeneratedImage(base64Bytes: base64Decode(b64));
        } on FormatException {
          throw const RongsunaiMediaException('RongsunAI 返回的图片数据无法解码');
        }
      }
      if (url != null) {
        final uri = Uri.tryParse(url);
        if (uri != null && (uri.isScheme('https') || uri.isScheme('http'))) return RongsunaiGeneratedImage(url: url);
      }
      final message = _serverMessage(body);
      throw RongsunaiMediaException(message.isEmpty ? 'RongsunAI 返回了空的图片结果' : 'RongsunAI：$message');
    } on RongsunaiMediaException {
      rethrow;
    } on TimeoutException {
      throw const RongsunaiMediaException('RongsunAI 生图超时，请稍后重试');
    } catch (_) {
      throw const RongsunaiMediaException('无法连接 RongsunAI 生图服务，请检查网络后重试');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<RongsunaiMediaTask> startVideo({
    required String origin,
    required String apiKey,
    required String model,
    required String prompt,
    required String seconds,
    required String ratio,
    Duration timeout = const Duration(minutes: 2),
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.postUrl(Uri.parse('${_origin(origin)}/v1/videos'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      // Live RongsunAI (rc53-bangong-20261222) accepts JSON here, and requires
      // the text-to-video aspect ratio at metadata.ratio (16:9, 4:3, 1:1, 3:4,
      // 9:16 or 21:9); multipart returns HTTP 400 "ratio is required".
      request.add(utf8.encode(jsonEncode(rongsunaiVideoTaskRequest(
        model: model,
        prompt: prompt,
        seconds: seconds,
        ratio: ratio,
      ))));
      final response = await request.close().timeout(timeout);
      final text = await _readText(response).timeout(timeout);
      if (response.statusCode != 200) throw _httpFailure(response.statusCode);
      return _parseTask(text, fallbackId: '');
    } on RongsunaiMediaException {
      rethrow;
    } on TimeoutException {
      throw const RongsunaiMediaException('RongsunAI 视频任务提交超时，请稍后重试');
    } catch (_) {
      throw const RongsunaiMediaException('无法连接 RongsunAI 生视频服务，请检查网络后重试');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<RongsunaiMediaTask> fetchVideo({
    required String origin,
    required String apiKey,
    required String taskId,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(Uri.parse('${_origin(origin)}/v1/videos/${Uri.encodeComponent(taskId)}'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(timeout);
      final text = await _readText(response).timeout(timeout);
      if (response.statusCode != 200) throw _httpFailure(response.statusCode);
      return _parseTask(text, fallbackId: taskId);
    } on RongsunaiMediaException {
      rethrow;
    } on TimeoutException {
      throw const RongsunaiMediaException('查询 RongsunAI 视频进度超时，请重试');
    } catch (_) {
      throw const RongsunaiMediaException('无法查询 RongsunAI 视频进度，请检查网络');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<Uint8List> fetchVideoContent({
    required String origin,
    required String apiKey,
    required String taskId,
    Duration timeout = const Duration(minutes: 2),
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(Uri.parse('${_origin(origin)}/v1/videos/${Uri.encodeComponent(taskId)}/content'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      final response = await request.close().timeout(timeout);
      if (response.statusCode != 200) {
        throw _httpFailure(response.statusCode);
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(timeout)) {
        builder.add(chunk);
        if (builder.length > 320 * 1024 * 1024) throw const RongsunaiMediaException('生成的视频文件过大');
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty) throw const RongsunaiMediaException('RongsunAI 返回了空的视频文件');
      return bytes;
    } on RongsunaiMediaException {
      rethrow;
    } on TimeoutException {
      throw const RongsunaiMediaException('下载 RongsunAI 生成的视频超时');
    } catch (_) {
      throw const RongsunaiMediaException('无法下载 RongsunAI 生成的视频，请检查网络');
    } finally {
      client.close(force: true);
    }
  }

  static String _origin(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.isScheme('https') || uri.host.isEmpty || uri.path.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw const RongsunaiMediaException('RongsunAI 服务地址无效');
    }
    return uri.origin;
  }

  static RongsunaiMediaTask _parseTask(String text, {required String fallbackId}) {
    final decoded = _tryDecodeJson(text);
    if (decoded is! Map) throw const RongsunaiMediaException('RongsunAI 返回的视频任务格式无效');
    var id = decoded['id'] is String ? decoded['id'] as String : '';
    if (id.isEmpty && decoded['task_id'] is String) id = decoded['task_id'] as String;
    if (id.isEmpty) id = fallbackId;
    final rawStatus = decoded['status'] is String ? (decoded['status'] as String).toLowerCase() : '';
    final status = switch (rawStatus) {
      'succeeded' || 'success' || 'completed' => 'completed',
      'cancelled' || 'canceled' || 'failed' || 'error' => 'failed',
      'processing' || 'running' || 'in_progress' => 'in_progress',
      _ => rawStatus,
    };
    final rawProgress = decoded['progress'];
    var progress = rawProgress is num ? rawProgress.round() : (status == 'completed' ? 100 : 0);
    if (progress < 0) progress = 0;
    if (progress > 100) progress = 100;
    String? error;
    final rawError = decoded['error'];
    if (rawError is Map && rawError['message'] is String) error = rawError['message'] as String;
    if (rawError is String) error = rawError;
    return RongsunaiMediaTask(
      id: id,
      status: status.isEmpty ? 'queued' : status,
      progress: progress,
      error: error,
      model: decoded['model'] is String ? decoded['model'] as String : null,
    );
  }

  static Future<String> _readText(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
      if (builder.length > 4 * 1024 * 1024) throw const RongsunaiMediaException('RongsunAI 返回的内容过大');
    }
    try {
      return utf8.decode(builder.takeBytes());
    } on FormatException {
      throw const RongsunaiMediaException('RongsunAI 返回了无法解析的响应');
    }
  }
}
