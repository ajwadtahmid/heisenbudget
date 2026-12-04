import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/design/section_label.dart';
import '../../core/theme.dart';
import '../../providers/app_info_providers.dart';
import '../shared/app_logo.dart';

/// What the app is, which version, where the privacy policy is, and how the
/// data is kept.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  Future<void> _copyLink(BuildContext context) async {
    await Clipboard.setData(const ClipboardData(text: privacyPolicyUrl));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Link copied.')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    final theme = Theme.of(context);
    final c = context.appColors;
    const kept = [
      (
        'It stays on this phone.',
        'Your transactions, categories, budgets, repeats, favorites, goals and settings are stored here. '
            '$appName has no server and sends them nowhere. If your phone\'s '
            'own backup (Google on Android, iCloud on iPhone) is switched on, '
            'it may keep a copy in your account; that is between you and '
            'Google or Apple.',
      ),
      (
        'No account, no internet.',
        '$appName never connects to the internet, and has no sign-in, '
            'analytics or advertising.',
      ),
      (
        'Files leave only when you send them.',
        'A backup, a CSV export and the picture of a month-end report each '
            'open your phone\'s share sheet (a backup can also go to a folder '
            'you pick). Where it goes is your choice.',
      ),
      (
        'Control the copies you keep.',
        'Erase everything clears app data and app-managed copies, and reports '
            'unfinished cleanup so you can retry. Files you saved or shared '
            'and older phone backups are separate copies you must manage yourself.',
      ),
      (
        'Temporary copies and recovery.',
        'Share attachments expire after about ten minutes while the app runs; '
            'expired files are also cleaned on launch or resume. Pre-update '
            'copies are pruned on launch after fourteen days. Interrupted '
            'restores keep originals until recovery completes or you confirm Erase.',
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('About $appName')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.page, 8, Gap.page, 40),
        children: [
          Row(
            children: [
              const AppLogo(key: ValueKey('about-logo'), size: 72),
              const SizedBox(width: Gap.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appName,
                      key: const ValueKey('about-name'),
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: Gap.xs),
                    Text(
                      version == null ? '' : 'Version $version',
                      key: const ValueKey('about-version'),
                      style: monoText(size: 14, color: c.dim),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.l),
          Text(
            'A simple, private expense and income tracker. Log what you spend '
            'and earn, plan with monthly budgets, and see where your money '
            'goes. It works completely offline, with no account.',
            key: const ValueKey('about-description'),
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: Gap.xl),
          const SectionLabel('Privacy policy'),
          const SizedBox(height: Gap.m),
          Text(
            'The full policy is on the developer\'s site:',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: Gap.s),
          SelectableText(
            privacyPolicyUrl,
            key: const ValueKey('about-privacy-url'),
            style: monoText(size: 13, color: c.accent),
          ),
          const SizedBox(height: Gap.s),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('about-copy-link'),
              onPressed: () => _copyLink(context),
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy link'),
            ),
          ),
          const SizedBox(height: Gap.xl),
          const SectionLabel('Open-source licences'),
          const SizedBox(height: Gap.m),
          Text(
            'Built with Flutter, drift, Riverpod and other open-source '
            'software, and the Geist, Inter and Atkinson Hyperlegible fonts.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: Gap.s),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('about-licences'),
              onPressed: () => showLicensePage(
                context: context,
                applicationName: appName,
                applicationVersion: version,
              ),
              icon: const Icon(Icons.description_outlined),
              label: const Text('View licences'),
            ),
          ),
          const SizedBox(height: Gap.xl),
          const SectionLabel('How your data is kept'),
          const SizedBox(height: Gap.m),
          for (final (heading, body) in kept) ...[
            Text(heading, style: theme.textTheme.titleSmall),
            const SizedBox(height: Gap.xs),
            Text(body, style: theme.textTheme.bodyMedium),
            const SizedBox(height: Gap.l),
          ],
          Text(
            'Not affiliated with or endorsed by any TV show or its owners.',
            key: const ValueKey('about-disclaimer'),
            style: theme.textTheme.bodySmall?.copyWith(color: c.dim),
          ),
        ],
      ),
    );
  }
}
