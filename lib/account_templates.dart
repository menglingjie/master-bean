import 'package:master_bean_core/master_bean_core.dart';

/// 常用账户模板：仅用于新建账本初始化与"添加账户"对话框。
/// 别名（label）会以 `name` meta 写入账本 open 指令，之后完全以账本为准，
/// 用户可在账户页修改，不依赖本模板。
class AccountTemplate {
  final String account;
  final String label;
  final String currency;

  const AccountTemplate(this.account, this.label, {this.currency = 'CNY'});
}

const defaultAccountTemplates = [
  AccountTemplate('Assets:Cash', '现金'),
  AccountTemplate('Assets:Bank', '银行卡'),
  AccountTemplate('Liabilities:CreditCard', '信用卡'),
  AccountTemplate('Expenses:Food', '餐饮'),
  AccountTemplate('Expenses:Transport', '交通'),
  AccountTemplate('Expenses:Shopping', '购物'),
  AccountTemplate('Expenses:Housing', '居住'),
  AccountTemplate('Expenses:Entertainment', '娱乐'),
  AccountTemplate('Income:Salary', '工资'),
  AccountTemplate('Equity:Opening-Balances', '期初余额'),
];

/// 下拉/列表显示文本：有别名显示 `别名（账户名）`，否则仅账户名。
String accountDisplay(OpenEntry entry) {
  final name = entry.name;
  return name == null || name.isEmpty
      ? entry.account
      : '$name（${entry.account}）';
}
