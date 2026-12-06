import 'package:firetick_mobile/theme/tokens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('弹簧曲线：两端钉死', () {
    final FtSpringCurve curve = FtSpringCurve(stiffness: 600, damping: 37);
    expect(curve.transform(0), 0);
    expect(curve.transform(1), 1);
  });

  test('弹簧曲线：会有一点点过冲，但不过分', () {
    final FtSpringCurve curve = FtSpringCurve(stiffness: 600, damping: 37);
    double peak = 0;
    for (int i = 0; i <= 200; i++) {
      final double value = curve.transform(i / 200);
      if (value > peak) {
        peak = value;
      }
    }
    expect(peak, greaterThan(1.0));
    expect(peak, lessThan(1.1));
    expect(curve.dampingRatio, lessThan(1));
  });

  test('弹簧曲线：过阻尼不炸、时长为正', () {
    final FtSpringCurve curve = FtSpringCurve(stiffness: 500, damping: 200);
    expect(curve.transform(0), 0);
    expect(curve.transform(1), 1);
    expect(curve.duration.inMilliseconds, greaterThan(0));
    expect(curve.duration.inMilliseconds, lessThanOrEqualTo(900));
  });

  test('橡皮筋：越拉越沉、不超过上限', () {
    expect(FtMotion.rubberBand(0), 0);
    final double small = FtMotion.rubberBand(10, limit: 20);
    final double large = FtMotion.rubberBand(100, limit: 20);
    expect(small, greaterThan(0));
    expect(large, greaterThan(small));
    expect(large, lessThan(20));
    expect(FtMotion.rubberBand(-10, limit: 20), lessThan(0));
  });
}
