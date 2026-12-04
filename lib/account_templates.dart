/// 常用账户模板：中文标签 ↔ beancount 账户名。
class AccountTemplate {
  final String account;
  final String label;
  final String currency;

  const AccountTemplate(this.account, this.label,
      {this.currency = 'CNY'});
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

/// 账户的中文标签，无模板对应时返回 null。
String? accountLabel(String account) {
  for (final t in defaultAccountTemplates) {
    if (t.account == account) return t.label;
  }
  return null;
}

/// 下拉显示文本：`餐饮（Expenses:Food）`，无标签时仅账户名。
String accountDisplay(String account) {
  final label = accountLabel(account);
  return label == null ? account : '$label（$account）';
}
