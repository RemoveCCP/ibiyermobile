import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../state/update_state.dart';
import '../shell/brand_mark.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'settings_widgets.dart';

/// The installed version as the app shows it: `2.2.0+1`.
String installedVersionLabel(WidgetRef ref) {
  final installed = ref.watch(appUpdateProvider.select((s) => s.current));
  return installed.build == null ? installed.name : '${installed.name} (${installed.build})';
}

/// 关于 Ibiyer Harness: a clean, Ibiyer-branded product page. It does not show
/// the old DSH Go author/link section or the whale-island/stargazer plaque.
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  Future<void> _openRongsunai(BuildContext context) async {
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final version = installedVersionLabel(ref);
    return AppPage.list(
      title: '关于 Ibiyer Harness',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
          child: Column(
            children: [
              const BrandMark(size: 92, tile: true),
              const SizedBox(height: 14),
              Text('Ibiyer Harness', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text('Ibiyer办公 · 移动端 AI 助手', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
        SettingsSection(
          title: '应用信息',
          children: [
            SettingsTile(
              key: const ValueKey('about-version'),
              title: '版本',
              value: Text(version, style: AppType.tabular(theme.textTheme.bodyMedium!)),
            ),
            SettingsTile(
              key: const ValueKey('about-licenses'),
              title: '开源许可',
              subtitle: '查看所使用的开源组件许可',
              trailing: Icon(AppIcons.openExternal, size: 18, color: colors.textTertiary),
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'Ibiyer Harness',
                applicationVersion: version,
                applicationIcon: const Padding(padding: EdgeInsets.all(12), child: BrandMark(size: 72, tile: true)),
                applicationLegalese: 'Ibiyer Harness · Ibiyer办公',
              ),
            ),
            SettingsTile(
              key: const ValueKey('about-rongsunai'),
              title: 'RongsunAI 平台',
              subtitle: 'api.rongsunai.com',
              trailing: Icon(AppIcons.openExternal, size: 18, color: colors.textTertiary),
              onTap: () => unawaited(_openRongsunai(context)),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Text(
            'Ibiyer Harness 是 Ibiyer办公 的移动端 AI 助手，让模型在手机上为你工作。对话模型、账号登录以及生图/生视频能力由 RongsunAI 提供；API Key、账号与生成费用由你自行管理。',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary, height: 1.6),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Center(child: BrandMark(size: 18, color: colors.textDisabled)),
        ),
      ],
    );
  }
}
