/// 宽容的 JSON 取值：桌面版、旧版本、手改文件都可能写出不同类型的值。
///
/// 以前 `Task.fromJson` 直接 `as bool`，一个 `"Done": "true"` 就会抛
/// `TypeError`，被上层当成"整份文件损坏"隔离掉——单条脏字段让整个清单消失。
library;

/// 把 JSON 里的值读成 bool：接受 true/false、0/1、字符串。
bool coerceBool(Object? value, {bool fallback = false}) {
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value != 0;
  }
  if (value is String) {
    final String text = value.trim().toLowerCase();
    if (text == 'true' || text == '1' || text == 'yes' || text == 'y' || text == '是') {
      return true;
    }
    if (text.isEmpty ||
        text == 'false' ||
        text == '0' ||
        text == 'no' ||
        text == 'n' ||
        text == '否') {
      return false;
    }
  }
  return fallback;
}

/// 把 JSON 里的值读成字符串（数字、bool 都转成文本，null 用 fallback）。
String coerceString(Object? value, {String fallback = ''}) {
  if (value == null) {
    return fallback;
  }
  if (value is String) {
    return value;
  }
  return value.toString();
}
