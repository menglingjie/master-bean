import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'log_viewer_page.dart';
import 'theme.dart';
import 'widgets/section_card.dart';

/// 打开设置页（UI-2026-12-06 §6.6）：紧凑屏全屏页，中/大屏对话框。
/// 保存成功返回 true；保存提示由页面自身弹出，任何入口打开都能看到。
Future<bool?> showSettings(
  BuildContext context, {
  required List<OpenEntry> accounts,
}) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => SettingsPage(accounts: accounts),
    ),
  );
}

/// 设置：LLM（OpenAI 兼容 API + 默认扣款账户）与诊断日志开关。
/// 保存到本地配置文件（~/.master_bean/config.json、logging.json）。
/// 设置：自动保存、LLM（OpenAI 兼容 API + 默认扣款账户）、行情网关与诊断日志开关。
/// 保存到本地配置文件（~/.master_bean/save.json、config.json、quotes.json、logging.json）。
class SettingsPage extends StatefulWidget {
  final List<OpenEntry> accounts;

  const SettingsPage({super.key, required this.accounts});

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

      final logConfig =
          LogConfig(enabled: _loggingEnabled, directory: _logDirectory);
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
      ).save();
    } on Object catch (e) {
      // 某个配置写盘失败时也不能让页面卡死：提示错误后照常关闭设置页。
      // 图标用 onInverseSurface，深色主题下 SnackBar 背景偏亮也能看清。
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(Icons.error_outline,
                    size: 18,
                    color: Theme.of(context).colorScheme.onInverseSurface),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text('保存失败：$e')),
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
              Icon(Icons.check_circle,
                  size: 18,
                  color: Theme.of(context).colorScheme.onInverseSurface),
              const SizedBox(width: AppSpacing.sm),
              const Text('设置已保存'),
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
                tooltip: '放弃',
                onPressed: () => Navigator.pop(context),
              ),
              title: const Text('设置'),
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
                      top: BorderSide(color: AppTheme.colorsOf(context).border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const Key('llm_settings_save'),
                        onPressed: _save,
                        child: const Text('保存'),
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
                    Text('设置', style: theme.textTheme.titleLarge),
                    const SizedBox(height: AppSpacing.lg),
                    Flexible(child: SingleChildScrollView(child: form)),
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        FilledButton(
                          key: const Key('llm_settings_save'),
                          onPressed: _save,
                          child: const Text('保存'),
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
          title: Text('自动保存', style: theme.textTheme.titleMedium),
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
                        Text('改动后自动写入账本文件',
                            style: theme.textTheme.titleSmall),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '默认开启；记账、增删账户等操作后立即保存',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: AppTheme.colorsOf(context).muted),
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
                '自动保存需要有已保存的账本文件：新建未命名账本，或移动端'
                '通过系统选择器打开、尚未保存过的账本，仍需手动保存一次。',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: AppTheme.colorsOf(context).muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionCard(
          title:
              Text('LLM 服务（一句话记账）', style: theme.textTheme.titleMedium),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('llm_base_url'),
                controller: _baseUrl,
                decoration: const InputDecoration(
                  labelText: 'API 地址（OpenAI 兼容）',
                  hintText: 'https://api.openai.com/v1 或 http://localhost:11434/v1',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('llm_api_key'),
                controller: _apiKey,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'API Key（本地模型可留空）',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('llm_model'),
                controller: _model,
                decoration: const InputDecoration(
                  labelText: '模型名',
                  hintText: '如 gpt-4o-mini / deepseek-chat / qwen2.5',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('发送前隐藏金额',
                            style: theme.textTheme.titleSmall),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '默认开启；用占位符替代价格，LLM 返回后在本机还原。'
                          '遇到无法安全识别的金额时会暂停发送，由你选择修改描述'
                          '或仅本次发送原文。',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: AppTheme.colorsOf(context).muted),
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
          title: Text('默认扣款账户', style: theme.textTheme.titleMedium),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('一句话未指明付款账户时使用',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: AppTheme.colorsOf(context).muted)),
              const SizedBox(height: AppSpacing.sm),
              DropdownMenu<String?>(
                key: const Key('llm_default_payment'),
                expandedInsets: EdgeInsets.zero,
                initialSelection: _defaultPayment,
                label: const Text('默认扣款账户'),
                dropdownMenuEntries: [
                  const DropdownMenuEntry<String?>(
                      value: null, label: '未设置（优先银行卡，其次现金）'),
                  for (final a in widget.accounts)
                    DropdownMenuEntry<String?>(
                        value: a.account,
                        label: a.name == null
                            ? a.account
                            : '${a.name}（${a.account}）'),
                ],
                onSelected: (v) => setState(() => _defaultPayment = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionCard(
          title: Text('行情网关（批量更新净值）', style: theme.textTheme.titleMedium),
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
                        Text('启用联网获取行情', style: theme.textTheme.titleSmall),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '未开启或地址为空时，投资页不显示“从网络获取”按钮',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: AppTheme.colorsOf(context).muted),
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
                decoration: const InputDecoration(
                  labelText: '网关 API 地址',
                  hintText: 'https://quote.example.com',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('quote_gateway_api_key'),
                controller: _quoteApiKey,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'API Key（可空）'),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '只发送证券代码（如 SH-600519、FUND-000001），不上传账本或金额。'
                '获取后仅填充批量更新对话框，确认后才写入账本。',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: AppTheme.colorsOf(context).muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionCard(
          title: Text('诊断日志', style: theme.textTheme.titleMedium),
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
                        Text('启用本地日志',
                            style: theme.textTheme.titleSmall),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '记录 LLM 交互与账本关键操作，默认关闭',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: AppTheme.colorsOf(context).muted),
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
                '日志目录：${_logDirectory ?? LogConfig.defaultDirectory()}\n'
                '启用后按天写入 mbean-YYYY-MM-DD.log；不会记录 API Key。',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: AppTheme.colorsOf(context).muted),
              ),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('open_log_viewer'),
                  onPressed: () => showLogViewer(context),
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: const Text('查看日志'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          '配置文件：${LlmConfig.defaultConfigPath()}\n'
          '自动保存开关：${AutoSaveConfig.defaultConfigPath()}\n'
          'Key 以明文保存在本机，请注意安全。'
          '支持 OpenAI 兼容服务（DeepSeek、通义、Ollama 等）。',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: AppTheme.colorsOf(context).muted),
        ),
      ],
    );
  }
}