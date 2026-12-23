import 'dart:async';
import 'dart:io';

import 'package:dsh_client/dsh_client.dart' hide SettingsSection;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../state/rongsunai_media_state.dart';
import '../settings/settings_widgets.dart';
import '../shell/brand_mark.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../providers/vip_gateway_page.dart';

/// Native RongsunAI generation page. Image and video calls go straight to
/// api.rongsunai.com with the account API Key; no DSH Go media plugin is used.
class RongsunaiMediaPage extends ConsumerStatefulWidget {
  const RongsunaiMediaPage({super.key});

  @override
  ConsumerState<RongsunaiMediaPage> createState() => _RongsunaiMediaPageState();
}

class _RongsunaiMediaPageState extends ConsumerState<RongsunaiMediaPage> {
  final _prompt = TextEditingController();
  RongsunaiMediaKind _kind = RongsunaiMediaKind.image;
  String? _imageModel;
  String? _videoModel;
  String _imageSize = '1024x1024';
  String _seconds = '5';
  String _videoRatio = '16:9';
  bool _busy = false;
  bool _keyLoaded = false;
  String? _apiKey;
  String? _error;
  String? _status;
  double? _progress;
  RongsunaiGeneratedImage? _imageResult;
  String? _videoPath;

  @override
  void initState() {
    super.initState();
    unawaited(_reloadKey());
  }

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _reloadKey() async {
    final key = await readRongsunaiMediaKey();
    if (!mounted) return;
    setState(() {
      _apiKey = key;
      _keyLoaded = true;
    });
  }

