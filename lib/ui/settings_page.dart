import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import '../locale_controller.dart';
import 'log_viewer_page.dart';
import 'theme.dart';
import 'widgets/account_picker_field.dart';
import 'widgets/section_card.dart';

/// 打开设置页（UI-2026-12-06 §6.6）：紧凑屏全屏页，中/大屏对话框。
/// 保存成功返回 true；保存提示由页面自身弹出，任何入口打开都能看到。
Future<bool?> showSettings(
  BuildContext context, {
  required List<OpenEntry> accounts,
  LocaleController? localeController,
}) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          SettingsPage(accounts: accounts, localeController: localeController),
    ),
  );
}

/// 设置：自动保存、LLM（OpenAI 兼容 API + 默认扣款账户）、行情网关与诊断日志开关。
/// 统一保存到本地配置文件 `~/.master_bean/config.json`（按分区存放，互不覆盖）。
class SettingsPage extends StatefulWidget {
  final List<OpenEntry> accounts;

  /// 语言控制器；为空时只保存配置，不即时切换界面。
  final LocaleController? localeController;

  const SettingsPage({
    super.key,
    required this.accounts,
    this.localeController,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _baseUrl = TextEditingController();
  final _apiKey = TextEditingController();
  final _model = TextEditingController();
  final _quoteEndpoint = TextEditingController();
  final _quoteApiKey = TextEditingController();
  String? _defaultPayment;
  bool _maskAmounts = true;
  bool _loggingEnabled = false;
  String? _logDirectory;
  bool _autoSave = true;
  bool _quoteEnabled = false;
  String _language = LocaleConfig.system;
  bool _languageLoaded = false;

  /// 行情网关超时（UI 暂未暴露）；加载后原样保留，避免保存时被重置。
  int _quoteTimeoutMs = 8000;

  @override
  void initState() {
    super.initState();
    final config = LlmConfig.load();
    _baseUrl.text = config?.baseUrl ?? '';
    _apiKey.text = config?.apiKey ?? '';
    _model.text = config?.model ?? '';
    _defaultPayment = config?.defaultPaymentAccount;
    _maskAmounts = config?.maskAmounts ?? true;

    final logConfig = LogConfig.load();
    _loggingEnabled = logConfig.enabled;
    _logDirectory = logConfig.directory;

    _autoSave = AutoSaveConfig.load().enabled;

    final quoteConfig = QuoteGatewayConfig.load();
    _quoteEnabled = quoteConfig.enabled;
    _quoteEndpoint.text = quoteConfig.endpoint;
    _quoteApiKey.text = quoteConfig.apiKey;
    _quoteTimeoutMs = quoteConfig.timeoutMs;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_languageLoaded) return;
    _languageLoaded = true;
    _language =
        widget.localeController?.language ??
        LocaleScope.maybeOf(context)?.language ??
        LocaleConfig.load().language;
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    _quoteEndpoint.dispose();
    _quoteApiKey.dispose();
    super.dispose();
  }

  void _save() {
    try {
      LlmConfig(
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        model: _model.text.trim(),
        defaultPaymentAccount: _defaultPayment,
        maskAmounts: _maskAmounts,
      ).save();

      final logConfig = LogConfig(
        enabled: _loggingEnabled,
        directory: _logDirectory,
      );
      logConfig.save();
      // 立即生效，无需重启。
      AppLogger.instance.configure(
        enabled: logConfig.enabled,
        directory: logConfig.directory,
      );

      AutoSaveConfig(enabled: _autoSave).save();
      QuoteGatewayConfig(
        enabled: _quoteEnabled,
        endpoint: _quoteEndpoint.text.trim(),
        apiKey: _quoteApiKey.text.trim(),
        timeoutMs: _quoteTimeoutMs,
      ).save();
      final localeController =
          widget.localeController ?? LocaleScope.read(context);
      if (localeController != null) {
        localeController.setLanguage(_language);
      } else {
        LocaleConfig(language: _language).save();
      }
    } on Object catch (e) {
      // 某个配置写盘失败时也不能让页面卡死：提示错误后照常关闭设置页。
      // 图标用 onInverseSurface，深色主题下 SnackBar 背景偏亮也能看清。
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(
                  Icons.error_outline,
                  size: 18,
                  color: Theme.of(context).colorScheme.onInverseSurface,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(context.tf('保存失败：{error}', {'error': e}))),
              ],
            ),
          ),
        );
      AppLogger.instance.error('settings.save_failed', e);
      Navigator.pop(context, true);
      return;
    }

    // 保存成功提示：用根 ScaffoldMessenger 弹出，关闭设置页后仍停留在
    // 当前页面，无论从主页还是一句话记账入口打开设置都能看到反馈。
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                Icons.check_circle,
                size: 18,
                color: Theme.of(context).colorScheme.onInverseSurface,
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(context.tr('设置已保存')),
            ],
          ),
        ),
      );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < Breakpoints.compact;
        final theme = Theme.of(context);

        final form = _form(context);

        if (compact) {
          return Scaffold(
            appBar: AppBar(
              leading: IconButton(
                key: const Key('settings_close'),
                icon: const Icon(Icons.close),
                tooltip: context.tr('放弃'),
                onPressed: () => Navigator.pop(context),
              ),
              title: Text(context.tr('设置')),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Container(
                  height: 1,
                  color: AppTheme.colorsOf(context).border,
                ),
              ),
            ),
            body: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: form,
              ),
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: AppTheme.colorsOf(context).card,
                  border: Border(
                    top: BorderSide(color: AppTheme.colorsOf(context).border),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(context.tr('取消')),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const Key('llm_settings_save'),
                        onPressed: _save,
                        child: Text(context.tr('保存')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        // 中/大屏：居中对话框 + 遮罩。
        return Scaffold(
          backgroundColor: const Color(0x99000000),
          body: Center(
            child: Dialog(
              child: Container(
                width: 480,
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(context.tr('设置'), style: theme.textTheme.titleLarge),
                    const SizedBox(height: AppSpacing.lg),
                    Flexible(child: SingleChildScrollView(child: form)),
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(context.tr('取消')),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        FilledButton(
                          key: const Key('llm_settings_save'),
                          onPressed: _save,
                          child: Text(context.tr('保存')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _form(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: Text(context.tr('语言'), style: theme.textTheme.titleMedium),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                key: const Key('locale_language'),
                initialValue: _language,
                decoration: InputDecoration(labelText: context.tr('界面语言')),
                items: [
                  DropdownMenuItem(
                    value: LocaleConfig.system,
                    child: Text(context.tr('跟随系统')),
                  ),
                  DropdownMenuItem(
                    value: LocaleConfig.chinese,
                    child: Text(context.tr('简体中文')),
                  ),
                  DropdownMenuItem(
                    value: LocaleConfig.english,
                    child: Text('English'),
                  ),
                ],
                onChanged: (v) =>
                    setState(() => _language = v ?? LocaleConfig.system),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                context.tr('使用系统语言；不支持的语言回退中文。'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.colorsOf(context).muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionCard(
          title: Text(context.tr('自动保存'), style: theme.textTheme.titleMedium),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('改动后自动写入账本文件'),
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          context.tr('默认开启；记账、增删账户等操作后立即保存'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppTheme.colorsOf(context).muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    key: const Key('autosave_enabled'),
                    value: _autoSave,
                    onChanged: (v) => setState(() => _autoSave = v),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                context.tr(
                  '自动保存需要有已保存的账本文件：新建未命名账本，或移动端通过系统选择器打开、尚未保存过的账本，仍需手动保存一次。',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.colorsOf(context).muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionCard(
          title: Text(
            context.tr('LLM 服务（一句话记账）'),
            style: theme.textTheme.titleMedium,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('llm_base_url'),
                controller: _baseUrl,
                decoration: InputDecoration(
                  labelText: context.tr('API 地址（OpenAI 兼容）'),
                  hintText: context.tr(
                    'https://api.openai.com/v1、https://opencode.ai/zen/go/v1 或 http://localhost:11434/v1',
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('llm_api_key'),
                controller: _apiKey,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: context.tr('API Key（本地模型可留空）'),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('llm_model'),
                controller: _model,
                decoration: InputDecoration(
                  labelText: context.tr('模型名'),
                  hintText: context.tr(
                    '如 gpt-4o-mini / deepseek-chat / qwen2.5',
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('发送前隐藏金额'),
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          context.tr(
                            '默认开启；用占位符替代价格，LLM 返回后在本机还原。遇到无法安全识别的金额时会暂停发送，由你选择修改描述或仅本次发送原文。',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppTheme.colorsOf(context).muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    key: const Key('llm_mask_amounts'),
                    value: _maskAmounts,
                    onChanged: (v) => setState(() => _maskAmounts = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionCard(
          title: Text(context.tr('默认扣款账户'), style: theme.textTheme.titleMedium),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr('一句话未指明付款账户时使用'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.colorsOf(context).muted,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              AccountPickerField(
                key: const Key('llm_default_payment'),
                accounts: widget.accounts,
                value: _defaultPayment,
                label: context.tr('默认扣款账户'),
                dialogTitle: context.tr('选择默认扣款账户'),
                additionalOptions: [
                  AccountPickerOption(
                    value: null,
                    label: context.tr('未设置（优先银行卡，其次现金）'),
                    icon: Icons.account_balance_wallet_outlined,
                  ),
                ],
                onSelected: (v) => setState(() => _defaultPayment = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionCard(
          title: Text(
            context.tr('行情网关（批量更新净值）'),
            style: theme.textTheme.titleMedium,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('启用联网获取行情'),
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          context.tr('未开启或地址为空时，投资页不显示“从网络获取”按钮'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppTheme.colorsOf(context).muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    key: const Key('quote_gateway_enabled'),
                    value: _quoteEnabled,
                    onChanged: (v) => setState(() => _quoteEnabled = v),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('quote_gateway_endpoint'),
                controller: _quoteEndpoint,
                decoration: InputDecoration(
                  labelText: context.tr('网关 API 地址'),
                  hintText: 'https://quote.example.com',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('quote_gateway_api_key'),
                controller: _quoteApiKey,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: context.tr('API Key（可空）'),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                context.tr(
                  '只发送证券代码（如 SH-600519、FUND-000001），不上传账本或金额。获取后仅填充批量更新对话框，确认后才写入账本。',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.colorsOf(context).muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionCard(
          title: Text(context.tr('诊断日志'), style: theme.textTheme.titleMedium),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('启用本地日志'),
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          context.tr('记录 LLM 交互与账本关键操作，默认关闭'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppTheme.colorsOf(context).muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    key: const Key('logging_enabled'),
                    value: _loggingEnabled,
                    onChanged: (v) => setState(() => _loggingEnabled = v),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                context.tf(
                  '日志目录：{dir}\n启用后按天写入 mbean-YYYY-MM-DD.log；不会记录 API Key。',
                  {'dir': _logDirectory ?? LogConfig.defaultDirectory()},
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.colorsOf(context).muted,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('open_log_viewer'),
                  onPressed: () => showLogViewer(context),
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: Text(context.tr('查看日志')),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          context.tf(
            '配置文件：{path}\nKey 以明文保存在本机，请注意安全。支持 OpenAI 兼容服务（DeepSeek、通义、Ollama 等）。',
            {'path': AppConfig.defaultConfigPath()},
          ),
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppTheme.colorsOf(context).muted,
          ),
        ),
      ],
    );
  }
}
