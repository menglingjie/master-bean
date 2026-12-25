import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import 'theme.dart';
import 'widgets/empty_state.dart';

/// 打开日志查看页：列出本地日志文件，支持查看与删除。
///
/// 日志文件位于应用自己的目录（移动端在沙盒内，普通文件管理器不可见），
/// 因此在 App 内直接读取，无需 root / adb。
Future<void> showLogViewer(BuildContext context) {
  return Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const LogViewerPage()));
}

class LogViewerPage extends StatefulWidget {
  const LogViewerPage({super.key});

  @override
  State<LogViewerPage> createState() => _LogViewerPageState();
}

class _LogViewerPageState extends State<LogViewerPage> {
  late List<File> _files;
  bool _loadFailed = false;

  String get _directory => AppLogger.instance.directory;

  @override
  void initState() {
    super.initState();
    _files = _listLogFiles();
  }

  List<File> _listLogFiles() {
    try {
      final dir = Directory(_directory);
      if (!dir.existsSync()) return const [];
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.log'))
          .toList();
      // 文件名形如 mbean-YYYY-MM-DD.log，按文件名倒序即最新在前。
      files.sort((a, b) => b.path.compareTo(a.path));
      return files;
    } on Object {
      _loadFailed = true;
      return const [];
    }
  }

  void _refresh() => setState(() {
    _loadFailed = false;
    _files = _listLogFiles();
  });

  Future<void> _deleteAll() async {
    if (_files.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('删除全部日志')),
        content: Text(
          context.tf('确定删除全部 {n} 个日志文件吗？此操作不可撤销。', {'n': _files.length}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('删除')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    for (final f in _files) {
      try {
        f.deleteSync();
      } on Object {
        // 单个文件删除失败不影响其余。
      }
    }
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('诊断日志')),
        actions: [
          IconButton(
            tooltip: context.tr('刷新'),
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
          if (_files.isNotEmpty)
            IconButton(
              key: const Key('log_delete_all'),
              tooltip: context.tr('删除全部'),
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _deleteAll,
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  context.tf('目录：{directory}', {'directory': _directory}),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
                ),
              ),
            ),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loadFailed) {
      return EmptyState(
        icon: Icons.error_outline,
        message: context.tr('读取日志目录失败'),
      );
    }
    if (_files.isEmpty) {
      return EmptyState(
        icon: Icons.receipt_long_outlined,
        message: context.tr('暂无日志文件。\n可在设置中开启「启用本地日志」。'),
        actionLabel: context.tr('刷新'),
        onAction: _refresh,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      itemCount: _files.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) => _LogFileTile(
        key: Key('log_file_${_fileName(_files[index])}'),
        file: _files[index],
        onChanged: _refresh,
      ),
    );
  }
}

String _fileName(File file) {
  final p = file.path;
  final sep = p.lastIndexOf(Platform.pathSeparator);
  return sep < 0 ? p : p.substring(sep + 1);
}

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  return '${(kb / 1024).toStringAsFixed(1)} MB';
}

/// 单个日志文件条目：日期/大小 + 查看/删除。
class _LogFileTile extends StatefulWidget {
  final File file;
  final VoidCallback onChanged;

  const _LogFileTile({super.key, required this.file, required this.onChanged});

  @override
  State<_LogFileTile> createState() => _LogFileTileState();
}

class _LogFileTileState extends State<_LogFileTile> {
  void _open() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            LogFilePage(file: widget.file, onDelete: widget.onChanged),
      ),
    );
    widget.onChanged();
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('删除日志文件')),
        content: Text(
          context.tf('确定删除 {file} 吗？此操作不可撤销。', {
            'file': _fileName(widget.file),
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('删除')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      widget.file.deleteSync();
    } on Object {
      // 忽略删除失败
    }
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.colorsOf(context);
    int size = 0;
    try {
      size = widget.file.lengthSync();
    } on Object {
      // 忽略
    }
    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: const Icon(Icons.description_outlined),
        title: Text(_fileName(widget.file)),
        subtitle: Text(_formatSize(size)),
        onTap: _open,
        trailing: IconButton(
          key: const Key('log_file_delete'),
          tooltip: context.tr('删除'),
          icon: Icon(Icons.delete_outline, color: colors.expense),
          onPressed: _delete,
        ),
      ),
    );
  }
}

