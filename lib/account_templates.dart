import 'package:master_bean_core/master_bean_core.dart';

/// 常用账户模板：仅用于新建账本初始化与"添加账户"对话框。
/// 别名（label）会以 `name` meta 写入账本 open 指令，之后完全以账本为准，
/// 用户可在账户页修改，不依赖本模板。新建账本时按创建时的界面语言选择别名
/// （英文界面写英文，中文界面保持中文，见 ADR-0022）。
class AccountTemplate {
  final String account;
  final String label;
  final String? labelEn;
  final String currency;

  const AccountTemplate(
    this.account,
    this.label, {
    this.labelEn,
    this.currency = 'CNY',
  });

  /// 按创建时语言返回写入账本的默认别名；未知语言回退中文。
  String labelFor(String? languageCode) =>
      DataLanguage.fromCode(languageCode).isEnglish
      ? (labelEn ?? label)
      : label;
}

const defaultAccountTemplates = [
  AccountTemplate('Assets:Cash', '现金', labelEn: 'Cash'),
  AccountTemplate('Assets:Bank', '银行卡', labelEn: 'Bank card'),
  AccountTemplate('Liabilities:CreditCard', '信用卡', labelEn: 'Credit card'),
  AccountTemplate('Expenses:Food', '餐饮', labelEn: 'Dining'),
  AccountTemplate('Expenses:Transport', '交通', labelEn: 'Transport'),
  AccountTemplate('Expenses:Shopping', '购物', labelEn: 'Shopping'),
  AccountTemplate('Expenses:Housing', '居住', labelEn: 'Housing'),
  AccountTemplate('Expenses:Entertainment', '娱乐', labelEn: 'Entertainment'),
  AccountTemplate('Income:Salary', '工资', labelEn: 'Salary'),
  AccountTemplate(
    'Equity:Opening-Balances',
    '期初余额',
    labelEn: 'Opening balance',
  ),
];

/// beancount 五种根账户的固定中文名称。
const accountRootLabels = {
  'Assets': '资产',
  'Liabilities': '负债',
  'Equity': '权益',
  'Income': '收入',
  'Expenses': '支出',
};

/// 添加/编辑账户时使用的二级分类。账户路径保存英文 segment，中文仅用于展示。
class AccountCategory {
  final String segment;
  final String label;

  const AccountCategory(this.segment, this.label);
}

/// 常用二级分类；用户也可以选择“自定义”，或继续添加三级及更深分类。
const accountCategoryPresets = <String, List<AccountCategory>>{
  'Assets': [
    AccountCategory('Cash', '现金'),
    AccountCategory('Bank', '银行账户'),
    AccountCategory('Receivables', '应收款'),
  ],
  'Liabilities': [
    AccountCategory('CreditCard', '信用卡'),
    AccountCategory('Loans', '贷款'),
    AccountCategory('Mortgage', '房屋贷款'),
    AccountCategory('Payables', '应付款'),
  ],
  'Equity': [
    AccountCategory('Opening-Balances', '期初余额'),
    AccountCategory('Balance-Adjustments', '余额调整'),
  ],
  'Income': [
    AccountCategory('Salary', '工资'),
    AccountCategory('Bonus', '奖金'),
    AccountCategory('Investments', '投资收益'),
    AccountCategory('Interest', '存款利息'),
    AccountCategory('Gifts', '礼金'),
    AccountCategory('Other', '其他收入'),
  ],
  'Expenses': [
    AccountCategory('Food', '餐饮'),
    AccountCategory('Transport', '交通'),
    AccountCategory('Shopping', '购物'),
    AccountCategory('Housing', '居住'),
    AccountCategory('Utilities', '水电燃气'),
    AccountCategory('Communication', '通讯'),
    AccountCategory('Education', '教育'),
    AccountCategory('Medical', '医疗'),
    AccountCategory('Entertainment', '娱乐'),
    AccountCategory('Travel', '旅行'),
    AccountCategory('Family', '家庭'),
    AccountCategory('Other', '其他支出'),
  ],
};

/// 下拉/列表显示文本：有别名显示 `别名（账户名）`，否则仅账户名。
String accountDisplay(OpenEntry entry) {
  final name = entry.name;
  return name == null || name.isEmpty
      ? entry.account
      : '$name（${entry.account}）';
}
