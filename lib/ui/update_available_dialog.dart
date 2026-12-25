import 'package:material_ui/material_ui.dart';

import '../app_update.dart';
import '../l10n/app_localizations.dart';
import 'theme.dart';

/// 展示新版本与发布说明；选择下载时返回对应 Release。
Future<AppRelease?> showUpdateAvailableDialog(
  BuildContext context, {
  required UpdateCheckResult result,
}) {
  return showDialog<AppRelease>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final release = result.release;
      return AlertDialog(
        title: Text(dialogContext.tr('发现新版本')),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (release.title != release.tagName) ...[
                Text(release.title, style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.sm),
              ],
              Text(
                dialogContext.tf('当前版本：{current}\n最新版本：{latest}', {
                  'current': _displayVersion(result.currentVersion),
                  'latest': _displayVersion(release.tagName),
                }),
              ),
              if (release.notes.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  dialogContext.tr('发布说明'),
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                SelectableText(release.notes, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const Key('update_later'),
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.tr('稍后')),
          ),
          FilledButton.icon(
            key: const Key('update_download'),
            onPressed: () => Navigator.pop(dialogContext, release),
            icon: const Icon(Icons.open_in_new),
            label: Text(dialogContext.tr('查看下载')),
          ),
        ],
      );
    },
  );
}

String _displayVersion(String version) =>
    version.startsWith('v') || version.startsWith('V') ? version : 'v$version';
