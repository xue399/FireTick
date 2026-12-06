using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;

namespace FireTick.UI;

/// <summary>统一的入场动效：刻字、落位、浮起。</summary>
public static class Motion
{
    /// <summary>
    /// 刻字入场：遮罩由左向右揭开，文字从模糊变清晰，并轻微上浮。
    /// 观感像刀锋划过纸面把字一点点凿出来。
    /// </summary>
    public static void Carve(FrameworkElement element, double delayMs = 0, double durationMs = 620, bool sharpen = false)
    {
        if (element.ActualWidth <= 0 || element.ActualHeight <= 0)
        {
            element.Opacity = 1;
            return;
        }

        var width = element.ActualWidth;
        var height = element.ActualHeight;
        var begin = TimeSpan.FromMilliseconds(delayMs);
        var duration = TimeSpan.FromMilliseconds(durationMs);

        var clip = new RectangleGeometry(new Rect(0, 0, 0, height + 1));
        element.Clip = clip;

        var reveal = new RectAnimation(new Rect(0, 0, 0, height + 1), new Rect(0, 0, width, height + 1), duration)
        {
            BeginTime = begin,
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        };
        reveal.Completed += (_, _) => element.Clip = null;
        clip.BeginAnimation(RectangleGeometry.RectProperty, reveal);

        element.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0, 1, duration * 0.45)
        {
            BeginTime = begin,
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
        });

        if (sharpen)
        {
            var blur = new BlurEffect { Radius = 7, RenderingBias = RenderingBias.Performance };
            element.Effect = blur;
            var clear = new DoubleAnimation(7, 0, duration * 0.8)
            {
                BeginTime = begin,
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
            };
            clear.Completed += (_, _) => element.Effect = null;
            blur.BeginAnimation(BlurEffect.RadiusProperty, clear);
        }
    }

    /// <summary>落位：从上方落下来并轻轻压一下，用于新增任务。</summary>
    public static void DropIn(FrameworkElement element, double delayMs = 0)
    {
        var group = new TransformGroup();
        var scale = new ScaleTransform(1.03, 1.03);
        var translate = new TranslateTransform(0, -14);
        group.Children.Add(scale);
        group.Children.Add(translate);

        element.RenderTransform = group;
        element.RenderTransformOrigin = new System.Windows.Point(0.5, 0.4);
        element.Opacity = 0;

        var begin = TimeSpan.FromMilliseconds(delayMs);
        var duration = TimeSpan.FromMilliseconds(460);

        translate.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(-14, 0, duration)
        {
            BeginTime = begin,
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        });

        scale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(1.03, 1, duration)
        {
            BeginTime = begin,
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        });
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(1.03, 1, duration)
        {
            BeginTime = begin,
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        });

        element.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0, 1, duration * 0.5)
        {
            BeginTime = begin,
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
        });
    }

    /// <summary>浮起：向上滑入并淡出，用于 toast。</summary>
    public static void SlideFadeIn(FrameworkElement element, double fromY = 12)
    {
        var translate = element.RenderTransform as TranslateTransform ?? new TranslateTransform();
        element.RenderTransform = translate;

        translate.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(fromY, 0, TimeSpan.FromMilliseconds(220))
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        });
    }

    public static void SlideFadeOut(FrameworkElement element, double toY = 10, Action? completed = null)
    {
        var translate = element.RenderTransform as TranslateTransform ?? new TranslateTransform();
        element.RenderTransform = translate;

        var slide = new DoubleAnimation(0, toY, TimeSpan.FromMilliseconds(180))
        {
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseIn },
        };
        if (completed is not null)
        {
            slide.Completed += (_, _) => completed();
        }

        translate.BeginAnimation(TranslateTransform.YProperty, slide);
    }
}
