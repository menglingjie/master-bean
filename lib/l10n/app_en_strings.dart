/// 英文界面文案表：key 为源码中的中文原文。
///
/// 新增界面文案时在源码写中文并在此补充对应英文；未收录的 key 会回退中文。
const Map<String, String> enStrings = {
  // 通用
  '保存': 'Save',
  '取消': 'Cancel',
  '放弃': 'Discard',
  '关闭': 'Close',
  '确定': 'OK',
  '删除': 'Delete',
  '编辑': 'Edit',
  '添加': 'Add',
  '完成': 'Done',
  '返回': 'Back',

  // 设置页：语言
  '语言': 'Language',
  '界面语言': 'Interface language',
  '跟随系统': 'Follow system',
  '简体中文': '简体中文',
  'English': 'English',
  '使用系统语言；不支持的语言回退中文。':
      'Use the system language; unsupported languages fall back to Chinese.',
  '自动保存': 'Auto-save',
  '设置': 'Settings',
  '设置已保存': 'Settings saved',
  '保存失败：{error}': 'Save failed: {error}',
  '改动后自动写入账本文件': 'Automatically write changes to the ledger file',
  '默认开启；记账、增删账户等操作后立即保存': 'Enabled by default; saves immediately after adding transactions or changing accounts',
  '自动保存需要有已保存的账本文件：新建未命名账本，或移动端通过系统选择器打开、尚未保存过的账本，仍需手动保存一次。': 'Auto-save requires a saved ledger file: new unnamed ledgers, or ledgers opened via the system picker on mobile without a save target, still need one manual save.',
  'LLM 服务（一句话记账）': 'LLM service (quick entry)',
  'API 地址（OpenAI 兼容）': 'API URL (OpenAI compatible)',
  'https://api.openai.com/v1、https://opencode.ai/zen/go/v1 或 http://localhost:11434/v1': 'https://api.openai.com/v1, https://opencode.ai/zen/go/v1, or http://localhost:11434/v1',
  'API Key（本地模型可留空）': 'API Key (optional for local models)',
  '模型名': 'Model name',
  '如 gpt-4o-mini / deepseek-chat / qwen2.5':
      'e.g. gpt-4o-mini / deepseek-chat / qwen2.5',
  '发送前隐藏金额': 'Hide amounts before sending',
  '默认开启；用占位符替代价格，LLM 返回后在本机还原。遇到无法安全识别的金额时会暂停发送，由你选择修改描述或仅本次发送原文。': 'Enabled by default; replaces prices with placeholders and restores them locally after the LLM responds. If an amount cannot be recognized safely, sending pauses so you can edit the text or send it as-is for this request only.',
  '默认扣款账户': 'Default payment account',
  '一句话未指明付款账户时使用': 'Used when quick entry does not specify a payment account',
  '选择默认扣款账户': 'Choose default payment account',
  '未设置（优先银行卡，其次现金）': 'Not set (prefer bank card, then cash)',
  '行情网关（批量更新净值）': 'Quote gateway (batch update NAV)',
  '启用联网获取行情': 'Enable online quotes',
  '未开启或地址为空时，投资页不显示“从网络获取”按钮': 'When disabled or the URL is empty, the Investments page hides the "Fetch online" button',
  '网关 API 地址': 'Gateway API URL',
  'API Key（可空）': 'API Key (optional)',
  '只发送证券代码（如 SH-600519、FUND-000001），不上传账本或金额。获取后仅填充批量更新对话框，确认后才写入账本。': 'Only security codes (e.g. SH-600519, FUND-000001) are sent; the ledger and amounts are not uploaded. Results only fill the batch update dialog and are written to the ledger after confirmation.',
  '启用本地日志': 'Enable local logs',
  '记录 LLM 交互与账本关键操作，默认关闭':
      'Records LLM interactions and key ledger operations; off by default',
  '日志目录：{dir}\n启用后按天写入 mbean-YYYY-MM-DD.log；不会记录 API Key。': 'Log directory: {dir}\nWhen enabled, writes mbean-YYYY-MM-DD.log daily; API keys are never logged.',
  '查看日志': 'View logs',
  '配置文件：{path}\nKey 以明文保存在本机，请注意安全。支持 OpenAI 兼容服务（DeepSeek、通义、Ollama 等）。': 'Config file: {path}\nAPI keys are stored locally in plain text; keep them safe. Supports OpenAI-compatible services (DeepSeek, Qwen, Ollama, etc.).',

  // 更新与日志页
  '发现新版本': 'New version available',
  '当前版本：{current}\n最新版本：{latest}':
      'Current version: {current}\nLatest version: {latest}',
  '发布说明': 'Release notes',
  '稍后': 'Later',
  '查看下载': 'View download',
  '更新净值/价格': 'Update NAV / prices',
  '价格日期': 'Price date',
  '获取中…': 'Fetching…',
  '从网络获取': 'Fetch online',
  '未获取到有效行情': 'No valid quotes received',
  '已获取 {success} 项，{failed} 项失败': 'Fetched {success}, {failed} failed',
  '获取行情失败：{error}': 'Failed to fetch quotes: {error}',
  '{name} 价格不能为空': '{name} price cannot be empty',
  '{name} 价格必须大于零': '{name} price must be greater than zero',
  '日期应为有效的 YYYY-MM-DD': 'Date must be a valid YYYY-MM-DD',
  '{commodity} · 暂无价格': '{commodity} · No price',
  '{commodity} · 上次 {price} {currency}（{date}）':
      '{commodity} · Last {price} {currency} ({date})',
  '网络 {date} · {source}': 'Online {date} · {source}',
  '网络 {date} · {source} · 数据可能过期': 'Online {date} · {source} · may be stale',
  '获取失败：{error}': 'Fetch failed: {error}',
  '最新净值': 'Latest NAV',
  '最新价格': 'Latest price',
  '删除全部日志': 'Delete all logs',
  '确定删除全部 {n} 个日志文件吗？此操作不可撤销。':
      'Delete all {n} log files? This cannot be undone.',
  '确定删除 {file} 吗？此操作不可撤销。': 'Delete {file}? This cannot be undone.',
  '刷新': 'Refresh',
  '删除全部': 'Delete all',
  '诊断日志': 'Diagnostic logs',
  '目录：{directory}': 'Directory: {directory}',
  '读取日志目录失败': 'Failed to read log directory',
  '暂无日志文件。\n可在设置中开启「启用本地日志」。':
      'No log files.\nEnable "Local logging" in Settings.',
  '删除日志文件': 'Delete log file',
  '格式化视图': 'Formatted view',
  '原始视图': 'Raw view',
  '读取文件失败：{error}': 'Failed to read file: {error}',
  '该日志文件为空': 'This log file is empty',
};

/// 英文单复数形式：key 同 [enStrings]，value 为 `(单数, 复数)` 模板。
const Map<String, (String, String)> enPlurals = {
  '已获取 {n} 项': ('Fetched {n} quote', 'Fetched {n} quotes'),
};
