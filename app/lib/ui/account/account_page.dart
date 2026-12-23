import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../state/providers_state.dart' show customProvidersProvider;
import '../../state/vip_gateway_state.dart';
import '../providers/vip_gateway_page.dart';
import '../settings/settings_widgets.dart';
import '../shell/brand_mark.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

/// RongsunAI 账号: browser account login on api.rongsunai.com and the API Key
/// that connects the app's chat and generation models. DeepSeek login is not
/// reachable from the Ibiyer Harness phone build.
class AccountPage extends ConsumerWidget {
  const AccountPage({super.key});

  Future<void> _login(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final opened = await launchUrl(
        Uri.parse('https://api.rongsunai.com/login'),
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {}
    if (messenger?.mounted ?? false) {
      messenger!.showSnackBar(const SnackBar(content: Text('无法打开浏览器，请访问 https://api.rongsunai.com/login')));
    }
  }

  Future<void> _key(BuildContext context, WidgetRef ref) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const VipGatewayPage()));
    ref.invalidate(customProvidersProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final connected = ref.watch(
      customProvidersProvider.select((s) => vipGatewayProviders(s.value).isNotEmpty),
    );
    return AppPage.list(
      title: 'RongsunAI 账号',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: GlassSurface(
            tier: GlassTier.card,
            borderRadius: AppShape.radiusLg,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const BrandMark(size: 42),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(connected ? '已连接 RongsunAI' : '连接 RongsunAI', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 3),
                      Text(
                        connected ? 'api.rongsunai.com · 账号模型已可用于对话、生图和生视频' : '使用 api.rongsunai.com 的模型',
                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.textTertiary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SettingsSection(
          title: '登录与连接',
          children: [
            SettingsTile(
              key: const ValueKey('rongsunai-account-login'),
              icon: AppIcons.browser,
              title: '用 RongsunAI 账号登录',
              subtitle: '在浏览器打开 api.rongsunai.com/login',
              onTap: () => unawaited(_login(context)),
            ),
            SettingsTile(
              key: const ValueKey('rongsunai-account-key'),
              icon: AppIcons.apiKey,
              title: '填写 API Key',
              subtitle: connected ? '已填写 · 点击可更新账号 Key' : '只需要填写这个账号的 API Key',
              onTap: () => unawaited(_key(context, ref)),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Text(
            '账号登录在 RongsunAI 网站完成。登录控制台后复制这个账号的 API Key，回到 App 填写即可开始；App 不保存你的网页账号密码。',
            style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary, height: 1.55),
          ),
        ),
      ],
    );
  }
}