import 'package:material_ui/material_ui.dart';

/// MasterBean 设计系统（UI-2026-12-06，见 docs/design/2026-12-06-ui-redesign.md）。
///
/// 三层：
/// 1. [AppSpacing] / [AppRadius] —— 4/8 间距栅格与圆角令牌；
/// 2. [AppColors]（ThemeExtension）—— ColorScheme 覆盖不到的角色（收入/支出、
///    描边、次要文字、分类色点）；
/// 3. [AppTheme] —— 浅色/深色两套 ThemeData，暗色跟随系统。
///
/// 约定：业务代码禁止写死色值，一律取 Theme.of(context) 或 AppTheme.of(context)。

/// 间距栅格（4/8 节奏）。
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}

/// 圆角令牌。
abstract final class AppRadius {
  static const double card = 16;
  static const double sheet = 20;
  static const double chip = 999;
}

/// ColorScheme 之外的语义角色。
class AppColors extends ThemeExtension<AppColors> {
  /// 收入/资产正向金额。
  final Color income;

  /// 支出/负债负向金额。
  final Color expense;

  /// 卡片描边/分隔线。
  final Color border;

  /// 次要文字（比 onSurfaceVariant 更明确的「弱」）。
  final Color muted;

  /// 中性卡片面（与 background 区分的 elevated 面）。
  final Color card;

  const AppColors({
    required this.income,
    required this.expense,
    required this.border,
    required this.muted,
    required this.card,
  });

  /// 分类色点（固定 6 色，明暗通用）。按账户一级/二级段落关键词匹配。
  static const List<Color> categoryPalette = [
    Color(0xFFF59E0B), // 餐饮 food
    Color(0xFF3B82F6), // 交通 transport
    Color(0xFF8B5CF6), // 购物 shopping
    Color(0xFF06B6D4), // 居住 housing
    Color(0xFFEC4899), // 娱乐 entertainment
    Color(0xFF64748B), // 其他
  ];

  static const Map<String, int> _categoryIndex = {
    'food': 0,
    'transport': 1,
    'shopping': 2,
    'housing': 3,
    'entertainment': 4,
  };

  /// 账户 → 分类色。命中关键词返回对应色，否则中性灰。
  static Color categoryColor(String account) {
    final lower = account.toLowerCase();
    for (final entry in _categoryIndex.entries) {
      if (lower.contains(entry.key)) return categoryPalette[entry.value];
    }
    return categoryPalette.last;
  }

  @override
  AppColors copyWith({
    Color? income,
    Color? expense,
    Color? border,
    Color? muted,
    Color? card,
  }) {
    return AppColors(
      income: income ?? this.income,
      expense: expense ?? this.expense,
      border: border ?? this.border,
      muted: muted ?? this.muted,
      card: card ?? this.card,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      income: Color.lerp(income, other.income, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      border: Color.lerp(border, other.border, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      card: Color.lerp(card, other.card, t)!,
    );
  }
}

/// 数字排版：金额一律等宽数字（tabular figures），对齐不乱跳。
abstract final class AppText {
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  /// 概览大数字（净资产/本月结余）。[size] 供窄屏降档使用。
  static TextStyle amountLg(Color color, {double size = 28}) => TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w600,
        color: color,
        fontFeatures: tabular,
        letterSpacing: -0.3,
        height: 1.15,
      );

  /// 列表行金额。
  static TextStyle amountMd(Color color) => TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: color,
        fontFeatures: tabular,
      );

  /// 分录明细金额。
  static TextStyle amountSm(Color color) => TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: color,
        fontFeatures: tabular,
      );
}

/// 主题装配。深蓝金融风：seed #1E40AF，中性面轻蓝灰，明暗双套。
abstract final class AppTheme {
  /// 不打包字体：中文用各平台系统字体（雅黑/苹方/Noto CJK）。
  static const List<String> fontFamilyFallback = [
    'Microsoft YaHei',
    'PingFang SC',
    'Noto Sans CJK SC',
    'Source Han Sans SC',
    'WenQuanYi Micro Hei',
  ];

  static const Color _seed = Color(0xFF1E40AF);

  static const AppColors _lightColors = AppColors(
    income: Color(0xFF15803D),
    expense: Color(0xFFB91C1C),
    border: Color(0xFFE3E6EB),
    muted: Color(0xFF667085),
    card: Color(0xFFFFFFFF),
  );

  static const AppColors _darkColors = AppColors(
    income: Color(0xFF4ADE80),
    expense: Color(0xFFF87171),
    border: Color(0xFF1F2937),
    muted: Color(0xFF98A2B3),
    card: Color(0xFF151A21),
  );

  static ThemeData get light => _build(
        Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.light,
        ).copyWith(
          primary: const Color(0xFF1E40AF),
          onPrimary: Colors.white,
          primaryContainer: const Color(0xFFDBEAFE),
          onPrimaryContainer: const Color(0xFF1E3A8A),
          surface: const Color(0xFFF6F7F9),
          onSurface: const Color(0xFF1A1D21),
          surfaceTint: Colors.transparent,
        ),
        colors: _lightColors,
      );

  static ThemeData get dark => _build(
        Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.dark,
        ).copyWith(
          primary: const Color(0xFFAEC7FF),
          onPrimary: const Color(0xFF0A1F5C),
          primaryContainer: const Color(0xFF27448F),
          onPrimaryContainer: const Color(0xFFD9E2FF),
          surface: const Color(0xFF0B0F14),
          onSurface: const Color(0xFFE5E9F0),
          surfaceTint: Colors.transparent,
        ),
        colors: _darkColors,
      );

  static ThemeData _build(
    Brightness brightness, {
    required ColorScheme colorScheme,
    required AppColors colors,
  }) {
    final isDark = brightness == Brightness.dark;
    final scheme = colorScheme;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      fontFamilyFallback: fontFamilyFallback,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: isDark ? 2 : 1,
        centerTitle: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.card,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(999))),
        elevation: isDark ? 0 : 1,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
        labelType: NavigationRailLabelType.all,
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: isDark ? scheme.surface : const Color(0xFFF1F3F5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(999))),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(999))),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(AppRadius.card))),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surface,
        elevation: isDark ? 4 : 2,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12))),
      ),
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: 1,
        space: 1,
      ),
      extensions: [colors],
    );
  }

  /// 语义角色快捷读取。
  static AppColors colorsOf(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ?? _lightColors;
}

/// 响应式断点（UI-2026-12-06 §3）。
abstract final class Breakpoints {
  /// 手机：底部导航、单列、全屏录入。
  static const double compact = 600;

  /// 平板：左侧 Rail、居中对话框录入。
  static const double medium = 1024;
}