  Future<void> _openKeyPage() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const VipGatewayPage()));
    await _reloadKey();
  }

  Future<void> _playVideo() async {
    final path = _videoPath;
    if (path == null) return;
    await launchUrl(Uri.file(path), mode: LaunchMode.externalApplication).catchError((_) => false);
  }

  Future<void> _generate() async {
    if (_busy) return;
    final prompt = _prompt.text.trim();
    if (prompt.isEmpty) {
      setState(() => _error = '请输入要生成的内容');
      return;
    }
    final key = _apiKey ?? await readRongsunaiMediaKey();
    if (key == null) {
      setState(() => _error = '请先填写 RongsunAI API Key');
      return;
    }
    final catalog = ref.read(rongsunaiMediaCatalogProvider).asData?.value ?? RongsunaiMediaCatalog.fallback;
    final models = catalog.of(_kind);
    final selected = _kind == RongsunaiMediaKind.image ? _imageModel : _videoModel;
    final model = models.where((m) => m.id == selected).firstOrNull?.id ?? catalog.defaultModelOf(_kind);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _status = _kind == RongsunaiMediaKind.image ? '正在使用 ${catalog.of(_kind).where((m) => m.id == model).firstOrNull?.label ?? model} 生图…' : '正在提交视频生成任务…';
      _progress = _kind == RongsunaiMediaKind.video ? 0 : null;
      _imageResult = null;
      _videoPath = null;
    });
    final transport = ref.read(rongsunaiMediaTransportProvider);
    try {
      if (_kind == RongsunaiMediaKind.image) {
        final result = await transport.generateImage(
          origin: rongsunaiMediaOrigin,
          apiKey: key,
          model: model,
          prompt: prompt,
          size: _imageSize,
        );
        if (mounted) setState(() => _imageResult = result);
      } else {
        var task = await transport.startVideo(
          origin: rongsunaiMediaOrigin,
          apiKey: key,
          model: model,
          prompt: prompt,
          seconds: _seconds,
          ratio: _videoRatio,
        );
        if (mounted) setState(() => _progress = task.progress.toDouble());
        var polls = 0;
        while (!task.completed && !task.failed) {
          if (++polls > 300) throw const RongsunaiMediaException('视频生成等待超时，请稍后重试');
          await Future<void>.delayed(const Duration(seconds: 2));
          if (!mounted) return;
          task = await transport.fetchVideo(origin: rongsunaiMediaOrigin, apiKey: key, taskId: task.id);
          if (mounted) {
            setState(() {
              _progress = task.progress.toDouble();
              _status = task.status == 'queued' ? '视频任务排队中…' : '正在生成视频 ${task.progress}%';
            });
          }
        }
        if (task.failed) throw RongsunaiMediaException(task.error == null ? 'RongsunAI 视频生成失败' : 'RongsunAI：${task.error}');
        if (mounted) setState(() => _status = '视频已生成，正在下载…');
        final bytes = await transport.fetchVideoContent(origin: rongsunaiMediaOrigin, apiKey: key, taskId: task.id);
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/rongsunai_${DateTime.now().millisecondsSinceEpoch}.mp4');
        await file.writeAsBytes(bytes, flush: true);
        if (mounted) setState(() => _videoPath = file.path);
      }
      if (mounted) setState(() => _status = '生成完成');
    } on RongsunaiMediaException catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } catch (_) {
      if (mounted) setState(() => _error = '生成失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final catalogAsync = ref.watch(rongsunaiMediaCatalogProvider);
    final catalog = catalogAsync.asData?.value ?? RongsunaiMediaCatalog.fallback;
    final models = catalog.of(_kind);
    final selected = _kind == RongsunaiMediaKind.image ? _imageModel : _videoModel;
    final model = models.where((m) => m.id == selected).firstOrNull?.id ?? catalog.defaultModelOf(_kind);

    Widget option(String label, String value, String chosen, ValueChanged<String> onTap) => ChoiceChip(
      label: Text(label),
      selected: chosen == value,
      onSelected: _busy ? null : (_) => onTap(value),
    );

    return AppPage.list(
      title: 'RongsunAI 生成',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: GlassSurface(
            tier: GlassTier.card,
            borderRadius: AppShape.radiusLg,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const BrandMark(size: 34),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('RongsunAI 创作', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        _keyLoaded && _apiKey != null ? '已连接 api.rongsunai.com · API Key 已安全保存' : '生图与生视频 · api.rongsunai.com',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary),
                      ),
                    ],
                  ),
                ),
                TextButton(onPressed: _busy ? null : _openKeyPage, child: Text(_apiKey == null ? '填写 API Key' : '更新 Key')),
              ],
            ),
          ),
        ),
        SettingsSection(
          title: '生成内容',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: SegmentedButton<RongsunaiMediaKind>(
                segments: const [
                  ButtonSegment(value: RongsunaiMediaKind.image, icon: Icon(AppIcons.generateMedia), label: Text('图片')),
                  ButtonSegment(value: RongsunaiMediaKind.video, icon: Icon(AppIcons.play), label: Text('视频')),
                ],
                selected: {_kind},
                onSelectionChanged: _busy
                    ? null
                    : (value) => setState(() {
                        _kind = value.first;
                        _error = null;
                        _status = null;
                      }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
              child: DropdownButtonFormField<String>(
                key: ValueKey('rongsunai-model-${_kind.name}'),
                initialValue: model,
                decoration: const InputDecoration(labelText: 'RongsunAI 模型'),
                items: [
                  for (final item in models)
                    DropdownMenuItem(value: item.id, child: Text(item.label, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                        if (_kind == RongsunaiMediaKind.image) {
                          _imageModel = value;
                        } else {
                          _videoModel = value;
                        }
                      }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: TextField(
                controller: _prompt,
                minLines: 3,
                maxLines: 6,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: '提示词',
                  hintText: _kind == RongsunaiMediaKind.image ? '描述你想生成的图片' : '描述你想生成的视频',
                  alignLabelWithHint: true,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_kind == RongsunaiMediaKind.image) ...[
                    Text('图片尺寸', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final (label, value) in [
                          ('1:1 1024', '1024x1024'),
                          ('4:3 1280×960', '1280x960'),
                          ('3:4 960×1280', '960x1280'),
                          ('16:9 1344×768', '1344x768'),
                        ])
                          option(label, value, _imageSize, (v) => setState(() => _imageSize = v)),
                      ],
                    ),
                  ] else ...[
                    Text('视频比例', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final ratio in const ['16:9', '9:16', '1:1', '4:3', '3:4', '21:9'])
                          option(ratio, ratio, _videoRatio, (v) => setState(() => _videoRatio = v)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('视频时长', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final seconds in const ['4', '5', '8', '10'])
                          option('$seconds 秒', seconds, _seconds, (v) => setState(() => _seconds = v)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('rongsunai-generate'),
                  onPressed: _busy ? null : _generate,
                  icon: _busy
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(AppIcons.generateMedia),
                  label: Text(_busy ? '生成中…' : '生成'),
                ),
              ),
            ),
          ],
        ),
        if (_busy || _status != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(_status ?? '', style: theme.textTheme.bodyMedium),
          ),
          if (_progress case final progress?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: LinearProgressIndicator(value: progress <= 0 ? null : progress / 100),
            ),
        ],
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(error, style: theme.textTheme.bodyMedium?.copyWith(color: colors.warning)),
          ),
        if (_imageResult case final image?) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
            child: Text('图片已生成', style: theme.textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppShape.lg),
              child: image.base64Bytes != null
                  ? Image.memory(image.base64Bytes!, fit: BoxFit.contain, gaplessPlayback: true)
                  : Image.network(image.url!, fit: BoxFit.contain, loadingBuilder: (context, child, progress) => progress == null ? child : const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))),
            ),
          ),
        ],
        if (_videoPath != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
            child: Text('视频已生成', style: theme.textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: FilledButton.icon(onPressed: _playVideo, icon: const Icon(AppIcons.play), label: const Text('播放生成的视频')),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Text(
            '图片与视频由 RongsunAI 的模型生成，费用从你的 RongsunAI 账户扣除。生成前请确认提示词，不包含敏感信息。',
            style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary, height: 1.5),
          ),
        ),
      ],
    );
  }
}
