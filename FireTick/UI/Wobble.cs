using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace FireTick.UI;

/// <summary>
/// 轻微晃动：鼠标在元素上移动时，元素跟随光标做小幅倾斜与位移，离开时弹性归位。
/// 幅度由 Strength 控制，0 表示关闭。
/// </summary>
public static class Wobble
{
    public static readonly DependencyProperty StrengthProperty = DependencyProperty.RegisterAttached(
        "Strength", typeof(double), typeof(Wobble),
        new PropertyMetadata(0.0, OnStrengthChanged));

    public static void SetStrength(DependencyObject element, double value) =>
        element.SetValue(StrengthProperty, value);

    public static double GetStrength(DependencyObject element) =>
        (double)element.GetValue(StrengthProperty);

    private static void OnStrengthChanged(DependencyObject d, DependencyPropertyChangedEventArgs e)
    {
        if (d is not FrameworkElement element)
        {
            return;
        }

        element.MouseMove -= OnMouseMove;
        element.MouseLeave -= OnMouseLeave;

        if ((double)e.NewValue <= 0)
        {
            return;
        }

        element.MouseMove += OnMouseMove;
        element.MouseLeave += OnMouseLeave;
    }

    private static void OnMouseMove(object sender, MouseEventArgs e)
    {
        if (sender is not FrameworkElement element)
        {
            return;
        }

        var strength = GetStrength(element);
        if (strength <= 0 || element.ActualWidth < 1 || element.ActualHeight < 1)
        {
            return;
        }

        var position = e.GetPosition(element);
        var nx = Math.Clamp((position.X / element.ActualWidth - 0.5) * 2, -1, 1);
        var ny = Math.Clamp((position.Y / element.ActualHeight - 0.5) * 2, -1, 1);

        Animate(element, nx * strength, ny * strength, 120,
            new CubicEase { EasingMode = EasingMode.EaseOut });
    }

    private static void OnMouseLeave(object sender, MouseEventArgs e)
    {
        if (sender is not FrameworkElement element)
        {
            return;
        }

        Animate(element, 0, 0, 480,
            new ElasticEase { Oscillations = 1, Springiness = 7, EasingMode = EasingMode.EaseOut });
    }

    private static void Animate(FrameworkElement element, double nx, double ny,
        double milliseconds, IEasingFunction easing)
    {
        var group = EnsureTransform(element);
        var rotate = (RotateTransform)group.Children[0];
        var translate = (TranslateTransform)group.Children[1];
        var duration = TimeSpan.FromMilliseconds(milliseconds);

        rotate.BeginAnimation(RotateTransform.AngleProperty,
            new DoubleAnimation(nx * 0.9, duration) { EasingFunction = easing });
        translate.BeginAnimation(TranslateTransform.XProperty,
            new DoubleAnimation(nx * 3.5, duration) { EasingFunction = easing });
        translate.BeginAnimation(TranslateTransform.YProperty,
            new DoubleAnimation(ny * 1.8, duration) { EasingFunction = easing });
    }

    /// <summary>模板里声明的 Transform 会被冻结，不能做动画，这里按需创建一份可动画的。</summary>
    private static TransformGroup EnsureTransform(FrameworkElement element)
    {
        if (element.RenderTransform is TransformGroup existing && !existing.IsFrozen && existing.Children.Count >= 2)
        {
            return existing;
        }

        var group = new TransformGroup();
        group.Children.Add(new RotateTransform());
        group.Children.Add(new TranslateTransform());
        element.RenderTransform = group;
        element.RenderTransformOrigin = new Point(0.5, 0.5);
        return group;
    }
}
