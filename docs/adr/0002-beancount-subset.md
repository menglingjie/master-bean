# ADR-0002: Beancount 兼容子集范围（M1）

- 日期：2026-12-04
- 状态：已接受

## 背景

beancount 完整语法与语义庞大（多币种、成本/持仓、booking、插件、include 等）。M1 核心库必须明确"支持什么、如何对待不支持的内容"，避免范围失控，同时保证用户已有账本**不丢数据**。

## 决策

### M1 参与解析与计算的子集

- 注释（`;` 行内与整行）、空行
- `open YYYY-MM-DD Account [currencies]` / `close YYYY-MM-DD Account`
- `commodity YYYY-MM-DD Currency`（解析保留）
- `txn` 及简写 `*`：日期、payee/narration、tags/links 按原文保留
- 简单 posting：`Account [amount CURRENCY]`，允许空缺金额的 posting 至多一条（用于自动平衡）
- `balance YYYY-MM-DD Account amount CURRENCY`（解析，校验功能可后置）
- 账户名规则遵循 beancount：五类根账户 `Assets/Liabilities/Equity/Income/Expenses`，大写字母开头、冒号分隔

### M1 不支持但按原文保留的指令

`option`、`include`、`plugin`、`pad`、`note`、`document`、`event`、`custom`、`query`、`price`、`pushtag/poptag`、`pushmeta/popmeta`、含成本 `{}` / 价格 `@` 的 posting、金额算术表达式等。

处理原则：

1. **无损优先**：文档模型保留每一行的原始文本；未识别行标记为 raw，不参与计算，序列化时原样输出
2. **编辑只追加/局部修改**：保存不重排、不规范化整个文件，避免破坏用户原有格式与其不支持的内容
3. **含成本/价格的交易**：M1 不参与自动平衡校验与报表，仅展示
4. **include**：M1 只处理单文件；遇到 include 保留原文并在 UI 提示（M2 之后评估多文件）

### 序列化格式（本软件新写入的内容）

- 日期 `YYYY-MM-DD`，两位小数金额，货币代码大写
- 交易格式：`YYYY-MM-DD * "payee" "narration"` + 缩进两空格的 posting
- 新交易追加到账本文件末尾，保持时间大致有序（不做全文件排序）

## 理由

- 个人记账 90% 以上是简单单币种交易；子集已覆盖核心场景
- 无损保留策略让用户可以混用本软件与 beancount 官方工具（fava 等），不被锁定

## 后果

- 复杂账本（投资持仓、多文件）在 M1 只能部分计算，UI 需明确提示
- 后续里程碑如需扩大子集，新增 ADR 或修订本 ADR 状态

## 修订

- **2026-12-07（ADR-0009）**：扩展投资子集，支持成本 `{价 货币}`、`{价 货币, 买入日期}`、每份价格 `@` 和 `price` 指令；`@@` 总价、`{{...}}` 总成本、复合成本与金额算术表达式仍不支持，遇到时保持 `complex` 并按原文保留。
