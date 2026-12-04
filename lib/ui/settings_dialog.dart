import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

/// LLM 设置：OpenAI 兼容 API，保存到本地配置文件
/// （~/.master_bean/config.json，Windows 为 %USERPROFILE%\.master_bean\）。
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key});

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  final _baseUrl = TextEditingController();
  final _apiKey = TextEditingController();
  final _model = TextEditingController();

  @override
  void initState() {
    super.initState();
    final config = LlmConfig.load();
    _baseUrl.text = config?.baseUrl ?? '';
    _apiKey.text = config?.apiKey ?? '';
    _model.text = config?.model ?? '';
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
    ).save();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('LLM 设置（一句话记账）'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('llm_base_url'),
                controller: _baseUrl,
                decoration: const InputDecoration(
                  labelText: 'API 地址（OpenAI 兼容）',
                  hintText: 'https://api.openai.com/v1 或 http://localhost:11434/v1',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('llm_api_key'),
                controller: _apiKey,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'API Key（本地模型可留空）',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('llm_model'),
                controller: _model,
                decoration: const InputDecoration(
                  labelText: '模型名',
                  hintText: '如 gpt-4o-mini / deepseek-chat / qwen2.5',
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '配置文件：${LlmConfig.defaultConfigPath()}\n'
                'Key 以明文保存在本机，请注意安全。'
                '支持 OpenAI 兼容服务（DeepSeek、通义、Ollama 等）。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('llm_settings_save'),
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
