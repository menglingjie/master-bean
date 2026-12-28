import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  test('DataLanguage 从语言代码解析，未知或缺失回退中文', () {
    expect(DataLanguage.fromCode('en').isEnglish, isTrue);
    expect(DataLanguage.fromCode('en-US').isEnglish, isTrue);
    expect(DataLanguage.fromCode('EN_gb').isEnglish, isTrue);
    expect(DataLanguage.fromCode('zh').isEnglish, isFalse);
    expect(DataLanguage.fromCode('zh-CN').isEnglish, isFalse);
    expect(DataLanguage.fromCode(null).isEnglish, isFalse);
    expect(DataLanguage.fromCode('').isEnglish, isFalse);
    expect(DataLanguage.fromCode('fr').isEnglish, isFalse);
    expect(DataLanguage.zh.pick(zh: '中文', en: 'English'), '中文');
    expect(DataLanguage.en.pick(zh: '中文', en: 'English'), 'English');
  });
}
