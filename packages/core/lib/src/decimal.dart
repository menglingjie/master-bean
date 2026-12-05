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
    if (m == null) throw FormatException('不是合法数字: $input');
    final intPart = m.group(2)!;
    final fracPart = m.group(3) ?? '';
    if (intPart.isEmpty && fracPart.isEmpty) {
      throw FormatException('不是合法数字: $input');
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
  bool operator ==(Object other) =>
      other is Decimal && compareTo(other) == 0;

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
