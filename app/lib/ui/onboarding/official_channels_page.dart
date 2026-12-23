// Ibiyer first-run install notice. The upstream DSH Go page listed its own
// GitHub/author channels; this fork shows an Ibiyer trust notice instead and
// keeps the continue action that drives onboarding.

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../common/fade_in.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../web/web_brand.dart';
import 'onboarding_scaffold.dart';

/// First-launch install reminder shown once before setup.
class OfficialChannelsPage extends StatelessWidget {
  const OfficialChannelsPage({super.key, required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = DshColors.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final title = '${WebBrand.name} · ${zh ? '安装提示' : 'Install notice'}';
    final message = zh
        ? '${WebBrand.name} 是基于 DSH Go / DeepSeek Harness 的定制测试构建。请只从可信来源安装或分享本构建，不要把 API Key、token 或其他凭据交给不可信的来源。'
        : '${WebBrand.name} is a custom build based on DSH Go / DeepSeek Harness. Install and share it only from sources you trust, and never give an API key, token or other credentials to an untrusted source.';
    return OnboardingScaffold(
      showRuntime: false,
      children: [
        const Spacer(),
        FadeSlideIn(
          index: 0,
          child: OnboardingHeader(
            icon: AppIcons.securityWarning,
            iconBackground: colors.warningContainer,
            iconColor: colors.onWarningContainer,
            title: title,
            message: message,
          ),
        ),
        const Spacer(flex: 2),
        const SizedBox(height: 20),
        FadeSlideIn(
          index: 1,
          child: FilledButton(
            key: const ValueKey('official-channels-continue'),
            onPressed: onContinue,
            child: Text(l10n.shellOfficialChannelsContinue),
          ),
        ),
      ],
    );
  }
}
