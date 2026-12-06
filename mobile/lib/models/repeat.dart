/// 重复规则。桌面版不认识这个字段（JSON 里多一个 `Repeat` 会被忽略），
/// 所以手机上加重复不影响和桌面版共用 data.json。
enum Repeat {
  none,
  daily,
  weekdays,
  weekly,
  monthly;

  static Repeat fromName(Object? value) {
    if (value is! String) {
      return Repeat.none;
    }
    for (final Repeat item in Repeat.values) {
      if (item.name == value) {
        return item;
      }
    }
    return Repeat.none;
  }

  String get label => switch (this) {
        Repeat.none => '不重复',
        Repeat.daily => '每天',
        Repeat.weekdays => '工作日',
        Repeat.weekly => '每周',
        Repeat.monthly => '每月',
      };
}
