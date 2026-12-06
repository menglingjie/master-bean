import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'theme.dart';
import 'widgets/section_card.dart';

/// 打开 LLM 设置页（UI-2026-12-06 §6.6）：紧凑屏全屏页，中/大屏对话框。
/// 保存成功返回 true（调用方弹 SnackBar 提示）。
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

/// LLM 设置：OpenAI 兼容 API + 默认扣款账户。
/// 保存到本地配置文件（~/.master_bean/config.json，Windows 为 %USERPROFILE%\.master_bean\）。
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
  String? _defaultPayment;

  @override
  void initState() {
    super.initState();
    final config = LlmConfig.load();
    _baseUrl.text = config?.baseUrl ?? '';
    _apiKey.text = config?.apiKey ?? '';
    _model.text = config?.model ?? '';
    _defaultPayment = config?.defaultPaymentAccount;
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    super.dispose();
  }

  void _save() {
    LlmConfig(
      baseUrl: _baseUrl.text.trim(),
      apiKey: _apiKey.text.trim(),
      model: _model.text.trim(),
      defaultPaymentAccount: _defaultPayment,
    ).save();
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
              title: const Text('LLM 设置'),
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
                    Text('LLM 设置（一句话记账）',
                        style: theme.textTheme.titleLarge),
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
          title: Text('服务', style: theme.textTheme.titleMedium),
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
        Text(
          '配置文件：${LlmConfig.defaultConfigPath()}\n'
          'Key 以明文保存在本机，请注意安全。'
          '支持 OpenAI 兼容服务（DeepSeek、通义、Ollama 等）。',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: AppTheme.colorsOf(context).muted),
        ),
      ],
    );
  }
}