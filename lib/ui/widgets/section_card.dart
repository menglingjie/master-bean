import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// 分区卡片：统一的「卡片面 + 1px 描边 + R16」容器（UI-2026-12-06 §4.4）。
/// 平铺高程，不带投影，靠描边与背景分层。
class SectionCard extends StatelessWidget {
  final Widget? title;
  final Widget? trailing;
  final Widget child;

  /// 标题与内容之间的间距，默认 12。
  final double titleGap;

  final EdgeInsetsGeometry padding;

  /// 覆盖内边距场景：紧凑内边距（如搜索框）。
  const SectionCard({
    super.key,
    this.title,
    this.trailing,
    required this.child,
    this.titleGap = AppSpacing.md,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.colorsOf(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title case final t?) ...[
            if (trailing == null)
              t
            else
              // 英文/大字号下标题与 trailing（如筛选 chips、金额）可能无法同行：
              // 用可换行布局，空间足够时两端对齐，不足时 trailing 自动换到下一行，
              // 避免把标题挤压成竖排或产生 RenderFlex overflow。
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [t, trailing!],
                ),
              ),
            SizedBox(height: titleGap),
          ],
          child,
        ],
      ),
    );
  }
}
