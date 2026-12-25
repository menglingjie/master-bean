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
};

/// 英文单复数形式：key 同 [enStrings]，value 为 `(单数, 复数)` 模板。
const Map<String, (String, String)> enPlurals = {};
