# 2026-12-05 Linux 老 CPU（ISA v3）问题定位与修复

## 问题

用户在一台 2012 款 MacBook Pro（Intel i5-2435M，Sandy Bridge）实机安装 Linux Mint，运行 CI 构建的 Linux GUI 报：`./master_bean: CPU ISA level is lower than required`。

## 定位过程（结论明确）

1. 工作机（Xeon 4210R，支持 AVX2）运行同一包正常 → 与代码无关，与运行机 CPU 相关
2. 用户 CPU flags 有 sse4_2/popcnt（v2 满足）但 Sandy Bridge 无 AVX2（v3）
3. 该错误字符串来自 glibc 动态链接器：加载带 `GNU_PROPERTY_X86_ISA_1_NEEDED` 标记且级别不满足的 ELF 时触发
4. 本地构建的可执行标记为 baseline；**CI 构建的可执行标记为 `x86-64-baseline, x86-64-v2, x86-64-v3`** → CI 工具链误加 v3 标记是直接原因
5. 引擎库 libflutter_linux_gtk.so 含 AVX2 指令（vpbroadcast/ymm）但无 ISA 标记 → 属运行时分派优化，非硬性要求；旧版 Flutter 3.24.5 引擎同样含 AVX2，换版本无意义

## 修复

- CI 打包步骤：对 bundle 内可执行与 .so 执行 `objcopy --remove-section .note.gnu.property`，移除误加的 ISA 标记
- 本机已验证 objcopy 后标记消失（用户实机验证待反馈）
- 发 v0.2.2 由 CI 构建发布（本机到 uploads.github.com 上传持续 408 超时，改走 CI 通道；曾尝试本机上传 patched 包未果）

## 遗留

- 用户实机验证 v0.2.2 后可关闭；若出现 SIGILL（非法指令）才需进一步处理（理论概率低）
- CLI（mbean）为 Dart AOT，不含 Flutter 引擎，预计在老 CPU 可用，待用户确认
- 本机 GitHub 上传链路不稳定（下载/push 正常，release 大文件上传 408），发版一律走 CI

## 修复验证（当日完成）

- CI run 47496323560 成功，v0.2.2 已发布
- 下载 CI 产物验证：`readelf -n master_bean` 已无 ISA needed 标记，修复生效
- 待用户在 2012 MBP 实机运行确认
