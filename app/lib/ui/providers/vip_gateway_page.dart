// VIP 网关: 输入榕晟 AI 网关地址与 API Key，经手机自身网络读取客户端模型目录，
// 再把可用的聊天模型写成当前引擎的普通 llm-pi-ai 渠道（不走 Ibiyer 引擎补丁）。

import 'package:dsh_client/dsh_client.dart' hide SettingsSection;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/models_state.dart';
import '../../state/providers_state.dart' show customProvidersProvider, protocolLabel;
import '../../state/read_list_epoch.dart';
import '../../state/vip_gateway_state.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'provider_widgets.dart' show FormFieldBlock, FormFieldGroup;

const String _title = 'VIP 网关';

class VipGatewayPage extends ConsumerStatefulWidget {
  const VipGatewayPage({super.key});

  @override
  ConsumerState<VipGatewayPage> createState() => _VipGatewayPageState();
}

class _VipGatewayPageState extends ConsumerState<VipGatewayPage> {
  late final TextEditingController _origin;
  final _key = TextEditingController();
  bool _originEdited = false;
  bool _obscure = true;
  bool _busy = false;
  String? _error;
  VipGatewayConnection? _result;

  @override
  void initState() {
    super.initState();
    final existing = vipGatewayProviders(ref.read(customProvidersProvider).value);
    _origin = TextEditingController(text: vipGatewayOriginOf(existing) ?? vipGatewayDefaultOrigin);
    // The snapshot can finish loading after this page is opened directly:
    // adopt the engine's saved origin only while the field is still untouched.
    ref.listenManual(customProvidersProvider, (_, next) {
      final saved = vipGatewayOriginOf(vipGatewayProviders(next.value));
      if (saved == null || _originEdited || _busy) return;
      if (_origin.text == vipGatewayDefaultOrigin) _origin.text = saved;
    });
  }

  @override
  void dispose() {
    _origin.dispose();
    _key.dispose();
    super.dispose();
  }

  void _edited() {
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _submit() async {
    final connector = ref.read(vipGatewayConnectorProvider);
    if (connector == null || _busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    VipGatewayConnection? result;
    String? error;
    try {
      result = await connector.connect(origin: _origin.text, apiKey: _key.text);
      if (!result.credentialConfigured) error = '渠道已写入，但引擎尚未确认 API Key 已保存，请在模型渠道页检查';
    } on VipGatewayException catch (failure) {
      error = failure.message;
    } catch (_) {
      // Never surface a raw carrier/server error: it could quote request data.
      error = '连接 VIP 网关失败，请稍后重试';
    } finally {
      // A credential failure can leave the routes written, so re-read the
      // engine's truth after every attempt.
      ref.read(readListCredentialEpochProvider.notifier).advance();
      ref.invalidate(customProvidersProvider);
      ref.invalidate(modelCatalogProvider);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      _result = result;
      if (result != null) _origin.text = result.origin;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final scheme = theme.colorScheme;
    final connector = ref.watch(vipGatewayConnectorProvider);
    final existing = vipGatewayProviders(ref.watch(customProvidersProvider).value);
    final hasRoutes = existing.isNotEmpty;
    final result = _result;
    final noteStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.55);
    final defaultNote = result == null
        ? null
        : switch (result.defaultOutcome) {
            VipGatewayDefaultOutcome.applied when result.defaultModel != null =>
              '默认模型：${result.defaultModel!.id}'
                  '${result.defaultModel!.hasReasoningEffort(vipGatewayDefaultReasoningEffort) ? '（High）' : ''}',
            VipGatewayDefaultOutcome.kept => '当前默认模型保持不变',
            _ => null,
          };
    return AppPage.list(
      title: _title,
      children: [
        SettingsSection(
          title: '榕晟 AI (rongsunai)',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Text(
                '连接 VIP 网关后，App 会读取网关的客户端模型目录，只把可用的聊天模型写入当前引擎的模型渠道。'
                'API Key 仅保存到引擎凭据库，不会写入渠道设置。默认模型会设为 Kimi-K3.1-Pro（High），'
                '不可用时依次回退到 DeepSeek-V4-Pro、DeepSeek-V4.1-flash、GLM-5.3-Flash；已有的 VIP 网关默认模型保持不变。',
                style: noteStyle,
              ),
            ),
          ],
        ),
        SettingsSection(
          title: '连接信息',
          children: [
            FormFieldGroup(
              children: [
                FormFieldBlock(
                  label: '网关地址',
                  helper: '仅支持 HTTPS；本机调试可用 http://127.0.0.1:端口',
                  child: TextField(
                    key: const ValueKey('vip-gateway-origin'),
                    controller: _origin,
                    enabled: !_busy,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    enableSuggestions: true,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) {
                      _originEdited = true;
                      _edited();
                    },
                    decoration: const InputDecoration(hintText: vipGatewayDefaultOrigin),
                  ),
                ),
                FormFieldBlock(
                  label: 'API Key',
                  helper: '只保存到当前引擎的凭据库，不写入模型渠道设置',
                  child: TextField(
                    key: const ValueKey('vip-gateway-key'),
                    controller: _key,
                    enabled: !_busy,
                    obscureText: _obscure,
                    obscuringCharacter: '•',
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    keyboardType: TextInputType.visiblePassword,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => _edited(),
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      hintText: 'sk-…',
                      suffixIcon: IconButton(
                        tooltip: _obscure ? l10n.engineFieldShow : l10n.commonHide,
                        icon: Icon(_obscure ? AppIcons.showSecret : AppIcons.hideSecret, size: 20),
                        onPressed: _busy ? null : () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        Padding(
          padding: kSettingsGroupMargin,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                key: const ValueKey('vip-gateway-connect'),
                onPressed: connector == null || _busy ? null : _submit,
                child: _busy
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onPrimary),
                          ),
                          const SizedBox(width: 10),
                          const Text('正在连接…'),
                        ],
                      )
                    : Text(hasRoutes ? '刷新' : '连接'),
              ),
              if (connector == null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    '没有连上引擎，请先启动或连接引擎，再回到这里连接 VIP 网关。',
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary),
                  ),
                ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      key: const ValueKey('vip-gateway-error'),
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
                    ),
                  ),
                ),
              if (result != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasRoutes
                            ? '已刷新当前引擎的 VIP 网关渠道（目录版本 ${result.directoryVersion}）。'
                            : '已写入当前引擎的 VIP 网关渠道（目录版本 ${result.directoryVersion}）。',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary),
                      ),
                      if (defaultNote != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            defaultNote,
                            key: const ValueKey('vip-gateway-default-model'),
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (result != null)
          SettingsSection(
            title: '已连接 · 发现 ${result.models.length} 个模型',
            children: [
              for (final model in result.models)
                SettingsTile(
                  key: ValueKey('vip-gateway-model-${model.id}'),
                  title: model.id,
                  value: Text(protocolLabel(model.api)),
                ),
            ],
          ),
      ],
    );
  }
}
