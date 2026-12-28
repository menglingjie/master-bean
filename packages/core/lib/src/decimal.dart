import 'errors.dart';

/// 精确十进制小数：BigInt unscaled + scale，避免浮点误差。
///
/// 只支持普通数字字面量（如 `35`、`-12.50`、`.5`），不支持算术表达式。
final class Decimal implements Comparable<Decimal> {
  final BigInt unscaled;
  final int scale;

  const Decimal._(this.unscaled, this.scale);

  factory Decimal.fromInt(int value) => Decimal._(BigInt.from(value), 0);

  static Decimal parse(String input) {
    final m = RegExp(r'^([+-]?)(\d*)(?:\.(\d*))?$').firstMatch(input.trim());
    if (m == null) {
      throw CodedFormatException(
        CoreError(CoreErrorCode.invalidNumber, {'input': input}),
      );
    }
    final intPart = m.group(2)!;
    final fracPart = m.group(3) ?? '';
    if (intPart.isEmpty && fracPart.isEmpty) {
      throw CodedFormatException(
        CoreError(CoreErrorCode.invalidNumber, {'input': input}),
      );
    }
    var unscaled = BigInt.parse('$intPart$fracPart');
    if (m.group(1) == '-') unscaled = -unscaled;
    return Decimal._(unscaled, fracPart.length);
  }

  BigInt _unscaledAt(int s) => unscaled * BigInt.from(10).pow(s - scale);

  Decimal operator +(Decimal other) {
    final s = scale > other.scale ? scale : other.scale;
    return Decimal._(_unscaledAt(s) + other._unscaledAt(s), s);
  }

  Decimal operator -() => Decimal._(-unscaled, scale);

  Decimal operator -(Decimal other) => this + (-other);

  /// 精确乘法，结果 scale 为两个操作数 scale 之和。
  Decimal operator *(Decimal other) =>
      Decimal._(unscaled * other.unscaled, scale + other.scale);

  /// 除法并四舍五入到 [scale] 位小数（远离零方向处理恰好一半的情况）。
  ///
  /// 例如 `1 / 3` 在 scale=4 时为 `0.3333`，`2 / 3` 为 `0.6667`。
  Decimal divide(Decimal other, {int scale = 6}) {
    if (scale < 0) {
      throw CodedArgumentError.value(
        const CoreError(CoreErrorCode.cannotBeNegative),
        scale,
        'scale',
      );
    }
    if (other.unscaled == BigInt.zero) {
      throw CodedArgumentError(
        const CoreError(CoreErrorCode.divisorCannotBeZero),
      );
    }
    final exponent = scale + other.scale - this.scale;
    var numerator = unscaled;
    var denominator = other.unscaled;
    if (exponent >= 0) {
      numerator *= BigInt.from(10).pow(exponent);
    } else {
      denominator *= BigInt.from(10).pow(-exponent);
    }
    final negative = (numerator.isNegative) != (denominator.isNegative);
    final n = numerator.abs();
    final d = denominator.abs();
    // BigInt 除法向零截断；先按绝对值加半个除数实现 half-up。
    final rounded = (n + d ~/ BigInt.two) ~/ d;
    return Decimal._(negative ? -rounded : rounded, scale);
  }

  /// 四舍五入到 [targetScale] 位小数；位数增加时等价于补零。
  Decimal round(int targetScale) {
    if (targetScale < 0) {
      throw CodedArgumentError.value(
        const CoreError(CoreErrorCode.cannotBeNegative),
        targetScale,
        'targetScale',
      );
    }
    if (targetScale >= scale) {
      return Decimal._(_unscaledAt(targetScale), targetScale);
    }
    final drop = scale - targetScale;
    final divisor = BigInt.from(10).pow(drop);
    final negative = unscaled.isNegative;
    final n = unscaled.abs();
    final rounded = (n + divisor ~/ BigInt.two) ~/ divisor;
    return Decimal._(negative ? -rounded : rounded, targetScale);
  }

  bool get isZero => unscaled == BigInt.zero;

  Decimal get _normalized {
    var u = unscaled;
    var s = scale;
    final ten = BigInt.from(10);
    while (s > 0 && u % ten == BigInt.zero) {
      u = u ~/ ten;
      s--;
    }
    return Decimal._(u, s);
  }

  @override
  int compareTo(Decimal other) {
    final s = scale > other.scale ? scale : other.scale;
    return _unscaledAt(s).compareTo(other._unscaledAt(s));
  }

  @override
  bool operator ==(Object other) => other is Decimal && compareTo(other) == 0;

  @override
  int get hashCode {
    final n = _normalized;
    return Object.hash(n.unscaled, n.scale);
  }

  /// 普通十进制表示，保留自身 scale（如 35.00）。
  /// [minScale] 指定最小小数位，不足补零（如 minScale: 2 时 35 → 35.00）。
  String toPlainString({int minScale = 0}) {
    final neg = unscaled.isNegative;
    var digits = unscaled.abs().toString();
    var effectiveScale = scale;
    if (effectiveScale < minScale) {
      digits = digits + '0' * (minScale - effectiveScale);
      effectiveScale = minScale;
    }
    final abs = digits.padLeft(effectiveScale + 1, '0');
    if (effectiveScale == 0) return '${neg ? '-' : ''}$abs';
    final intPart = abs.substring(0, abs.length - effectiveScale);
    final frac = abs.substring(abs.length - effectiveScale);
    return '${neg ? '-' : ''}$intPart.$frac';
  }

  @override
  String toString() => toPlainString();
}
