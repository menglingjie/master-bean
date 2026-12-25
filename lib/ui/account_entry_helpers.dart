import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import '../l10n/error_l10n.dart';
import '../ledger_controller.dart';
import 'accounts_page.dart';

/// 打开“添加账户”对话框，用户确认后立即写入账本并返回新增账户路径。
///
/// 取消或写入失败时返回 null；失败通过 SnackBar 提示，不关闭调用方界面。
Future<String?> showAddAccountAndCreate(
  BuildContext context, {
  required LedgerController controller,
  String? initialAccount,
  String? initialName,
  String? initialCurrency,
  String? initialDate,
  bool suggestedByAi = false,
}) async {
  final result = await showDialog<(String, String, String, String?)>(
    context: context,
    builder: (_) => AddAccountDialog(
      accounts: controller.accounts,
      initialAccount: initialAccount ?? 'Assets:Cash',
      initialName: initialName,
      initialCurrency: initialCurrency ?? 'CNY',
      initialDate: initialDate ?? LedgerController.today(),
      suggestedByAi: suggestedByAi,
    ),
  );
  if (result == null || !context.mounted) return null;
  try {
    controller.addAccount(
      date: result.$1,
      account: result.$2,
      currencies: [result.$3],
      name: result.$4,
    );
    return result.$2;
  } on Object catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tf('添加账户失败: {error}', {'error': context.localizeError(e)}),
          ),
        ),
      );
    }
    return null;
  }
}

/// LLM 建议新账户时使用的币种：优先采用建议值，其次沿用该账户在草稿中的金额币种。
String suggestedAccountCurrency(
  NewAccountSuggestion suggestion,
  Transaction draft,
) {
  final suggested = suggestion.currency?.trim();
  if (suggested != null && suggested.isNotEmpty) return suggested;
  for (final posting in draft.postings) {
    if (posting.account == suggestion.account && posting.amount != null) {
      return posting.amount!.currency;
    }
  }
  return 'CNY';
}

/// 用户可能修改了 AI 建议的账户路径；把草稿中对该路径的引用同步到实际新增账户。
Transaction remapDraftAccount(
  Transaction draft, {
  required String from,
  required String to,
}) {
  if (from == to) return draft;
  return Transaction(
    date: draft.date,
    payee: draft.payee,
    narration: draft.narration,
    postings: [
      for (final posting in draft.postings)
        if (posting.account == from)
          Posting(to, posting.amount, posting.cost, posting.price)
        else
          posting,
    ],
  );
}
