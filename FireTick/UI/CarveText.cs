using System.Globalization;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace FireTick.UI;

/// <summary>
/// 逐字刻写文本：每个字按 <see cref="Reveal"/> 的推进单独显现，
/// 正在刻的那个字带一层暖色"激光"余晖，刻完后冷却成正常墨色。
/// </summary>
public sealed class CarveText : FrameworkElement
{
    private readonly struct Glyph
    {
        public Glyph(string value, double x, double width)
        {
            Value = value;
            X = x;
            Width = width;
        }

        public string Value { get; }

        public double X { get; }

        public double Width { get; }
    }

    public static readonly DependencyProperty TextProperty = DependencyProperty.Register(
        nameof(Text), typeof(string), typeof(CarveText),
        new FrameworkPropertyMetadata(string.Empty,
            FrameworkPropertyMetadataOptions.AffectsMeasure | FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty ForegroundProperty = DependencyProperty.Register(
        nameof(Foreground), typeof(Brush), typeof(CarveText),
        new FrameworkPropertyMetadata(Brushes.Black, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty LaserBrushProperty = DependencyProperty.Register(
        nameof(LaserBrush), typeof(Brush), typeof(CarveText),
        new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty FontFamilyProperty = DependencyProperty.Register(
        nameof(FontFamily), typeof(FontFamily), typeof(CarveText),
        new FrameworkPropertyMetadata(SystemFonts.MessageFontFamily,
            FrameworkPropertyMetadataOptions.AffectsMeasure | FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty FontSizeProperty = DependencyProperty.Register(
        nameof(FontSize), typeof(double), typeof(CarveText),
        new FrameworkPropertyMetadata(14.0,
            FrameworkPropertyMetadataOptions.AffectsMeasure | FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty FontWeightProperty = DependencyProperty.Register(
        nameof(FontWeight), typeof(FontWeight), typeof(CarveText),
        new FrameworkPropertyMetadata(FontWeights.Normal,
            FrameworkPropertyMetadataOptions.AffectsMeasure | FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty StrikeProgressProperty = DependencyProperty.Register(
        nameof(StrikeProgress), typeof(double), typeof(CarveText),
        new FrameworkPropertyMetadata(1.0, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty StruckProperty = DependencyProperty.Register(
        nameof(Struck), typeof(bool), typeof(CarveText),
        new FrameworkPropertyMetadata(false, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty RevealProperty = DependencyProperty.Register(
        nameof(Reveal), typeof(double), typeof(CarveText),
        new FrameworkPropertyMetadata(1.0, FrameworkPropertyMetadataOptions.AffectsRender));

    public string Text
    {
        get => (string)GetValue(TextProperty);
        set => SetValue(TextProperty, value);
    }

    public Brush Foreground
    {
        get => (Brush)GetValue(ForegroundProperty);
        set => SetValue(ForegroundProperty, value);
    }

    public Brush? LaserBrush
    {
        get => (Brush?)GetValue(LaserBrushProperty);
        set => SetValue(LaserBrushProperty, value);
    }

    public FontFamily FontFamily
    {
        get => (FontFamily)GetValue(FontFamilyProperty);
        set => SetValue(FontFamilyProperty, value);
    }

    public double FontSize
    {
        get => (double)GetValue(FontSizeProperty);
        set => SetValue(FontSizeProperty, value);
    }

    public FontWeight FontWeight
    {
        get => (FontWeight)GetValue(FontWeightProperty);
        set => SetValue(FontWeightProperty, value);
    }

    /// <summary>划线进度：0 = 没画，1 = 画完。用来做"笔从左往右划过去"的效果。</summary>
    public double StrikeProgress
    {
        get => (double)GetValue(StrikeProgressProperty);
        set => SetValue(StrikeProgressProperty, value);
    }

    public bool Struck
    {
        get => (bool)GetValue(StruckProperty);
        set => SetValue(StruckProperty, value);
    }

    /// <summary>0 = 未刻，1 = 全部刻完。</summary>
    public double Reveal
    {
        get => (double)GetValue(RevealProperty);
        set => SetValue(RevealProperty, value);
    }

    /// <summary>
    /// 逐字推进：每个字占用 <paramref name="charMs"/> 毫秒，严格从左到右。
    /// 返回最后一个字刻完的时刻（绝对毫秒，从调用时算起），便于把多行串成一条时间线。
    /// </summary>
    public double Play(double delayMs = 0, double charMs = 72, double tailMs = 160)
    {
        var count = Math.Max(1, (Text ?? string.Empty).Length);
        var duration = Math.Max(240, count * charMs + tailMs);

        BeginAnimation(RevealProperty, null);
        Reveal = 0;
        BeginAnimation(RevealProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(duration))
        {
            BeginTime = TimeSpan.FromMilliseconds(delayMs),
            // 线性：像匀速移动的激光头，而不是先快后慢
            EasingFunction = null,
        });

        return delayMs + count * charMs;
    }

    public void ShowImmediately()
    {
        BeginAnimation(RevealProperty, null);
        Reveal = 1;
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        var glyphs = BuildLayout(availableSize.Width);
        var width = glyphs.Count == 0 ? 0 : glyphs[^1].X + glyphs[^1].Width;
        return new Size(width, LineHeight());
    }

    protected override void OnRender(DrawingContext dc)
    {
        var text = Text ?? string.Empty;
        if (text.Length == 0)
        {
            return;
        }

        var glyphs = BuildLayout(ActualWidth);
        if (glyphs.Count == 0)
        {
            return;
        }

        var typeface = BuildTypeface();
        var pixelsPerDip = VisualTreeHelper.GetDpi(this).PixelsPerDip;
        var ink = Foreground ?? Brushes.Black;
        var laser = LaserBrush ?? ink;

        var head = Reveal * glyphs.Count;
        var beamOpacity = 0.0;
        var beamX = 0.0;

        for (var i = 0; i < glyphs.Count; i++)
        {
            var local = Math.Clamp(head - i, 0, 1);
            if (local <= 0)
            {
                break;
            }

            var glyph = glyphs[i];
            var formatted = new FormattedText(glyph.Value, CultureInfo.CurrentUICulture,
                FlowDirection.LeftToRight, typeface, FontSize, ink, pixelsPerDip);

            dc.PushOpacity(local);
            dc.DrawText(formatted, new Point(glyph.X, 0));
            dc.Pop();

            // 正在刻的字：叠加一层暖色余晖，随进度冷却
            if (local < 1)
            {
                var hot = 1 - local;
                var laserText = new FormattedText(glyph.Value, CultureInfo.CurrentUICulture,
                    FlowDirection.LeftToRight, typeface, FontSize, laser, pixelsPerDip);

                dc.PushOpacity(hot * 0.62);
                dc.DrawText(laserText, new Point(glyph.X, 0));
                dc.Pop();

                if (hot > beamOpacity)
                {
                    beamOpacity = hot;
                    beamX = glyph.X;
                }
            }
        }

        // 激光头：一道细竖线，随字推进
        if (beamOpacity > 0.02)
        {
            var height = LineHeight();
            var beam = new SolidColorBrush(GetColor(laser));
            beam.Opacity = beamOpacity * 0.6;
            beam.Freeze();
            dc.DrawRectangle(beam, null, new Rect(beamX - 0.5, height * 0.08, 1.4, height * 0.84));
        }

        if (Struck && glyphs.Count > 0)
        {
            var width = glyphs[^1].X + glyphs[^1].Width;
            var progress = Math.Clamp(StrikeProgress, 0, 1);

            if (progress > 0)
            {
                var thickness = Math.Max(1, FontSize / 15);
                var pen = new Pen(ink, thickness)
                {
                    StartLineCap = PenLineCap.Round,
                    EndLineCap = PenLineCap.Round,
                };
                pen.Freeze();

                dc.PushOpacity(0.55);
                dc.DrawLine(pen,
                    new Point(0, LineHeight() * 0.52),
                    new Point(width * progress, LineHeight() * 0.52));
                dc.Pop();
            }
        }
    }

    private Typeface BuildTypeface() =>
        new(FontFamily ?? SystemFonts.MessageFontFamily, FontStyles.Normal, FontWeight, FontStretches.Normal);

    private double LineHeight()
    {
        var typeface = BuildTypeface();
        var pixelsPerDip = VisualTreeHelper.GetDpi(this).PixelsPerDip;
        var probe = new FormattedText("国A", CultureInfo.CurrentUICulture,
            FlowDirection.LeftToRight, typeface, FontSize, Brushes.Black, pixelsPerDip);
        return probe.Height;
    }

    private List<Glyph> BuildLayout(double maxWidth)
    {
        var result = new List<Glyph>();
        var text = Text ?? string.Empty;
        if (text.Length == 0)
        {
            return result;
        }

        var typeface = BuildTypeface();
        var pixelsPerDip = VisualTreeHelper.GetDpi(this).PixelsPerDip;
        var limit = double.IsInfinity(maxWidth) || maxWidth <= 0 ? double.PositiveInfinity : maxWidth;

        var x = 0.0;
        foreach (var ch in text)
        {
            var glyph = new FormattedText(ch.ToString(), CultureInfo.CurrentUICulture,
                FlowDirection.LeftToRight, typeface, FontSize, Brushes.Black, pixelsPerDip);
            var advance = glyph.WidthIncludingTrailingWhitespace;

            if (x + advance > limit + 0.6)
            {
                var ellipsis = new FormattedText("…", CultureInfo.CurrentUICulture,
                    FlowDirection.LeftToRight, typeface, FontSize, Brushes.Black, pixelsPerDip);
                if (x + ellipsis.Width <= limit + 0.6)
                {
                    result.Add(new Glyph("…", x, ellipsis.Width));
                }

                break;
            }

            result.Add(new Glyph(ch.ToString(), x, advance));
            x += advance;
        }

        return result;
    }

    private static Color GetColor(Brush brush) =>
        brush is SolidColorBrush solid ? solid.Color : Colors.Orange;
}
