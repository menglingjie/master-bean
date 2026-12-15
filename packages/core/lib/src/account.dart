/// beancount 账户名（M1 简化规则，见 ADR-0002）。
final class Account {
  static const roots = ['Assets', 'Liabilities', 'Equity', 'Income', 'Expenses'];

  static final RegExp _component = RegExp(r'^[A-Z0-9][A-Za-z0-9-]*$');

  /// 单个账户路径段是否合法，供分级账户编辑器复用同一套规则。
  static bool isValidComponent(String component) =>
      _component.hasMatch(component);

  /// 至少两段（根账户:子账户），根账户必须是五大类之一。
  static bool isValid(String name) {
    final parts = name.split(':');
    if (parts.length < 2 || !roots.contains(parts.first)) return false;
    return parts.every(isValidComponent);
  }
}
