# master_bean_cli（`mbean`）

MasterBean 命令行前端，账本解析、复式校验与 LLM 草稿逻辑全部复用
`master_bean_core`（见 `docs/adr/0003-cli-frontend.md`）。

## 命令

- `mbean accounts <ledger>`：列出账本中 open 的账户（标注已关闭）
- `mbean txns <ledger>`：列出账本中的交易
- `mbean add <ledger> --posting "Account amount CUR" --posting "Account" ...`：
  追加一笔交易，文件不存在时创建新账本
- `mbean check <ledger>`：校验交易复式平衡（complex 交易跳过）
- `mbean quick [--yes] [--allow-unmasked] <ledger> <自然语言>`：一句话记账（LLM），
  草稿经用户确认后写入账本

## 输出语言

支持简体中文与英文，默认中文以保持既有脚本行为（见
`docs/adr/0025-cli-localization.md`）。解析优先级：

1. `--lang zh|en|system`（全局选项，可放在命令前或后，也支持 `--lang en help`）
2. `MBEAN_LANG` 环境变量
3. 统一配置 `~/.master_bean/config.json` 的 `locale.language`（复用 GUI 设置）
4. 默认中文

`system` 按系统语言解析：英文系统输出英文，其余回退中文。非法 `--lang` 或
`MBEAN_LANG` 会输出明确的本地化错误（退出码 64）且不修改账本文件。英文模式下一句话
记账的 prompt、脱敏提示、草稿、确认与入账反馈均为英文。

## 退出码

- `0`：成功
- `1`：状态错误（如无 open 账户、LLM 未配置）、取消、`check` 存在不平衡交易
- `64`：用法错误、参数错误、格式错误、非法语言覆盖值
- `66`：账本文件不存在

## 开发

```bash
dart pub get
dart test
dart analyze
dart run bin/mbean.dart --lang en help
```
