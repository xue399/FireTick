using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace FireTick.Controls;

/// <summary>Claude 风格的计时面板：时分秒三针，可拖指针或直接输入数字设定时长。</summary>
public partial class TimerPanel : UserControl
{
    private const double ClockSize = 136;
    private const double TrackWidth = 196;

    private readonly DispatcherTimer _ticker;

    private RotateTransform? _hourRotate;
    private RotateTransform? _minuteRotate;
    private RotateTransform? _secondRotate;

    private TimeSpan _total = TimeSpan.FromMinutes(25);
    private TimeSpan _remaining = TimeSpan.FromMinutes(25);
    private bool _running;

    private int _dragUnit = 1; // 0 = 时, 1 = 分, 2 = 秒
    private double _hourAngle, _minuteAngle, _secondAngle;
    private bool _dragging;

    public event EventHandler? Finished;

    public event EventHandler? CloseRequested;
    public event EventHandler? MinimizeRequested;

    public TimerPanel()
    {
        InitializeComponent();
        BuildClock();

        _ticker = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(100) };
        _ticker.Tick += OnTick;

        Loaded += (_, _) => UpdateDigital();
        Unloaded += (_, _) => _ticker.Stop();
    }

    public bool IsRunning => _running;

    // ==========================================================
    // 表盘
    // ==========================================================

    private void BuildClock()
    {
        Clock.Children.Clear();

        var center = ClockSize / 2;

        var ring = new Ellipse
        {
            Width = ClockSize - 6,
            Height = ClockSize - 6,
            StrokeThickness = 1.3,
            Fill = Brushes.Transparent,
        };
        ring.SetResourceReference(Shape.StrokeProperty, "RingBrush");
        Canvas.SetLeft(ring, 3);
        Canvas.SetTop(ring, 3);
        Clock.Children.Add(ring);

        for (var i = 0; i < 12; i++)
        {
            var angle = i * 30 * Math.PI / 180;
            var outer = 60.0;
            var inner = outer - (i % 3 == 0 ? 9 : 5);

            var tick = new Line
            {
                X1 = center + Math.Sin(angle) * outer,
                Y1 = center - Math.Cos(angle) * outer,
                X2 = center + Math.Sin(angle) * inner,
                Y2 = center - Math.Cos(angle) * inner,
                StrokeThickness = i % 3 == 0 ? 1.6 : 1,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round,
            };
            tick.SetResourceReference(Shape.StrokeProperty, "RingBrush");
            Clock.Children.Add(tick);
        }

        _hourRotate = AddHand(center, 30, 3.0, "InkSoftBrush");
        _minuteRotate = AddHand(center, 45, 1.9, "InkBrush");
        _secondRotate = AddHand(center, 54, 1.0, "AccentBrush");

        var dot = new Ellipse { Width = 6.5, Height = 6.5 };
        dot.SetResourceReference(Shape.FillProperty, "AccentBrush");
        Canvas.SetLeft(dot, center - 3.25);
        Canvas.SetTop(dot, center - 3.25);
        Clock.Children.Add(dot);

        UpdateHands();
    }

    private RotateTransform AddHand(double center, double length, double thickness, string brushKey)
    {
        var rotate = new RotateTransform(0, center, center);
        var hand = new Line
        {
            X1 = center,
            Y1 = center,
            X2 = center,
            Y2 = center - length,
            StrokeThickness = thickness,
            StrokeStartLineCap = PenLineCap.Round,
            StrokeEndLineCap = PenLineCap.Round,
            RenderTransform = rotate,
            // 让针占满整块画布，旋转中心才与表盘圆心重合
            Width = ClockSize,
            Height = ClockSize,
            Stretch = Stretch.None,
        };
        hand.SetResourceReference(Shape.StrokeProperty, brushKey);
        Canvas.SetLeft(hand, 0);
        Canvas.SetTop(hand, 0);
        Clock.Children.Add(hand);
        return rotate;
    }

    private void UpdateHands()
    {
        if (_hourRotate is null || _minuteRotate is null || _secondRotate is null)
        {
            return;
        }

        var span = _running ? _remaining : _total;
        if (span < TimeSpan.Zero)
        {
            span = TimeSpan.Zero;
        }

        var hours = span.TotalHours % 12;
        var minutes = span.Minutes;
        var seconds = span.Seconds;

        RotateHand(_hourRotate, ref _hourAngle, hours * 30 + minutes * 0.5);
        RotateHand(_minuteRotate, ref _minuteAngle, minutes * 6 + seconds * 0.1);
        RotateHand(_secondRotate, ref _secondAngle, seconds * 6);
    }

    /// <summary>
    /// 倒计时中按"就近方向"推进：跨过 12 点或整圈时不会绕回去，
    /// 指针始终逆时针回退到 0 而不是顺时针再转一圈。
    /// </summary>
    private void RotateHand(RotateTransform rotate, ref double stored, double target)
    {
        if (_running)
        {
            var delta = ((target - stored) % 360 + 540) % 360 - 180;
            stored += delta;
            rotate.BeginAnimation(RotateTransform.AngleProperty,
                new DoubleAnimation(stored, TimeSpan.FromMilliseconds(140))
                {
                    EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
                });
            return;
        }

        stored = ((target % 360) + 360) % 360;
        rotate.BeginAnimation(RotateTransform.AngleProperty, null);
        rotate.Angle = stored;
    }

    private void SetHandsImmediately(TimeSpan span)
    {
        _total = span;
        _remaining = span;
        UpdateHands();
    }

    // ==========================================================
    // 拖动指针
    // ==========================================================

    private void Clock_MouseDown(object sender, MouseButtonEventArgs e)
    {
        if (_running)
        {
            return;
        }

        var pointer = PointerAngle(e);
        _dragUnit = NearestUnit(pointer);
        _dragging = true;

        Clock.CaptureMouse();
        ApplyPointer(e);
        e.Handled = true;
    }

    private void Clock_MouseMove(object sender, MouseEventArgs e)
    {
        if (_running || !_dragging || e.LeftButton != MouseButtonState.Pressed)
        {
            return;
        }

        ApplyPointer(e);
    }

    private void Clock_MouseUp(object sender, MouseButtonEventArgs e)
    {
        if (_dragging)
        {
            _dragging = false;
            UpdateHands();
        }

        Clock.ReleaseMouseCapture();
    }

    private double PointerAngle(MouseEventArgs e)
    {
        var center = ClockSize / 2;
        var position = e.GetPosition(Clock);
        var angle = Math.Atan2(position.X - center, center - position.Y) * 180 / Math.PI;
        return angle < 0 ? angle + 360 : angle;
    }

    /// <summary>按下时找离指针角度最近的那根针，决定这一拖调的是时、分还是秒。</summary>
    private int NearestUnit(double pointer)
    {
        double[] angles =
        {
            _hourRotate?.Angle ?? 0,
            _minuteRotate?.Angle ?? 0,
            _secondRotate?.Angle ?? 0,
        };

        var best = 1;
        var bestDistance = double.MaxValue;

        for (var i = 0; i < angles.Length; i++)
        {
            var diff = Math.Abs(pointer - angles[i]) % 360;
            diff = Math.Min(diff, 360 - diff);

            if (diff < bestDistance)
            {
                bestDistance = diff;
                best = i;
            }
        }

        return best;
    }

    private void ApplyPointer(MouseEventArgs e)
    {
        var pointer = PointerAngle(e);

        var hours = _total.Hours % 12;
        var minutes = _total.Minutes;
        var seconds = _total.Seconds;

        switch (_dragUnit)
        {
            case 0:
                hours = (int)Math.Round(pointer / 30.0) % 12;
                break;
            case 2:
                seconds = (int)Math.Round(pointer / 6.0) % 60;
                break;
            default:
                minutes = (int)Math.Round(pointer / 6.0) % 60;
                break;
        }

        var duration = new TimeSpan(hours, minutes, seconds);
        if (duration <= TimeSpan.Zero)
        {
            duration = TimeSpan.FromSeconds(1);
        }

        // 拖动中让针尖直接贴在鼠标角度上，松手后再归到整分钟
        var active = _dragUnit switch
        {
            0 => _hourRotate,
            2 => _secondRotate,
            _ => _minuteRotate,
        };

        if (active is not null)
        {
            active.BeginAnimation(RotateTransform.AngleProperty, null);
            active.Angle = pointer;

            switch (_dragUnit)
            {
                case 0:
                    _hourAngle = pointer;
                    break;
                case 2:
                    _secondAngle = pointer;
                    break;
                default:
                    _minuteAngle = pointer;
                    break;
            }
        }

        SetDuration(duration, snapHands: false);
    }

    // ==========================================================
    // 数字时间
    // ==========================================================

    private void UpdateDigital(bool snapHands = true)
    {
        var remaining = _remaining < TimeSpan.Zero ? TimeSpan.Zero : _remaining;
        DigitalText.Text = Format(remaining);

        var progress = _total.TotalSeconds <= 0
            ? 0
            : 1 - remaining.TotalSeconds / _total.TotalSeconds;
        ProgressFill.Width = TrackWidth * Math.Clamp(progress, 0, 1);

        if (snapHands)
        {
            UpdateHands();
        }
    }

    private static string Format(TimeSpan span) =>
        $"{(int)span.TotalHours:00}:{span.Minutes:00}:{span.Seconds:00}";

    private void SetDuration(TimeSpan duration, bool snapHands = true)
    {
        _ticker.Stop();
        _running = false;
        PrimaryButton.Content = "开始";

        _total = duration;
        _remaining = duration;

        UpdateDigital(snapHands);
        UpdateProgressVisibility(false);
    }

    private void Digital_Click(object sender, MouseButtonEventArgs e)
    {
        if (_running)
        {
            return;
        }

        var span = _total;
        TimerHours.Text = ((int)span.TotalHours).ToString("00");
        TimerMinutes.Text = span.Minutes.ToString("00");
        TimerSeconds.Text = span.Seconds.ToString("00");

        DigitalText.Visibility = Visibility.Collapsed;
        DigitalEditor.Visibility = Visibility.Visible;

        Dispatcher.BeginInvoke(new Action(() =>
        {
            TimerHours.Focus();
            TimerHours.SelectAll();
        }), DispatcherPriority.Input);

        e.Handled = true;
    }

    private void TimerSegment_KeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter)
        {
            CommitDigitalSegments();
            e.Handled = true;
        }
        else if (e.Key == Key.Escape)
        {
            CloseDigitalEditor();
            e.Handled = true;
        }
    }

    private void TimerSegment_LostFocus(object sender, RoutedEventArgs e)
    {
        Dispatcher.BeginInvoke(new Action(() =>
        {
            if (DigitalEditor.Visibility == Visibility.Visible && !DigitalEditor.IsKeyboardFocusWithin)
            {
                CommitDigitalSegments();
            }
        }), DispatcherPriority.Input);
    }

    private void CommitDigitalSegments()
    {
        if (DigitalEditor.Visibility != Visibility.Visible)
        {
            return;
        }

        var hours = ParseSegment(TimerHours.Text, 0, 0, 23);
        var minutes = ParseSegment(TimerMinutes.Text, 0, 0, 59);
        var seconds = ParseSegment(TimerSeconds.Text, 0, 0, 59);

        var duration = new TimeSpan(hours, minutes, seconds);
        if (duration <= TimeSpan.Zero)
        {
            duration = TimeSpan.FromMinutes(1);
        }

        CloseDigitalEditor();
        SetDuration(duration);
    }

    private static int ParseSegment(string? text, int fallback, int min, int max)
    {
        if (!int.TryParse((text ?? string.Empty).Trim(), out var value))
        {
            return Math.Clamp(fallback, min, max);
        }

        return Math.Clamp(value, min, max);
    }

    private void CloseDigitalEditor()
    {
        DigitalEditor.Visibility = Visibility.Collapsed;
        DigitalText.Visibility = Visibility.Visible;
    }

    // ==========================================================
    // 计时
    // ==========================================================

    private void Primary_Click(object sender, RoutedEventArgs e)
    {
        if (_running)
        {
            Pause();
            return;
        }

        if (_remaining <= TimeSpan.Zero)
        {
            _remaining = _total;
        }

        Start();
    }

    private void Start()
    {
        CloseDigitalEditor();
        _running = true;
        _ticker.Start();
        PrimaryButton.Content = "暂停";
        UpdateProgressVisibility(true);
    }

    private void Pause()
    {
        _running = false;
        _ticker.Stop();
        PrimaryButton.Content = "继续";
    }

    private void Reset_Click(object sender, RoutedEventArgs e)
    {
        DueBadge.Visibility = Visibility.Collapsed;
        _ticker.Stop();
        _running = false;
        PrimaryButton.Content = "开始";
        _remaining = _total;
        UpdateDigital();
        UpdateProgressVisibility(false);
    }

    private void OnTick(object? sender, EventArgs e)
    {
        _remaining -= TimeSpan.FromMilliseconds(100);

        if (_remaining <= TimeSpan.Zero)
        {
            _remaining = TimeSpan.Zero;
            _ticker.Stop();
            _running = false;
            PrimaryButton.Content = "开始";
            UpdateDigital();
            Finished?.Invoke(this, EventArgs.Empty);
            return;
        }

        UpdateDigital();
    }

    /// <summary>进度条入场：纵向弹性展开，时钟上移、数字下移给它让位。</summary>
    private void UpdateProgressVisibility(bool show)
    {
        var duration = TimeSpan.FromMilliseconds(show ? 500 : 260);
        var spring = new BackEase { Amplitude = 0.5, EasingMode = EasingMode.EaseOut };

        ProgressHost.BeginAnimation(HeightProperty,
            new DoubleAnimation(show ? 26 : 0, duration) { EasingFunction = spring });

        ClockShift.BeginAnimation(TranslateTransform.YProperty,
            new DoubleAnimation(show ? -9 : 0, duration) { EasingFunction = spring });
        DigitalShift.BeginAnimation(TranslateTransform.YProperty,
            new DoubleAnimation(show ? 9 : 0, duration) { EasingFunction = spring });

        ProgressTrackScale.BeginAnimation(ScaleTransform.ScaleYProperty,
            new DoubleAnimation(show ? 1 : 0, TimeSpan.FromMilliseconds(show ? 620 : 220))
            {
                EasingFunction = new ElasticEase
                {
                    Oscillations = 1,
                    Springiness = 5,
                    EasingMode = EasingMode.EaseOut,
                },
            });

        ProgressTrack.BeginAnimation(OpacityProperty,
            new DoubleAnimation(show ? 1 : 0, TimeSpan.FromMilliseconds(show ? 220 : 160)));
    }

    private void Minimize_Click(object sender, RoutedEventArgs e) =>
        MinimizeRequested?.Invoke(this, EventArgs.Empty);

    /// <summary>按截止时间开始倒计时；剩余超过 12 小时时在时钟左上角显示日期。</summary>
    public void StartCountdownTo(DateTime dueAt)
    {
        var remaining = dueAt - DateTime.Now;
        var overdue = remaining <= TimeSpan.Zero;

        _total = overdue ? TimeSpan.FromSeconds(1) : remaining;
        _remaining = overdue ? TimeSpan.Zero : remaining;

        if (remaining.TotalHours > 12)
        {
            DueBadge.Text = dueAt.Year == DateTime.Now.Year
                ? dueAt.ToString("MM-dd")
                : dueAt.ToString("yyyy-MM-dd");
            DueBadge.Visibility = Visibility.Visible;
        }
        else
        {
            DueBadge.Visibility = Visibility.Collapsed;
        }

        CloseDigitalEditor();
        UpdateDigital();
        UpdateProgressVisibility(true);

        if (overdue)
        {
            PrimaryButton.Content = "开始";
            _running = false;
            _ticker.Stop();
            return;
        }

        PrimaryButton.Content = "暂停";
        _running = true;
        _ticker.Start();
    }
    private void Close_Click(object sender, RoutedEventArgs e) => CloseRequested?.Invoke(this, EventArgs.Empty);

    /// <summary>展开态去掉卡片外观，融入页面；小窗态恢复白色卡片。</summary>
    public void SetExpanded(bool expanded)
    {
        MinimizeButton.Visibility = expanded ? Visibility.Visible : Visibility.Collapsed;

        if (expanded)
        {
            Card.SetResourceReference(Border.BackgroundProperty, "BgBrush");
            Card.BorderThickness = new Thickness(0);
            Card.CornerRadius = new CornerRadius(0);
            Card.Effect = null;
            Card.Padding = new Thickness(0, 6, 0, 10);
            Card.Width = double.NaN;

            // 展开态把间距拉开，内容铺满右栏而不是挤在中间
            ClockHost.Height = 214;
            HeaderButtons.Margin = new Thickness(0, -6, -8, 0);
            DigitalHost.Margin = new Thickness(0, 22, 0, 0);
            PrimaryButton.Margin = new Thickness(0, 22, 0, 0);
            return;
        }

        Card.SetResourceReference(Border.BackgroundProperty, "SurfaceBrush");
        Card.BorderThickness = new Thickness(1);
        Card.SetResourceReference(Border.BorderBrushProperty, "LineBrush");
        Card.CornerRadius = new CornerRadius(16);
        Card.Effect = null;
        Card.Padding = new Thickness(18, 14, 18, 16);
        Card.Width = 248;

        ClockHost.Height = 152;
        HeaderButtons.Margin = new Thickness(0, 0, 0, 0);
        DigitalHost.Margin = new Thickness(0, 10, 0, 0);
        PrimaryButton.Margin = new Thickness(0, 0, 0, 0);
    }

    /// <summary>数字显示宽度随位数变化，供外部（大面板）调用。</summary>
    public void Refresh() => UpdateDigital();
}