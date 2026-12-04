import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

/// 一句话记账输入框：调用 LLM 生成交易草稿并返回（由调用方打开编辑器）。
/// [parser] 可注入自定义解析函数（测试用），默认走 LlmConfig + LlmClient。
class LlmEntryDialog extends StatefulWidget {
  final List<OpenEntry> accounts;
  final Future<Transaction> Function(String input)? parser;

  const LlmEntryDialog({super.key, required this.accounts, this.parser});

  @override
  State<LlmEntryDialog> createState() => _LlmEntryDialogState();
}

class _LlmEntryDialogState extends State<LlmEntryDialog> {
  final _input = TextEditingController();
  bool _busy = false;
  String? _error;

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
      final parser = widget.parser ?? _defaultParser;
      final txn = await parser(text);
      if (!mounted) return;
      Navigator.pop(context, txn);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    }
  }

  Future<Transaction> _defaultParser(String input) async {
    final config = LlmConfig.load();
    if (config == null) {
      throw StateError('未配置 LLM，请先在设置中填写 API 地址与模型');
    }
    return LlmClient(config)
        .parseEntry(input, accounts: widget.accounts);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('一句话记账'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('llm_input'),
              controller: _input,
              autofocus: true,
              enabled: !_busy,
              decoration: const InputDecoration(
                hintText: '如：午饭 35 元 / 昨天打车 12.5 / 工资 20000',
                labelText: '用自然语言描述这笔账',
              ),
              onSubmitted: (_) => _generate(),
            ),
            const SizedBox(height: 12),
            if (_busy)
              const Row(children: [
                SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 8),
                Text('正在请 LLM 生成…'),
              ]),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 13)),
              ),
            if (!_busy && _error == null)
              Text('生成后会进入记账页面，确认或修改后再保存。',
                  style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          key: const Key('llm_generate'),
          onPressed: _busy ? null : _generate,
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('生成'),
        ),
      ],
    );
  }
}
