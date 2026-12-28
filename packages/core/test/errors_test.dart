import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

Object captureError(void Function() action) {
  try {
    action();
  } on Object catch (error) {
    return error;
  }
  fail('expected an error to be thrown');
}

void main() {
  group('CoreError 结构化错误码与中英文模板', () {
    test('按错误码与参数格式化中英文文案', () {
      const error = CoreError(CoreErrorCode.invalidDate, {
        'date': '2026-01-02',
      });
      expect(error.code, CoreErrorCode.invalidDate);
      expect(error.params['date'], '2026-01-02');
      expect(error.zhMessage, '非法日期: 2026-01-02');
      expect(error.enMessage, 'Invalid date: 2026-01-02');
      expect(error.messageIn(DataLanguage.zh), '非法日期: 2026-01-02');
      expect(error.messageIn(DataLanguage.en), 'Invalid date: 2026-01-02');
      expect(error.messageForLanguageCode('en-US'), 'Invalid date: 2026-01-02');
      expect(error.messageForLanguageCode('zh-CN'), '非法日期: 2026-01-02');
      expect(error.messageForLanguageCode(null), '非法日期: 2026-01-02');
      expect(error.toString(), '非法日期: 2026-01-02');
    });

    test('多参数错误与持仓警告模板', () {
      const sell = CoreError(CoreErrorCode.insufficientUnitsToSell, {
        'available': '2',
        'requested': '5',
      });
      expect(sell.zhMessage, '可卖份额不足：当前 2，尝试卖出 5');
      expect(
        sell.enMessage,
        'Insufficient units to sell: available 2, trying to sell 5',
      );

      const warning = CoreError(CoreErrorCode.holdingSaleCostCurrencyMismatch, {
        'date': '2026-02-01',
        'account': 'Assets:Investments:IB:AAPL',
        'currency': 'CNY',
      });
      expect(
        warning.zhMessage,
        '2026-02-01 Assets:Investments:IB:AAPL 卖出/转出成本币种 CNY '
        '与现有持仓批次币种不一致，未扣减持仓或计算已实现收益',
      );
      expect(
        warning.enMessage,
        '2026-02-01 Assets:Investments:IB:AAPL sell/transfer cost currency CNY '
        'differs from existing lot currencies; holdings were not reduced and '
        'realized P&L was not calculated',
      );
    });

    test('所有错误码均有非空中英文模板', () {
      for (final code in CoreErrorCode.values) {
        final error = CoreError(code);
        expect(error.zhMessage, isNotEmpty, reason: '${code.name}.zh');
        expect(error.enMessage, isNotEmpty, reason: '${code.name}.en');
      }
    });

    test('LLM 未配置与英文脱敏错误具有中英文结构化文案', () {
      const notConfigured = CoreError(CoreErrorCode.llmNotConfigured);
      expect(notConfigured.zhMessage, '未配置 LLM，请先在设置中填写 API 地址与模型');
      expect(
        notConfigured.enMessage,
        'LLM is not configured. Set the API URL and model in Settings first.',
      );

      final issue = LlmAmountMasker.mask('salary 2k').issues.single;
      expect(issue.error?.code, CoreErrorCode.maskUnsupportedLetterAfterNumber);
      expect(
        formatCoreError(issue.error!, language: DataLanguage.en),
        'Letter "k" after a number is not supported for conversion',
      );
      expect(issue.localizedMessage(DataLanguage.zh), '数字后的字母“k”暂不支持自动换算');

      final maskError = LlmAmountMaskingException(
        LlmAmountMasker.mask('salary 2k and bonus 1e3 USD').issues,
      );
      expect(maskError.messageIn(DataLanguage.en), contains('; '));
      expect(maskError.messageIn(DataLanguage.en), contains('Letter "k"'));
      expect(
        maskError.messageIn(DataLanguage.en),
        contains('Number "1e3" uses notation that is not supported'),
      );
      expect(maskError.toString(), startsWith('金额脱敏未完成: '));
    });
  });

  group('结构化异常保留既有异常类型与兼容文案', () {
    test('文档校验错误同时是 ArgumentError 与 CoreStructuredError', () {
      final doc = LedgerDocument.parse('');
      final error = captureError(
        () => doc.appendTransaction(
          Transaction(
            date: '01/02',
            postings: [
              Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
              const Posting('Assets:Bank'),
            ],
          ),
        ),
      );
      expect(error, isA<ArgumentError>());
      expect(error, isA<CoreStructuredError>());
      final structured = error as CoreStructuredError;
      expect(structured.coreError.code, CoreErrorCode.invalidDate);
      expect(structured.coreError.params['date'], '01/02');
      expect((error as ArgumentError).message, '非法日期: 01/02');
      expect(
        formatCoreError(error, language: DataLanguage.en),
        'Invalid date: 01/02',
      );
    });

    test('posting 金额币种错误保留旧 String API 与结构化参数', () {
      final emptyPosting = Posting(
        'Expenses:Food',
        Amount(Decimal.parse('35'), ''),
      );
      expect(
        postingAmountCurrencyError(emptyPosting),
        '非法金额币种: 空字符串（账户 Expenses:Food）',
      );
      final emptyError = postingAmountCurrencyCoreError(emptyPosting)!;
      expect(emptyError.code, CoreErrorCode.invalidAmountCurrencyEmpty);
      expect(emptyError.params['account'], 'Expenses:Food');
      expect(
        emptyError.enMessage,
        'Invalid amount currency: empty string (account Expenses:Food)',
      );

      final valuePosting = Posting(
        'Expenses:Food',
        Amount(Decimal.parse('35'), 'cny'),
      );
      expect(
        postingAmountCurrencyError(valuePosting),
        '非法金额币种: "cny"（账户 Expenses:Food）',
      );
      final valueError = postingAmountCurrencyCoreError(valuePosting)!;
      expect(valueError.code, CoreErrorCode.invalidAmountCurrency);
      expect(valueError.params['currency'], 'cny');
      expect(
        valueError.enMessage,
        'Invalid amount currency: "cny" (account Expenses:Food)',
      );

      final error = captureError(
        () => LedgerDocument.parse('').appendTransaction(
          Transaction(
            date: '2026-01-02',
            postings: [valuePosting, const Posting('Assets:Bank')],
          ),
        ),
      );
      expect(error, isA<ArgumentError>());
      expect(error, isA<CoreStructuredError>());
      expect(
        (error as CoreStructuredError).coreError.code,
        CoreErrorCode.invalidAmountCurrency,
      );
    });

    test('StateError 子类用于余额调整、投资与自动平衡校验', () {
      final doc = LedgerDocument.parse('2026-01-01 open Assets:Bank CNY\n');
      final error = captureError(
        () => buildBalanceAdjustment(
          doc: doc,
          account: 'Assets:Bank',
          date: '2026-01-02',
          actualAmounts: {'CNY': Decimal.fromInt(0)},
        ),
      );
      expect(error, isA<StateError>());
      expect(error, isA<CoreStructuredError>());
      expect(
        (error as CoreStructuredError).coreError.code,
        CoreErrorCode.balanceMatchesNoAdjustment,
      );
      expect((error as StateError).message, '账面与实际一致，无需调整');
      expect(
        formatCoreError(error, language: DataLanguage.en),
        'Book balance matches the actual balance; no adjustment needed',
      );

      final autoError = captureError(
        () => autoBalance(
          Transaction(
            date: '2026-01-02',
            postings: [
              Posting('Expenses:Food', Amount(Decimal.fromInt(35), 'CNY')),
              Posting('Assets:Bank', Amount(Decimal.fromInt(-30), 'CNY')),
            ],
          ),
        ),
      );
      expect(autoError, isA<StateError>());
      expect(
        (autoError as CoreStructuredError).coreError.code,
        CoreErrorCode.autoBalanceNeedsOneEmptyPosting,
      );
      expect(
        formatCoreError(autoError, language: DataLanguage.en),
        'Auto-balance requires exactly one posting with an empty amount',
      );
    });

    test('FormatException 子类用于 Decimal 与 LLM 解析错误', () {
      final parseError = captureError(() => Decimal.parse('abc'));
      expect(parseError, isA<FormatException>());
      expect(parseError, isA<CoreStructuredError>());
      final parsed = parseError as CoreStructuredError;
      expect(parsed.coreError.code, CoreErrorCode.invalidNumber);
      expect(parsed.coreError.params['input'], 'abc');
      expect((parseError as FormatException).message, '不是合法数字: abc');
      expect(
        formatCoreError(parseError, language: DataLanguage.en),
        'Not a valid number: abc',
      );

      final llmError = captureError(
        () => LlmClient.parseDraft(
          '无法解析',
          accounts: const [],
          currency: 'CNY',
          today: '2026-12-04',
        ),
      );
      expect(llmError, isA<FormatException>());
      expect(
        (llmError as CoreStructuredError).coreError.code,
        CoreErrorCode.llmNoJsonObject,
      );
      expect((llmError as FormatException).message, 'LLM 输出中未找到 JSON 对象');
      expect(
        formatCoreError(llmError, language: DataLanguage.en),
        'No JSON object found in LLM output',
      );
    });

    test('Decimal 参数校验保留 ArgumentError.value 语义', () {
      final error = captureError(
        () => Decimal.fromInt(1).divide(Decimal.fromInt(2), scale: -1),
      );
      expect(error, isA<ArgumentError>());
      final argumentError = error as ArgumentError;
      expect(argumentError.name, 'scale');
      expect(argumentError.invalidValue, -1);
      expect(argumentError.message, '不能为负数');
      expect(
        (error as CoreStructuredError).coreError.code,
        CoreErrorCode.cannotBeNegative,
      );
      expect(
        formatCoreError(error, language: DataLanguage.en),
        'Cannot be negative',
      );
    });

    test('投资错误与可卖份额不足参数化本地化', () {
      final buyError = captureError(
        () => planBuy(
          date: '2026-01-02',
          securityAccount: 'Assets:Investments:IB:AAPL',
          cashAccount: 'Assets:Investments:IB:Cash',
          feeAccount: 'Expenses:Investments:Fees',
          commodity: 'AAPL',
          units: Decimal.fromInt(0),
          price: Decimal.fromInt(100),
          currency: 'CNY',
        ),
      );
      expect(buyError, isA<ArgumentError>());
      expect(
        (buyError as CoreStructuredError).coreError.code,
        CoreErrorCode.buyUnitsMustBePositive,
      );
      expect(
        formatCoreError(buyError, language: DataLanguage.en),
        'Buy units must be greater than zero',
      );

      final doc = LedgerDocument.parse(
        '2026-01-01 * "买入"\n'
        '  Assets:Investments:IB:AAPL  2 AAPL {100 CNY}\n'
        '  Assets:Cash  -200 CNY\n',
      );
      final sellError = captureError(
        () => planSell(
          doc,
          date: '2026-02-01',
          securityAccount: 'Assets:Investments:IB:AAPL',
          commodity: 'AAPL',
          cashAccount: 'Assets:Cash',
          feeAccount: 'Expenses:Investments:Fees',
          gainAccount: 'Income:Investments:Gains',
          units: Decimal.fromInt(5),
          price: Decimal.fromInt(120),
          currency: 'CNY',
        ),
      );
      expect(sellError, isA<StateError>());
      final structured = sellError as CoreStructuredError;
      expect(structured.coreError.code, CoreErrorCode.insufficientUnitsToSell);
      expect(structured.coreError.params['available'], '2');
      expect(structured.coreError.params['requested'], '5');
      expect((sellError as StateError).message, '可卖份额不足：当前 2，尝试卖出 5');
      expect(
        formatCoreError(sellError, language: DataLanguage.en),
        'Insufficient units to sell: available 2, trying to sell 5',
      );
    });
  });

  group('持仓警告、行情网关与金额脱敏结构化', () {
    test('InvestmentReport 暴露结构化警告并保留中文 warnings 兼容', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "美元买入"\n'
        '  Assets:Investments:IB:AAPL  10 AAPL {100 USD}\n'
        '  Assets:Cash  -1000 USD\n'
        '2026-02-01 * "错误币种卖出"\n'
        '  Assets:Investments:IB:AAPL  -5 AAPL {100 CNY} @ 120 CNY\n'
        '  Assets:Cash  600 CNY\n'
        '  Income:Investments:Gains  -100 CNY\n',
      );
      final report = InvestmentReport.build(doc);
      expect(report.warningDetails, hasLength(1));
      final warning = report.warningDetails.single;
      expect(warning.code, CoreErrorCode.holdingSaleCostCurrencyMismatch);
      expect(warning.params['account'], 'Assets:Investments:IB:AAPL');
      expect(warning.params['currency'], 'CNY');
      expect(report.warnings.single, warning.zhMessage);
      expect(report.warnings.single, contains('成本币种'));
      expect(
        warning.enMessage,
        contains('sell/transfer cost currency CNY differs'),
      );
    });

    test('QuoteGatewayException 结构化错误与旧构造回退', () {
      const structured = QuoteGatewayException.fromCore(
        CoreError(CoreErrorCode.quoteGatewayRequestFailed),
        statusCode: 502,
      );
      expect(structured, isA<QuoteGatewayException>());
      expect(structured, isA<CoreStructuredError>());
      expect(
        structured.coreError.code,
        CoreErrorCode.quoteGatewayRequestFailed,
      );
      expect(structured.message, '行情网关请求失败');
      expect(structured.toString(), '行情网关请求失败 (HTTP 502)');
      expect(
        formatCoreError(structured, language: DataLanguage.en),
        'Quote gateway request failed (HTTP 502)',
      );

      const withDetail = QuoteGatewayException.fromCore(
        CoreError(CoreErrorCode.quoteGatewayRequestFailedWithDetail, {
          'detail': 'Invalid HK symbol: HK-1810',
        }),
        statusCode: 400,
      );
      expect(
        formatCoreError(withDetail, language: DataLanguage.en),
        'Quote gateway request failed: Invalid HK symbol: HK-1810 (HTTP 400)',
      );

      const legacy = QuoteGatewayException('旧行情错误', statusCode: 500);
      expect(legacy.coreError.code, CoreErrorCode.rawMessage);
      expect(legacy.message, '旧行情错误');
      expect(legacy.toString(), '旧行情错误 (HTTP 500)');
      expect(
        formatCoreError(legacy, language: DataLanguage.en),
        '旧行情错误 (HTTP 500)',
      );
    });

    test('LlmMaskIssue 通过结构化错误码本地化，旧 message 构造回退原文', () {
      final masked = LlmAmountMasker.mask('工资 2 万元');
      final issue = masked.issues.firstWhere((issue) => issue.snippet == '2万');
      expect(issue.kind, LlmMaskIssueKind.unsupportedAmountUnit);
      expect(issue.snippet, '2万');
      expect(issue.error?.code, CoreErrorCode.maskUnsupportedAmountNotation);
      expect(issue.message, '金额写法“2万”暂不支持自动还原');
      expect(
        issue.localizedMessage(DataLanguage.en),
        'Amount "2万" is not supported for restoration',
      );

      final chinese = LlmAmountMasker.mask('午饭三十五元').issues.single;
      expect(chinese.error?.code, CoreErrorCode.maskChineseAmountUnsupported);
      expect(
        chinese.localizedMessage(DataLanguage.en),
        'Chinese amount "三十五元" is not supported for automatic masking',
      );

      const legacy = LlmMaskIssue(
        kind: LlmMaskIssueKind.unsupportedAmountUnit,
        snippet: '2万',
        message: '金额写法“2万”暂不支持自动还原',
      );
      expect(legacy.message, '金额写法“2万”暂不支持自动还原');
      expect(legacy.localizedMessage(DataLanguage.en), '金额写法“2万”暂不支持自动还原');
    });

    test('LlmAmountMaskingException 按语言组合结构化 issues 文案', () {
      final issues = LlmAmountMasker.mask('工资 2 万元，午饭三十五元').issues;
      final error = LlmAmountMaskingException(issues);
      expect(error, isA<CoreStructuredError>());
      expect(error.coreError.code, CoreErrorCode.amountMaskingIncomplete);
      expect(error.toString(), startsWith('金额脱敏未完成: '));
      expect(error.toString(), contains('；'));
      expect(
        error.messageIn(DataLanguage.en),
        startsWith('Amount masking incomplete: '),
      );
      expect(error.messageIn(DataLanguage.en), contains('; '));
      expect(
        error.messageIn(DataLanguage.en),
        contains('Amount "2万" is not supported for restoration'),
      );
      expect(
        error.messageIn(DataLanguage.en),
        contains(
          'Chinese amount "三十五元" is not supported for automatic masking',
        ),
      );
    });
  });

  group('未知与旧错误回退策略', () {
    test('旧标准异常保留原始 message，不做中文文案正则翻译', () {
      expect(
        formatCoreError(
          ArgumentError('非法日期: 2026-01-01'),
          language: DataLanguage.en,
        ),
        '非法日期: 2026-01-01',
      );
      expect(
        formatCoreError(
          StateError('账户未 open: Assets:Cash'),
          language: DataLanguage.en,
        ),
        '账户未 open: Assets:Cash',
      );
      expect(
        formatCoreError(
          FormatException('不是合法数字: x'),
          language: DataLanguage.en,
        ),
        '不是合法数字: x',
      );
      expect(
        formatCoreError(
          UnsupportedError('当前平台不支持恢复 URI 账本'),
          language: DataLanguage.en,
        ),
        '当前平台不支持恢复 URI 账本',
      );
    });

    test('其他未知错误保留 toString，不崩溃不丢信息', () {
      expect(
        formatCoreError(Exception('boom'), language: DataLanguage.en),
        'Exception: boom',
      );
      expect(
        formatCoreError(_UnknownFailure(), language: DataLanguage.en),
        'unknown failure detail',
      );
      expect(
        formatCoreError(
          const CoreError(CoreErrorCode.invalidDate, {'date': '2026-01-02'}),
          language: DataLanguage.en,
        ),
        'Invalid date: 2026-01-02',
      );
    });
  });
}

class _UnknownFailure {
  @override
  String toString() => 'unknown failure detail';
}
