# master_bean_core

MasterBean 账本核心库（纯 Dart，不依赖 Flutter）。

## 功能（M1）

- `Decimal`：BigInt 精确十进制金额，无浮点误差
- `Account` / `Amount`：beancount 账户名与货币代码校验
- `Transaction` / `Posting`：交易模型，`checkBalance` 复式平衡校验，`autoBalance` 自动补全唯一空 posting（单币种）
- `LedgerDocument`：beancount 子集解析（open/close/commodity/balance/txn），所有条目保留原始行，`toText()` 无损 round-trip；未识别指令按 `RawEntry` 原样保留
- `appendTransaction`：校验账户与日期、自动平衡、追加到账本末尾，文件始终以换行结尾；交易头固定写 `"收款方" "摘要"` 两个字符串，收款方为空时写空串占位

兼容范围与无损策略见根目录 `docs/adr/0002-beancount-subset.md`。

## 使用

```dart
import 'package:master_bean_core/master_bean_core.dart';

final doc = LedgerDocument.parse(text);
doc.appendTransaction(Transaction(
  date: '2026-12-04',
  narration: '午餐',
  postings: [
    Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
    const Posting('Assets:Bank:ICBC'), // 金额留空，自动补全 -35 CNY
  ],
));
print(doc.toText());
```

## 测试

```bash
dart test      # 23 个单元测试
dart analyze
```
