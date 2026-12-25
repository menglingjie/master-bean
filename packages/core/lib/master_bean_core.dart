/// MasterBean 账本核心：beancount 子集解析、复式校验、无损保存。
///
/// 纯 Dart，不依赖 Flutter。兼容范围见 docs/adr/0002-beancount-subset.md。
library;

export 'src/account.dart';
export 'src/app_config.dart';
export 'src/amount.dart';
export 'src/autosave.dart';
export 'src/balance_adjustment.dart';
export 'src/beancount_string.dart';
export 'src/data_language.dart';
export 'src/decimal.dart';
export 'src/document.dart';
export 'src/entries.dart';
export 'src/equity_accounts.dart';
export 'src/errors.dart';
export 'src/formatter.dart';
export 'src/investment.dart';
export 'src/investment_config.dart';
export 'src/iso_date.dart';
export 'src/llm.dart';
export 'src/llm_amount_mask.dart';
export 'src/locale_config.dart';
export 'src/logging.dart';
export 'src/price.dart';
export 'src/quote_gateway.dart';
export 'src/report.dart';
export 'src/transaction.dart';
