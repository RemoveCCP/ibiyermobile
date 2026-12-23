import 'package:dsh_client/dsh_client.dart';
import 'package:test/test.dart';

void main() {
  test('RongsunAI pricing catalogue exposes image and openai-video models only', () {
    final catalogue = parseRongsunaiMediaCatalog({
      'success': true,
      'data': [
        {'model_name': 'Seedance-2.5', 'supported_endpoint_types': ['openai-video']},
        {'model_name': 'Kimi-K3.1-Pro', 'supported_endpoint_types': ['openai']},
        {'model_name': 'doubao-seedream-5-5', 'supported_endpoint_types': ['openai']},
        {'model_name': 'Wan3.0-Video', 'supported_endpoint_types': ['openai-video']},
        {'model_name': 'DeepSeek-V4-Pro', 'supported_endpoint_types': ['openai']},
        {'model_name': 'Seedance-2.5', 'supported_endpoint_types': ['openai-video']},
      ],
    });
    expect(catalogue.videos.map((m) => m.id), ['Seedance-2.5', 'Wan3.0-Video']);
    expect(catalogue.images.map((m) => m.id), ['doubao-seedream-5-5']);
    expect(catalogue.videos.first.label, 'Seedance 2.5');
    expect(catalogue.images.single.label, 'Seedream 5.5');
    expect(catalogue.defaultModelOf(RongsunaiMediaKind.image), 'doubao-seedream-5-5');
    expect(catalogue.defaultModelOf(RongsunaiMediaKind.video), 'Seedance-2.5');
  });

  test('RongsunAI catalogue rejects malformed/empty replies and has observed fallback', () {
    expect(() => parseRongsunaiMediaCatalog(null), throwsA(isA<RongsunaiMediaException>()));
    expect(() => parseRongsunaiMediaCatalog({'data': []}), throwsA(isA<RongsunaiMediaException>()));
    expect(RongsunaiMediaCatalog.fallback.images, isNotEmpty);
    expect(RongsunaiMediaCatalog.fallback.videos.map((m) => m.id), contains('Seedance-2.0'));
    expect(RongsunaiMediaCatalog.fallback.videos.map((m) => m.id), contains('MiniMax-H3'));
  });

  test('live-tested text-to-video body carries metadata.ratio', () {
    final body = rongsunaiVideoTaskRequest(
      model: 'Seedance-2.5',
      prompt: 'gentle R logo motion',
      seconds: '5',
      ratio: '9:16',
    );
    expect(body['model'], 'Seedance-2.5');
    expect(body['seconds'], '5');
    expect(body['metadata'], {'ratio': '9:16'});
  });
}