/// 单条日志记录（已解析的 JSON 行）。
class _LogRecord {
  final String time;
  final String level;
  final String category;
  final Map<String, dynamic> json;

  const _LogRecord({
    required this.time,
    required this.level,
    required this.category,
    required this.json,
  });
}

/// 日志文件内容页：按行解析 JSON，逐条展示时间、级别、类别与数据。
class LogFilePage extends StatefulWidget {
  final File file;
  final VoidCallback onDelete;

  const LogFilePage({super.key, required this.file, required this.onDelete});

  @override
  State<LogFilePage> createState() => _LogFilePageState();
}

class _LogFilePageState extends State<LogFilePage> {
  late List<_LogRecord> _records;
  late String? _readError;
  bool _showRaw = false;

  @override
  void initState() {
    super.initState();
    _readError = null;
    _records = _read();
  }

  List<_LogRecord> _read() {
    try {
      final lines = widget.file.readAsLinesSync();
      final records = <_LogRecord>[];
      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        Map<String, dynamic> json;
        try {
          json = jsonDecode(line) as Map<String, dynamic>;
        } on Object {
          json = {'_raw': line};
        }
        records.add(
          _LogRecord(
            time: (json['time'] as String?) ?? '',
            level: (json['level'] as String?) ?? 'info',
            category: (json['category'] as String?) ?? '',
            json: json,
          ),
        );
      }
      return records;
    } on Object catch (e) {
      _readError = e.toString();
      return const [];
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('删除日志文件')),
        content: Text(
          context.tf('确定删除 {file} 吗？此操作不可撤销。', {
            'file': _fileName(widget.file),
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('删除')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      widget.file.deleteSync();
    } on Object {
      // 忽略
    }
    widget.onDelete();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_fileName(widget.file)),
        actions: [
          IconButton(
            key: const Key('log_toggle_raw'),
            tooltip: _showRaw ? context.tr('格式化视图') : context.tr('原始视图'),
            icon: Icon(_showRaw ? Icons.view_list_outlined : Icons.code),
            onPressed: () => setState(() => _showRaw = !_showRaw),
          ),
          IconButton(
            key: const Key('log_file_delete_detail'),
            tooltip: context.tr('删除'),
            icon: const Icon(Icons.delete_outline),
            onPressed: _delete,
          ),
        ],
      ),
      body: SafeArea(top: false, child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    if (_readError != null) {
      return EmptyState(
        icon: Icons.error_outline,
        message: context.tf('读取文件失败：{error}', {'error': _readError}),
      );
    }
    if (_records.isEmpty) {
      return EmptyState(icon: Icons.notes, message: context.tr('该日志文件为空'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: _records.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) => _showRaw
          ? SelectableText(
              jsonEncode(_records[index].json),
              style: theme.textTheme.bodySmall,
            )
          : _LogRecordTile(record: _records[index]),
    );
  }
}

Color _levelColor(BuildContext context, String level) {
  final colors = AppTheme.colorsOf(context);
  switch (level) {
    case 'error':
      return colors.expense;
    case 'warn':
      return const Color(0xFFD97706);
    default:
      return colors.muted;
  }
}

class _LogRecordTile extends StatelessWidget {
  final _LogRecord record;

  const _LogRecordTile({required this.record});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final data = Map<String, dynamic>.from(record.json)
      ..remove('time')
      ..remove('level')
      ..remove('category');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: _levelColor(
                    context,
                    record.level,
                  ).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                ),
                child: Text(
                  record.level.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: _levelColor(context, record.level),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  record.category,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                _formatTime(record.time),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
            ],
          ),
          if (data.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            SelectableText(
              const JsonEncoder.withIndent('  ').convert(data),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.muted,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// ISO 时间 → `HH:mm:ss`（展示用，省略日期）。
String _formatTime(String iso) {
  if (iso.isEmpty) return '';
  final t = iso.indexOf('T');
  if (t < 0 || iso.length < t + 9) return iso;
  return iso.substring(t + 1, t + 9);
}
