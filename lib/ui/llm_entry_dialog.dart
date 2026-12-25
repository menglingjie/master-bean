import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import '../l10n/error_l10n.dart';
import 'settings_page.dart';
import 'theme.dart';

/// 打开「一句话记账」输入（UI-2026-12-06 §6.3）：
/// 紧凑屏走底部弹板，中/大屏走对话框。返回 LLM 生成的交易草稿与可选的新账户
/// 建议（由调用方按需新增账户后打开编辑器预填，用户确认后才落账）。
Future<LlmEntryDraft?> showLlmEntryDialog(
  BuildContext context, {
  required List<OpenEntry> accounts,
  Future<LlmEntryDraft> Function(String input)? parser,
}) {
  final compact = MediaQuery.sizeOf(context).width < Breakpoints.compact;
  final content = LlmEntrySheet(accounts: accounts, parser: parser);
  if (compact) {
    return showModalBottomSheet<LlmEntryDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.colorsOf(context).card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      builder: (_) => content,
    );
  }
  return showDialog<LlmEntryDraft>(context: context, builder: (_) => content);
}

/// 自然语言输入 → LLM 草稿。示例 chips、生成中状态、未配置直达设置。
class LlmEntrySheet extends StatefulWidget {
  final List<OpenEntry> accounts;
  final Future<LlmEntryDraft> Function(String input)? parser;

  const LlmEntrySheet({super.key, required this.accounts, this.parser});

  @override
  State<LlmEntrySheet> createState() => _LlmEntrySheetState();
}

class _LlmEntrySheetState extends State<LlmEntrySheet> {
  final _input = TextEditingController();
  bool _busy = false;
  String? _error;

  List<String> get _examples => [
    context.tr('午饭 35 元'),
    context.tr('昨天打车 12.5'),
    context.tr('工资 20000'),
  ];

  bool get _configured => LlmConfig.load() != null;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var allowUnmasked = false;
      while (true) {
        try {
          final draft = await _parse(
            text,
            allowUnmaskedOnMaskFailure: allowUnmasked,
          );
          if (!mounted) return;
          Navigator.pop(context, draft);
          return;
        } on LlmAmountMaskingException catch (e) {
          if (allowUnmasked || !mounted) rethrow;
          setState(() => _busy = false);
          final allowed = await _confirmUnmasked(e);
          if (!mounted) return;
          if (!allowed) return;
          setState(() => _busy = true);
          allowUnmasked = true;
        }
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = context.localizeError(e);
        _busy = false;
      });
    }
  }

  Future<LlmEntryDraft> _parse(
    String input, {
    bool allowUnmaskedOnMaskFailure = false,
  }) {
    final parser = widget.parser;
    if (parser != null) return parser(input);
    return _defaultParser(
      input,
      allowUnmaskedOnMaskFailure: allowUnmaskedOnMaskFailure,
    );
  }

  Future<LlmEntryDraft> _defaultParser(
    String input, {
    bool allowUnmaskedOnMaskFailure = false,
  }) async {
    final config = LlmConfig.load();
    if (config == null) {
      throw CodedStateError(const CoreError(CoreErrorCode.llmNotConfigured));
    }
    return LlmClient(
      config,
      sessionId: LlmSessionId.forFeature(LlmSessionId.entryFeature),
    ).parseEntryDraft(
      input,
      accounts: widget.accounts,
      allowUnmaskedOnMaskFailure: allowUnmaskedOnMaskFailure,
      languageCode: context.dataLanguageCode,
    );
  }

  Future<bool> _confirmUnmasked(LlmAmountMaskingException error) async {
    final config = LlmConfig.load();
    final uri = config == null ? null : Uri.tryParse(config.baseUrl);
    final host = uri?.host;
    final service = host == null || host.isEmpty
        ? context.tr('你配置的 LLM 服务')
        : host;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          key: const Key('llm_mask_dialog'),
          scrollable: true,
          title: Text(context.tr('已暂停发送：有内容无法安全脱敏')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('你的描述尚未发送给 LLM。'),
                  style: theme.textTheme.bodyMedium,
                ),
                if (error.issues.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  for (final issue in error.issues.take(4))
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Text(
                        '· ${context.localizeMaskIssue(issue)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  if (error.issues.length > 4)
                    Text(
                      context.tf('· 还有 {n} 项未安全处理', {
                        'n': error.issues.length - 4,
                      }),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                ],
                const SizedBox(height: AppSpacing.md),
                Text(
                  context.tr('建议返回并改为标准金额格式，例如「20000元」「35.50元」。'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  context.tf(
                    '如果选择仅本次发送原文，描述中的所有金额和其他内容都会发送给 {service}，且不会保存这次选择。',
                    {'service': service},
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const Key('llm_mask_send_raw'),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.tr('仅本次发送原文')),
            ),
            FilledButton(
              key: const Key('llm_mask_edit'),
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.tr('返回修改')),
            ),
          ],
        );
      },
    );
    return confirmed == true;
  }

  Future<void> _openSettings() async {
    await showSettings(context, accounts: widget.accounts);
    if (mounted) setState(() {}); // 配置后刷新未配置提示
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final compact = MediaQuery.sizeOf(context).width < Breakpoints.compact;

    final body = Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        top: compact ? AppSpacing.md : AppSpacing.xl,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (compact)
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Text(context.tr('一句话记账'), style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            key: const Key('llm_input'),
            controller: _input,
            autofocus: true,
            enabled: !_busy,
            maxLines: 2,
            minLines: 1,
            decoration: InputDecoration(
              hintText: context.tr('如：午饭 35 元 / 昨天打车 12.5 / 工资 20000'),
              labelText: context.tr('用自然语言描述这笔账'),
            ),
            onSubmitted: (_) => _generate(),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (final e in _examples)
                ActionChip(
                  key: Key('llm_example_$e'),
                  label: Text(e, style: theme.textTheme.labelMedium),
                  onPressed: _busy
                      ? null
                      : () {
                          _input.text = e;
                          _input.selection = TextSelection.collapsed(
                            offset: _input.text.length,
                          );
                        },
                ),
            ],
          ),
          if (!_configured) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    context.tr('未配置 LLM'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _openSettings,
                  child: Text(context.tr('去设置')),
                ),
              ],
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  context.tr('正在请 LLM 生成…'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          if (!_busy && _error == null && _configured) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              context.tr('生成后会进入记账页面，确认或修改后再保存。'),
              style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: Text(context.tr('取消')),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  key: const Key('llm_generate'),
                  onPressed: _busy ? null : _generate,
                  icon: const Icon(Icons.auto_awesome, size: 18),
                  label: Text(context.tr('生成')),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (compact) return body;
    // 中/大屏：对话框
    return Dialog(
      child: SizedBox(width: 480, child: SingleChildScrollView(child: body)),
    );
  }
}
