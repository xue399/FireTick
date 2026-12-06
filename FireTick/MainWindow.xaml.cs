using System.Diagnostics;
using System.IO;
using System.Media;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using FireTick.Models;
using FireTick.Controls;
using FireTick.Services;
using FireTick.UI;
using FireTick.ViewModels;
using Drawing = System.Drawing;
using WinForms = System.Windows.Forms;

namespace FireTick;

public partial class MainWindow : Window
{
    private const int WmHotkey = 0x0312;
    private const int HotkeyId = 0xB001;
    private const uint ModAlt = 0x0001;
    private const uint ModControl = 0x0002;
    private const uint VkT = 0x54;

    private readonly AppStore _store;
    private readonly MainViewModel _vm;
    private readonly AppData _data;
    private readonly DispatcherTimer _saveTimer;
    private readonly DispatcherTimer _toastTimer;

    private TodoTask? _pendingUndo;
    private int _pendingUndoIndex = -1;
    private bool _busy;
    private bool _saveWarningShown;
    private bool _ready;
    private int _filterToken;
    private bool _timerExpanded;
    private TodoTask? _dueTarget;
    private DateTime? _pendingDue;
    private Point _dragOrigin;
    private TodoTask? _dragCandidate;
    private bool _popupDragging;
    private Point _popupDragStart;
    private double _popupOffsetX;
    private double _popupOffsetY;
    private double _headlineBase = 33;
    private HwndSource? _hwndSource;
    private WinForms.NotifyIcon? _tray;

    public MainWindow(AppStore store, AppData data)
    {
        _store = store;
        _data = data;

        InitializeComponent();

        _vm = new MainViewModel(_data.Tasks);
        DataContext = _vm;

        _vm.Changed += (_, _) => ScheduleSave();

        _saveTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(450) };
        _saveTimer.Tick += (_, _) =>
        {
            _saveTimer.Stop();
            SaveNow();
        };

        _toastTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(5) };
        _toastTimer.Tick += (_, _) =>
        {
            _toastTimer.Stop();
            HideToast();
        };

        DateText.Text = BuildDateText();
        FilterHint.Text = "Ctrl + Alt + T 随时唤起";
        UpdateThemeButton();
        RestorePlacement();

        Loaded += OnLoaded;
        SourceInitialized += OnSourceInitialized;
        StateChanged += OnWindowStateChanged;
        SizeChanged += (_, _) => UpdateContentScale();
        Closing += OnClosing;
        PreviewKeyDown += OnPreviewKeyDown;

        AddBox.TextChanged += (_, _) => UpdatePlaceholder();
        UpdatePlaceholder();
        _ready = true;

        Timer.Finished += OnTimerFinished;
        Timer.MinimizeRequested += (_, _) => CollapseTimer(true);
        Timer.CloseRequested += (_, _) =>
        {
            if (_timerExpanded)
            {
                CollapseTimer(false);
            }
            else
            {
                TimerPopup.IsOpen = false;
            }
        };
    }

    private void UpdatePlaceholder() =>
        AddPlaceholder.Visibility = string.IsNullOrEmpty(AddBox.Text)
            ? Visibility.Visible
            : Visibility.Collapsed;

    // ==========================================================
    // 生命周期
    // ==========================================================

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        TrySetWindowIcon();
        StartTray();
        AddBox.Focus();
        UpdateFooter();
        UpdateEmptyState();

        Dispatcher.BeginInvoke(new Action(() => UpdateTabIndicator(false)), DispatcherPriority.Loaded);

        Wobble.SetStrength(AddBoxBorder, 0.45);
        Wobble.SetStrength(TabAll, 0.5);
        Wobble.SetStrength(TabActive, 0.5);
        Wobble.SetStrength(TabDone, 0.5);
        Wobble.SetStrength(ClockButton, 0.55);
        UpdateContentScale();
        UpdateDueChip();

        if (_store.IsFallback)
        {
            ShowToast($"默认位置不可写，数据改存到 {_store.DataDirectory}", canUndo: false);
        }

        Dispatcher.BeginInvoke(new Action(AnimateEntrance), DispatcherPriority.Background);
    }

    /// <summary>窗口出现时的刻字节奏：日期 → 标题 → 输入框 → 标签 → 任务。</summary>
    /// <summary>
    /// 三条并行轨道同时刻写：日期、标题、任务。
    /// 轨道之间只留几十毫秒的错位，看起来是一起开工而不是排队。
    /// </summary>
    private void AnimateEntrance()
    {
        DateText.Play(0, 24, 90);
        var headlineEnd = Headline.Play(40, 50, 150);

        AddBoxBorder.Opacity = 0;
        AddBoxBorder.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(280))
        {
            BeginTime = TimeSpan.FromMilliseconds(150),
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        });

        // 标签跟着标题轨道收尾
        var tabDelay = Math.Min(headlineEnd, 520);
        foreach (var tab in new FrameworkElement[] { TabAll, TabActive, TabDone })
        {
            if (FindCarveText(tab) is not { } tabText)
            {
                continue;
            }

            tab.Opacity = 0;
            tab.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(140))
            {
                BeginTime = TimeSpan.FromMilliseconds(tabDelay),
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
            });

            tabDelay = tabText.Play(tabDelay, 30, 60) + 24;
        }

        // 任务轨与标题几乎同时起步
        AnimateRows(70);
    }

    /// <summary>
    /// 任务文字按行接力，整体压在 0.9 秒左右；
    /// 与日期、标题三条轨道并行，互不等待。
    /// </summary>
    private void AnimateRows(double baseDelay)
    {
        TaskList.UpdateLayout();
        var limit = Math.Min(TaskList.Items.Count, 12);

        var rows = new List<(ListBoxItem Item, CarveText Carve)>();
        var totalChars = 0;

        for (var i = 0; i < limit; i++)
        {
            if (TaskList.ItemContainerGenerator.ContainerFromIndex(i) is not ListBoxItem item)
            {
                continue;
            }

            if (FindCarveText(item) is { } carve)
            {
                rows.Add((item, carve));
                totalChars += Math.Max(1, (carve.Text ?? string.Empty).Length);
            }
            else
            {
                Motion.Carve(item, baseDelay + i * 30, 380);
            }
        }

        if (rows.Count == 0)
        {
            return;
        }

        var charMs = Math.Clamp(900.0 / Math.Max(1, totalChars), 14, 38);
        var cursor = baseDelay;

        foreach (var (item, carve) in rows)
        {
            item.Opacity = 0;
            item.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(160))
            {
                BeginTime = TimeSpan.FromMilliseconds(cursor),
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
            });

            cursor = carve.Play(cursor, charMs, 70) + 30;
        }
    }

    private static CarveText? FindCarveText(DependencyObject root)
    {
        var count = VisualTreeHelper.GetChildrenCount(root);
        for (var i = 0; i < count; i++)
        {
            var child = VisualTreeHelper.GetChild(root, i);
            if (child is CarveText carve)
            {
                return carve;
            }

            if (FindCarveText(child) is { } nested)
            {
                return nested;
            }
        }

        return null;
    }

    private void OnSourceInitialized(object? sender, EventArgs e)
    {
        var handle = new WindowInteropHelper(this).Handle;
        _hwndSource = HwndSource.FromHwnd(handle);
        _hwndSource?.AddHook(WndProc);
        RegisterHotKey(handle, HotkeyId, ModControl | ModAlt, VkT);
        ApplyRoundedCorners(handle);
    }

    private void OnWindowStateChanged(object? sender, EventArgs e)
    {
        var maximized = WindowState == WindowState.Maximized;
        MaximizeButton.Content = maximized ? "\uE923" : "\uE922";
        MaximizeButton.ToolTip = maximized ? "还原" : "最大化";
    }

    private void OnClosing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        SaveNow();
        if (_store.LastError is { Length: > 0 } saveError)
        {
            // 关窗时对比 toast 更可靠：这里失败就是真的没存上
            MessageBox.Show(
                $"数据没能保存：{saveError}\n\n目录：{_store.DataDirectory}",
                "FireTick", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
        _saveTimer.Stop();
        _toastTimer.Stop();

        if (_hwndSource is not null)
        {
            UnregisterHotKey(new WindowInteropHelper(this).Handle, HotkeyId);
            _hwndSource.RemoveHook(WndProc);
            _hwndSource = null;
        }

        if (_tray is not null)
        {
            _tray.Visible = false;
            _tray.Dispose();
            _tray = null;
        }
    }

    // ==========================================================
    // 窗口外观与行为
    // ==========================================================

    private void TrySetWindowIcon()
    {
        try
        {
            var info = System.Windows.Application.GetResourceStream(
                new Uri("pack://application:,,,/Assets/app.ico"));
            if (info?.Stream is not null)
            {
                Icon = System.Windows.Media.Imaging.BitmapFrame.Create(info.Stream);
            }
        }
        catch
        {
            // 图标缺失不影响运行
        }
    }

    private void ApplyRoundedCorners(IntPtr handle)
    {
        try
        {
            var preference = 2; // DWMWCP_ROUND
            _ = DwmSetWindowAttribute(handle, 33, ref preference, sizeof(int));
        }
        catch
        {
            // Windows 10 及更早版本忽略
        }
    }

    private void StartTray()
    {
        try
        {
            _tray = new WinForms.NotifyIcon
            {
                Text = "FireTick · 任务清单",
                Visible = true,
                Icon = LoadTrayIcon(),
            };

            var menu = new WinForms.ContextMenuStrip();
            menu.Items.Add("打开窗口", null, (_, _) => RestoreFromTray());
            menu.Items.Add("新建任务", null, (_, _) =>
            {
                RestoreFromTray();
                AddBox.Focus();
            });
            menu.Items.Add("打开数据文件夹", null, (_, _) => OpenDataFolder());
            menu.Items.Add(new WinForms.ToolStripSeparator());
            menu.Items.Add("退出", null, (_, _) => Close());

            _tray.ContextMenuStrip = menu;
            _tray.DoubleClick += (_, _) => RestoreFromTray();
        }
        catch
        {
            _tray = null;
        }
    }

    private static Drawing.Icon LoadTrayIcon()
    {
        var info = System.Windows.Application.GetResourceStream(
            new Uri("pack://application:,,,/Assets/app.ico"));
        if (info?.Stream is null)
        {
            return Drawing.SystemIcons.Application;
        }

        using var stream = info.Stream;
        return new Drawing.Icon(stream, new Drawing.Size(32, 32));
    }

    private void OpenDataFolder()
    {
        try
        {
            Directory.CreateDirectory(_store.DataDirectory);
            Process.Start(new ProcessStartInfo
            {
                FileName = "explorer.exe",
                Arguments = $"\"{_store.DataDirectory}\"",
                UseShellExecute = true,
            });
        }
        catch
        {
            // 打不开资源管理器时忽略
        }
    }

    private void RestoreFromTray()
    {
        Show();
        if (WindowState == WindowState.Minimized)
        {
            WindowState = WindowState.Normal;
        }

        Activate();
        Topmost = true;
        Topmost = false;
        AddBox.Focus();
    }

    private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg == WmHotkey && wParam.ToInt32() == HotkeyId)
        {
            ToggleFromHotkey();
            handled = true;
        }

        return IntPtr.Zero;
    }

    private void ToggleFromHotkey()
    {
        if (IsVisible && WindowState != WindowState.Minimized && IsActive)
        {
            Hide();
            return;
        }

        RestoreFromTray();
    }

    private void TitleBar_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ClickCount == 2)
        {
            ToggleMaximize();
            return;
        }

        if (e.ButtonState != MouseButtonState.Pressed)
        {
            return;
        }

        try
        {
            DragMove();
        }
        catch (InvalidOperationException)
        {
            // 快速点击时偶发，忽略
        }
    }

    private void ToggleMaximize() =>
        WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;

    private void Minimize_Click(object sender, RoutedEventArgs e) => WindowState = WindowState.Minimized;

    private void Maximize_Click(object sender, RoutedEventArgs e) => ToggleMaximize();

    // ==========================================================
    // 定时
    // ==========================================================

    private void DueChip_Click(object sender, RoutedEventArgs e) => OpenDueEditor(DueChip, null);

    private void TaskDue_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is TodoTask task)
        {
            OpenDueEditor((FrameworkElement)sender, task);
        }
    }

    private void TaskDueText_Click(object sender, MouseButtonEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is TodoTask task)
        {
            OpenDueEditor((FrameworkElement)sender, task);
            e.Handled = true;
        }
    }

    private void OpenDueEditor(FrameworkElement anchor, TodoTask? task)
    {
        // 再点同一个图标/文字就收起
        if (DuePopup.IsOpen && ReferenceEquals(_dueTarget, task))
        {
            DuePopup.IsOpen = false;
            _dueTarget = null;
            return;
        }

        _dueTarget = task;
        var current = task?.DueAt ?? _pendingDue ?? DateTime.Today.AddHours(18);
        SetDueFields(current);

        DuePopup.PlacementTarget = anchor;
        DuePopup.IsOpen = true;

        Dispatcher.BeginInvoke(new Action(() =>
        {
            DueHour.Focus();
            DueHour.SelectAll();
        }), DispatcherPriority.Input);
    }

    private void SetDueFields(DateTime due)
    {
        DueYear.Text = due.Year.ToString("0000");
        DueMonth.Text = due.Month.ToString("00");
        DueDay.Text = due.Day.ToString("00");
        DueHour.Text = due.Hour.ToString("00");
        DueMinute.Text = due.Minute.ToString("00");
    }

    private void DueQuick_Click(object sender, RoutedEventArgs e)
    {
        var index = int.TryParse((sender as FrameworkElement)?.Tag as string, out var parsed) ? parsed : 0;
        var today = DateTime.Today;

        var due = index switch
        {
            0 => today.AddHours(18),
            1 => today.AddDays(1).AddHours(9),
            2 => today.AddDays(1).AddHours(18),
            _ => NextMonday(today).AddHours(9),
        };

        SetDueFields(due);
        DueHour.Focus();
        DueHour.SelectAll();
    }

    private static DateTime NextMonday(DateTime from)
    {
        var delta = ((int)DayOfWeek.Monday - (int)from.DayOfWeek + 7) % 7;
        return from.AddDays(delta == 0 ? 7 : delta);
    }

    private void DueSegment_Wheel(object sender, MouseWheelEventArgs e)
    {
        if (sender is not TextBox box)
        {
            return;
        }

        StepDueField(box, e.Delta > 0 ? 1 : -1);
        e.Handled = true;
    }

    private void DueSegment_KeyDown(object sender, KeyEventArgs e)
    {
        if (sender is not TextBox box)
        {
            return;
        }

        switch (e.Key)
        {
            case Key.Up:
                StepDueField(box, 1);
                e.Handled = true;
                break;
            case Key.Down:
                StepDueField(box, -1);
                e.Handled = true;
                break;
            case Key.Enter:
                DueOk_Click(sender, e);
                e.Handled = true;
                break;
            case Key.Escape:
                DuePopup.IsOpen = false;
                e.Handled = true;
                break;
        }
    }

    private void DueSegment_TextInput(object sender, TextCompositionEventArgs e)
    {
        foreach (var ch in e.Text)
        {
            if (!char.IsDigit(ch))
            {
                e.Handled = true;
                return;
            }
        }
    }

    private void DueSegment_GotFocus(object sender, RoutedEventArgs e)
    {
        if (sender is TextBox box)
        {
            box.SelectAll();
        }
    }

    /// <summary>滚轮/方向键步进：时、分、月循环，年与日按边界夹取。</summary>
    private void StepDueField(TextBox box, int delta)
    {
        var tag = box.Tag as string ?? "minute";
        var isYear = tag == "year";

        var (min, max) = tag switch
        {
            "year" => (2020, 2100),
            "month" => (1, 12),
            "day" => (1, DaysInCurrentMonth()),
            "hour" => (0, 23),
            _ => (0, 59),
        };

        var current = ParseField(box.Text, min, min, max);
        var next = current + delta;

        if (next > max)
        {
            next = min;
        }
        else if (next < min)
        {
            next = max;
        }

        box.Text = isYear ? next.ToString("0000") : next.ToString("00");
        NormalizeDueDay();
    }

    private void NormalizeDueDay()
    {
        var max = DaysInCurrentMonth();
        var day = ParseField(DueDay.Text, 1, 1, max);
        DueDay.Text = day.ToString("00");
    }

    private int DaysInCurrentMonth()
    {
        var year = ParseField(DueYear.Text, DateTime.Now.Year, 2020, 2100);
        var month = ParseField(DueMonth.Text, DateTime.Now.Month, 1, 12);
        return DateTime.DaysInMonth(year, month);
    }

    private static int ParseField(string? text, int fallback, int min, int max)
    {
        if (!int.TryParse((text ?? string.Empty).Trim(), out var value))
        {
            return Math.Clamp(fallback, min, max);
        }

        return Math.Clamp(value, min, max);
    }

    private void DueOk_Click(object sender, RoutedEventArgs e)
    {
        var year = ParseField(DueYear.Text, DateTime.Now.Year, 2020, 2100);
        var month = ParseField(DueMonth.Text, DateTime.Now.Month, 1, 12);
        var day = ParseField(DueDay.Text, DateTime.Now.Day, 1, DateTime.DaysInMonth(year, month));
        var hour = ParseField(DueHour.Text, 18, 0, 23);
        var minute = ParseField(DueMinute.Text, 0, 0, 59);

        ApplyDue(new DateTime(year, month, day, hour, minute, 0));
    }

    private void DueClear_Click(object sender, RoutedEventArgs e) => ApplyDue(null);

    private void ApplyDue(DateTime? due)
    {
        if (_dueTarget is { } task)
        {
            task.DueAt = due;
            _vm.RaiseChanged();
            ScheduleSave();
        }
        else
        {
            _pendingDue = due;
            UpdateDueChip();
        }

        DuePopup.IsOpen = false;
        _dueTarget = null;
    }

    private void UpdateDueChip()
    {
        DueChipText.Text = _pendingDue is { } due ? TodoTask.FormatDue(due) : "定时";
        DueChip.Style = (Style)FindResource(_pendingDue is null ? "DueChipIdle" : "DueChipSet");
    }

    private void Clock_Click(object sender, RoutedEventArgs e)
    {
        if (_timerExpanded)
        {
            CollapseTimer(false);
            return;
        }

        if (TimerPopup.IsOpen)
        {
            TimerPopup.IsOpen = false;
            return;
        }

        ExpandTimer();
    }

    /// <summary>展开：任务列向左收窄，计时面板在右侧展开，并把控件从悬浮窗搬到舞台。</summary>
    private void ExpandTimer()
    {
        if (_timerExpanded)
        {
            return;
        }

        _timerExpanded = true;
        TimerPopup.IsOpen = false;

        TimerCompactHost.Child = null;
        TimerStageScaler.Child = Timer;
        Timer.SetExpanded(true);

        ProgressBlock.Visibility = Visibility.Visible;
        ProgressBlock.BeginAnimation(OpacityProperty, new DoubleAnimation(0, TimeSpan.FromMilliseconds(200))
        {
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseIn },
        });
        Dispatcher.BeginInvoke(new Action(() =>
        {
            if (ProgressBlock.Opacity <= 0.05)
            {
                ProgressBlock.Visibility = Visibility.Collapsed;
            }
        }), DispatcherPriority.Background);

        var target = Math.Clamp(Stage.ActualWidth * 0.55, 420, 640);
        TimerStage.BeginAnimation(WidthProperty, new DoubleAnimation(target, TimeSpan.FromMilliseconds(540))
        {
            EasingFunction = new BackEase { Amplitude = 0.22, EasingMode = EasingMode.EaseOut },
        });

        Headline.BeginAnimation(CarveText.FontSizeProperty,
            new DoubleAnimation(25, TimeSpan.FromMilliseconds(360))
            {
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
            });

        var slide = new TranslateTransform(26, 0);
        TimerStageScaler.RenderTransform = slide;
        TimerStageScaler.Opacity = 0;
        TimerStageScaler.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(360))
        {
            BeginTime = TimeSpan.FromMilliseconds(150),
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
        });
        slide.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(26, 0, TimeSpan.FromMilliseconds(520))
        {
            BeginTime = TimeSpan.FromMilliseconds(120),
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        });
    }

    /// <summary>收起：右栏归零；toCompact 为真时把同一个计时面板挂回小窗。</summary>
    private void CollapseTimer(bool toCompact)
    {
        if (!_timerExpanded)
        {
            return;
        }

        _timerExpanded = false;

        Headline.BeginAnimation(CarveText.FontSizeProperty,
            new DoubleAnimation(33, TimeSpan.FromMilliseconds(360))
            {
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
            });

        ProgressBlock.Visibility = Visibility.Visible;
        ProgressBlock.BeginAnimation(OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(260))
        {
            BeginTime = TimeSpan.FromMilliseconds(120),
        });

        var collapse = new DoubleAnimation(TimerStage.ActualWidth, 0, TimeSpan.FromMilliseconds(320))
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseIn },
        };
        collapse.Completed += (_, _) =>
        {
            TimerStageScaler.Child = null;

            if (!toCompact)
            {
                return;
            }

            Timer.SetExpanded(false);
            TimerCompactHost.Child = Timer;
            TimerPopup.PlacementTarget = ClockButton;
            TimerPopup.HorizontalOffset = -222;
            TimerPopup.IsOpen = true;
        };
        TimerStage.BeginAnimation(WidthProperty, collapse);
    }

    private void OnTimerFinished(object? sender, EventArgs e)
    {
        ShowToast("计时结束", canUndo: false);
        try
        {
            SystemSounds.Exclamation.Play();
        }
        catch
        {
            // 没有音频设备时忽略
        }
    }
    private void Close_Click(object sender, RoutedEventArgs e) => Close();

    private void UpdateThemeButton()
    {
        ThemeButton.Content = ThemeManager.IsDark ? BuildSunIcon() : BuildMoonIcon();
        ThemeButton.ToolTip = ThemeManager.IsDark ? "切换到日间模式" : "切换到夜间模式";
    }

    /// <summary>
    /// 月牙：大圆减去偏移的小圆，得到外缘圆润、内缘更弯、两端带尖的形状。
    /// 比贝塞尔手调更接近真实月亮。
    /// </summary>
    private static System.Windows.Shapes.Path BuildMoonIcon()
    {
        var outer = new EllipseGeometry(new Point(12, 12), 10, 10);
        var inner = new EllipseGeometry(new Point(17.4, 12), 9.3, 9.3);

        var crescent = new CombinedGeometry(GeometryCombineMode.Exclude, outer, inner);
        crescent.Freeze();

        var moon = new System.Windows.Shapes.Path
        {
            Data = crescent,
            Stretch = Stretch.Uniform,
            Width = 15,
            Height = 15,
            RenderTransformOrigin = new Point(0.5, 0.5),
            RenderTransform = new RotateTransform(-25),
            StrokeThickness = 0,
        };
        moon.SetResourceReference(System.Windows.Shapes.Shape.FillProperty, "InkSoftBrush");
        return moon;
    }

    private static System.Windows.Shapes.Path BuildSunIcon()
    {
        var sun = new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse(
                "M12,7.5 A4.5,4.5 0 1 1 12,16.5 A4.5,4.5 0 1 1 12,7.5 Z " +
                "M12,1.5 L12,4 M12,20 L12,22.5 M1.5,12 L4,12 M20,12 L22.5,12 " +
                "M4.6,4.6 L6.4,6.4 M17.6,17.6 L19.4,19.4 M4.6,19.4 L6.4,17.6 M17.6,6.4 L19.4,4.6"),
            Stretch = Stretch.Uniform,
            Width = 15,
            Height = 15,
            Fill = null,
        };
        sun.SetResourceReference(System.Windows.Shapes.Shape.StrokeProperty, "InkSoftBrush");
        sun.StrokeThickness = 1.4;
        return sun;
    }

    /// <summary>大窗口（全屏）时任务区放大，避免内容挤在中间一小条。</summary>
    private void UpdateContentScale()
    {
        var wide = ActualWidth >= 1180;
        _headlineBase = wide ? 38 : 33;

        System.Windows.Application.Current.Resources["HeadlineSize"] = _headlineBase;
        System.Windows.Application.Current.Resources["DateSize"] = wide ? 13.5 : 12.5;
        System.Windows.Application.Current.Resources["TaskTitleSize"] = wide ? 16.5 : 15;

        TaskPane.MaxWidth = wide ? 880 : 720;
    }

    private void TimerCompactHost_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        _popupDragging = true;
        _popupDragStart = PointToScreen(e.GetPosition(this));
        _popupOffsetX = TimerPopup.HorizontalOffset;
        _popupOffsetY = TimerPopup.VerticalOffset;
        TimerCompactHost.CaptureMouse();
        e.Handled = true;
    }

    private void TimerCompactHost_MouseMove(object sender, MouseEventArgs e)
    {
        if (!_popupDragging || e.LeftButton != MouseButtonState.Pressed)
        {
            return;
        }

        var now = PointToScreen(e.GetPosition(this));
        var dpi = VisualTreeHelper.GetDpi(this);
        TimerPopup.HorizontalOffset = _popupOffsetX + (now.X - _popupDragStart.X) / dpi.DpiScaleX;
        TimerPopup.VerticalOffset = _popupOffsetY + (now.Y - _popupDragStart.Y) / dpi.DpiScaleY;
    }

    private void TimerCompactHost_MouseLeftButtonUp(object sender, MouseButtonEventArgs e)
    {
        _popupDragging = false;
        TimerCompactHost.ReleaseMouseCapture();
    }

    private void Theme_Click(object sender, RoutedEventArgs e)
    {
        // 以按钮为圆心做圆形扩散：先盖住旧配色，再用「矩形减去圆」的裁剪把新配色从圆心露出来
        var snapshot = CaptureWindow();
        var center = GetThemeOrigin();

        if (snapshot is not null)
        {
            var width = Root.ActualWidth;
            var height = Root.ActualHeight;
            // 用最远「角」的欧氏距离，而不是 max(dx, dy)：否则对角线角落会残留一块旧配色
            var dxMax = Math.Max(center.X, width - center.X);
            var dyMax = Math.Max(center.Y, height - center.Y);
            var maxRadius = Math.Sqrt(dxMax * dxMax + dyMax * dyMax) + 12;

            var hole = new EllipseGeometry(center, 0, 0);
            var inverse = new CombinedGeometry(
                GeometryCombineMode.Exclude,
                new RectangleGeometry(new Rect(0, 0, width, height)),
                hole);

            ThemeOverlay.Children.Clear();
            ThemeOverlay.Children.Add(new Image
            {
                Source = snapshot,
                Width = width,
                Height = height,
                Stretch = Stretch.Fill,
            });
            ThemeOverlay.Clip = inverse;
            ThemeOverlay.Opacity = 1;
            ThemeOverlay.Visibility = Visibility.Visible;

            var grow = new DoubleAnimation(0, maxRadius, TimeSpan.FromMilliseconds(620))
            {
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseInOut },
                FillBehavior = FillBehavior.HoldEnd,
            };
            grow.Completed += (_, _) =>
            {
                ThemeOverlay.Children.Clear();
                ThemeOverlay.Clip = null;
                ThemeOverlay.BeginAnimation(OpacityProperty, null);
                ThemeOverlay.Opacity = 1;
                ThemeOverlay.Visibility = Visibility.Collapsed;
            };
            hole.BeginAnimation(EllipseGeometry.RadiusXProperty, grow);
            hole.BeginAnimation(EllipseGeometry.RadiusYProperty, grow);

            // 收尾：最后 40% 让旧画面同步淡掉，避免残留的尖角突然消失
            ThemeOverlay.BeginAnimation(OpacityProperty, new DoubleAnimation(1, 0, TimeSpan.FromMilliseconds(250))
            {
                BeginTime = TimeSpan.FromMilliseconds(370),
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseInOut },
            });
        }

        ThemeManager.Apply(!ThemeManager.IsDark);
        _data.Theme = ThemeManager.IsDark ? "dark" : "light";
        UpdateThemeButton();
        ScheduleSave();
    }

    /// <summary>取主题按钮中心在根布局中的坐标，作为扩散圆心。</summary>
    private Point GetThemeOrigin()
    {
        try
        {
            var local = new Point(ThemeButton.ActualWidth / 2, ThemeButton.ActualHeight / 2);
            return ThemeButton.TranslatePoint(local, Root);
        }
        catch
        {
            return new Point(Root.ActualWidth / 2, 24);
        }
    }

    private RenderTargetBitmap? CaptureWindow()
    {
        var dpi = VisualTreeHelper.GetDpi(this);
        var width = (int)Math.Ceiling(ActualWidth * dpi.DpiScaleX);
        var height = (int)Math.Ceiling(ActualHeight * dpi.DpiScaleY);
        if (width <= 0 || height <= 0)
        {
            return null;
        }

        try
        {
            var bitmap = new RenderTargetBitmap(width, height, dpi.PixelsPerInchX, dpi.PixelsPerInchY,
                PixelFormats.Pbgra32);
            bitmap.Render(this);
            bitmap.Freeze();
            return bitmap;
        }
        catch
        {
            return null;
        }
    }

    private void OnPreviewKeyDown(object sender, KeyEventArgs e)
    {
        var ctrl = (Keyboard.Modifiers & ModifierKeys.Control) == ModifierKeys.Control;

        if (ctrl && e.Key == Key.N)
        {
            AddBox.Focus();
            AddBox.SelectAll();
            e.Handled = true;
        }
        else if (ctrl && e.Key == Key.K)
        {
            // 命令面板的轻量版：直接聚焦搜索框
            SearchBox.Focus();
            SearchBox.SelectAll();
            e.Handled = true;
        }
        else if (e.Key == Key.Escape && SearchBox.IsKeyboardFocusWithin)
        {
            SearchBox.Clear();
            Keyboard.ClearFocus();
            e.Handled = true;
        }
        else if (e.Key == Key.Escape && TimerPopup.IsOpen)
        {
            TimerPopup.IsOpen = false;
            e.Handled = true;
        }

        else if (e.Key == Key.F5)
        {
            // 重播入场动效，方便回看刻字过程
            AnimateEntrance();
            e.Handled = true;
        }

        else if (ctrl && e.Key == Key.W)
        {
            Close();
            e.Handled = true;
        }
    }

    // ==========================================================
    // 新增任务
    // ==========================================================

    private void AddBox_KeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter)
        {
            AddTask();
            e.Handled = true;
        }
        else if (e.Key == Key.Escape)
        {
            AddBox.Clear();
            AddPriority.IsChecked = false;
            Keyboard.ClearFocus();
            e.Handled = true;
        }
    }

    private void Add_Click(object sender, RoutedEventArgs e) => AddTask();

    private void AddTask()
    {
        var text = (AddBox.Text ?? string.Empty).Trim();
        if (text.Length == 0)
        {
            ShakeAddBox();
            AddBox.Focus();
            return;
        }

        var important = AddPriority.IsChecked == true;
        if (_vm.Filter == TaskFilter.Done)
        {
            TabAll.IsChecked = true;
        }

        var task = _vm.Add(text, important, _pendingDue);
        _pendingDue = null;
        UpdateDueChip();
        AddBox.Clear();
        AddPriority.IsChecked = false;
        AddBox.Focus();

        Dispatcher.BeginInvoke(new Action(() =>
        {
            TaskList.ScrollIntoView(task);
            UpdateEmptyState();
            UpdateFooter();

            if (TaskList.ItemContainerGenerator.ContainerFromItem(task) is ListBoxItem item)
            {
                FindCarveText(item)?.Play(40, 34, 80);
                Motion.DropIn(item);
            }
        }), DispatcherPriority.Background);

        ScheduleSave();
    }

    private void ShakeAddBox()
    {
        if (AddBoxBorder.RenderTransform is not TranslateTransform transform)
        {
            transform = new TranslateTransform();
            AddBoxBorder.RenderTransform = transform;
        }

        var animation = new DoubleAnimationUsingKeyFrames
        {
            Duration = TimeSpan.FromMilliseconds(280),
        };
        animation.KeyFrames.Add(new LinearDoubleKeyFrame(0, KeyTime.FromTimeSpan(TimeSpan.Zero)));
        animation.KeyFrames.Add(new EasingDoubleKeyFrame(-7, KeyTime.FromTimeSpan(TimeSpan.FromMilliseconds(70))));
        animation.KeyFrames.Add(new EasingDoubleKeyFrame(6, KeyTime.FromTimeSpan(TimeSpan.FromMilliseconds(140))));
        animation.KeyFrames.Add(new EasingDoubleKeyFrame(-4, KeyTime.FromTimeSpan(TimeSpan.FromMilliseconds(205))));
        animation.KeyFrames.Add(new EasingDoubleKeyFrame(0, KeyTime.FromTimeSpan(TimeSpan.FromMilliseconds(280))));

        transform.BeginAnimation(TranslateTransform.XProperty, animation);
    }

    // ==========================================================
    // 任务交互
    // ==========================================================

    private void TaskCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (!IsLoaded || _busy)
        {
            return;
        }

        _busy = true;
        try
        {
            _vm.RaiseChanged(refreshView: _vm.Filter != TaskFilter.All);
            UpdateFooter();
            UpdateEmptyState();
        }
        finally
        {
            _busy = false;
        }

        if (sender is CheckBox { DataContext: TodoTask task } box && box.IsChecked == true)
        {
            AnimateStrike(task);
        }

        ScheduleSave();
    }

    /// <summary>完成时把划线从左往右"写"出来，而不是瞬间出现。</summary>
    private void AnimateStrike(TodoTask task)
    {
        if (TaskList.ItemContainerGenerator.ContainerFromItem(task) is not ListBoxItem container)
        {
            return;
        }

        if (FindCarveText(container) is not { } carve)
        {
            return;
        }

        carve.BeginAnimation(CarveText.StrikeProgressProperty, null);
        carve.StrikeProgress = 0;
        carve.BeginAnimation(CarveText.StrikeProgressProperty,
            new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(720))
            {
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseInOut },
            });
    }

    private void TaskImportant_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not TodoTask task)
        {
            return;
        }

        task.Important = !task.Important;
        _vm.RaiseChanged();
        ScheduleSave();
    }

    private void TaskDelete_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not TodoTask task)
        {
            return;
        }

        DeleteTask(task);
    }

    private void DeleteTask(TodoTask task)
    {
        var index = _vm.Tasks.IndexOf(task);
        if (index < 0)
        {
            return;
        }

        _vm.Remove(task);
        _pendingUndo = task;
        _pendingUndoIndex = index;

        ShowToast($"已删除「{Ellipsize(task.Title, 18)}」");
        UpdateFooter();
        UpdateEmptyState();
        ScheduleSave();
    }

    /// <summary>鼠标在任务行内移动时，行会轻微倾斜并跟随光标，离开时弹性归位。</summary>
    private void TaskRow_MouseMove(object sender, MouseEventArgs e)
    {
        if (sender is not FrameworkElement row)
        {
            return;
        }

        var group = EnsureTilt(row);

        if (row.ActualWidth < 1 || row.ActualHeight < 1)
        {
            return;
        }

        var position = e.GetPosition(row);
        var nx = Math.Clamp((position.X / row.ActualWidth - 0.5) * 2, -1, 1);
        var ny = Math.Clamp((position.Y / row.ActualHeight - 0.5) * 2, -1, 1);

        ApplyRowTilt(group, nx, ny, 110,
            new CubicEase { EasingMode = EasingMode.EaseOut });
    }

    private void TaskList_PreviewMouseDown(object sender, MouseButtonEventArgs e)
    {
        _dragOrigin = e.GetPosition(this);
        var container = ItemsControl.ContainerFromElement(TaskList, (DependencyObject)e.OriginalSource) as ListBoxItem;
        _dragCandidate = container?.DataContext as TodoTask;
    }

    private void TaskList_PreviewMouseMove(object sender, MouseEventArgs e)
    {
        if (e.LeftButton != MouseButtonState.Pressed || _dragCandidate is null)
        {
            return;
        }

        var delta = e.GetPosition(this) - _dragOrigin;
        if (Math.Abs(delta.X) < 9 && Math.Abs(delta.Y) < 9)
        {
            return;
        }

        var task = _dragCandidate;
        _dragCandidate = null;
        DragDrop.DoDragDrop(TaskList, new DataObject("TodoTask", task), DragDropEffects.Move);
    }

    // ==========================================================
    // 拖拽排序
    // ==========================================================

    private void TaskList_DragOver(object sender, DragEventArgs e)
    {
        if (!e.Data.GetDataPresent("TodoTask") || ItemAt(e.GetPosition(TaskList)) is not { } container)
        {
            HideDropLine();
            e.Effects = DragDropEffects.None;
            e.Handled = true;
            return;
        }

        var before = e.GetPosition(container).Y < container.ActualHeight / 2;
        ShowDropLine(container, before);
        e.Effects = DragDropEffects.Move;
        e.Handled = true;
    }

    private void TaskList_DragLeave(object sender, DragEventArgs e) => HideDropLine();

    private void TaskList_Drop(object sender, DragEventArgs e)
    {
        HideDropLine();

        if (e.Data.GetData("TodoTask") is not TodoTask dragged)
        {
            return;
        }

        var container = ItemAt(e.GetPosition(TaskList));
        if (container?.DataContext is not TodoTask target || ReferenceEquals(target, dragged))
        {
            return;
        }

        var before = e.GetPosition(container).Y < container.ActualHeight / 2;
        MoveTask(dragged, target, before);
        e.Handled = true;
    }

    private ListBoxItem? ItemAt(Point position)
    {
        var hit = TaskList.InputHitTest(position) as DependencyObject;
        while (hit is not null and not ListBoxItem)
        {
            hit = VisualTreeHelper.GetParent(hit);
        }

        return hit as ListBoxItem;
    }

    private void ShowDropLine(ListBoxItem container, bool before)
    {
        var offset = container.TranslatePoint(new Point(0, before ? 0 : container.ActualHeight), ListHost);
        DropLine.Margin = new Thickness(0, Math.Max(0, offset.Y - 1), 0, 0);
        DropLine.Width = container.ActualWidth;
        DropLine.Visibility = Visibility.Visible;
    }

    private void HideDropLine() => DropLine.Visibility = Visibility.Collapsed;

    /// <summary>把任务移动到目标项之前/之后；列表被筛选时也保持其它任务的相对顺序。</summary>
    private void MoveTask(TodoTask dragged, TodoTask target, bool before)
    {
        var tasks = _vm.Tasks;
        var from = tasks.IndexOf(dragged);
        if (from < 0)
        {
            return;
        }

        tasks.RemoveAt(from);

        var index = tasks.IndexOf(target);
        if (index < 0)
        {
            index = tasks.Count;
        }

        var insert = before ? index : index + 1;
        tasks.Insert(Math.Clamp(insert, 0, tasks.Count), dragged);

        _vm.RaiseChanged();
        ScheduleSave();
    }
    private void Timer_DragOver(object sender, DragEventArgs e)
    {
        e.Effects = e.Data.GetDataPresent("TodoTask") ? DragDropEffects.Move : DragDropEffects.None;
        e.Handled = true;
    }

    private void Timer_Drop(object sender, DragEventArgs e)
    {
        if (e.Data.GetData("TodoTask") is not TodoTask task)
        {
            return;
        }

        if (task.DueAt is not { } due)
        {
            ShowToast("这条任务没有设置定时", canUndo: false);
            return;
        }

        if (!_timerExpanded && !TimerPopup.IsOpen)
        {
            ExpandTimer();
        }

        Timer.StartCountdownTo(due);
        ShowToast($"开始倒计时 · {task.Title}", canUndo: false);
        e.Handled = true;
    }
    private void TaskRow_MouseLeave(object sender, MouseEventArgs e)
    {
        if (sender is not FrameworkElement row)
        {
            return;
        }

        var group = EnsureTilt(row);

        ApplyRowTilt(group, 0, 0, 460,
            new ElasticEase { Oscillations = 1, Springiness = 7, EasingMode = EasingMode.EaseOut });
    }

    /// <summary>模板里声明的 Transform 会被 WPF 冻结，无法动画；这里按需创建一份可动画的。</summary>
    private static TransformGroup EnsureTilt(FrameworkElement row)
    {
        if (row.RenderTransform is TransformGroup existing && !existing.IsFrozen && existing.Children.Count >= 2)
        {
            return existing;
        }

        var group = new TransformGroup();
        group.Children.Add(new RotateTransform());
        group.Children.Add(new TranslateTransform());
        row.RenderTransform = group;
        row.RenderTransformOrigin = new Point(0.5, 0.5);
        return group;
    }
    private static void ApplyRowTilt(TransformGroup group, double nx, double ny,
        double milliseconds, IEasingFunction easing)
    {
        if (group.Children.Count < 2)
        {
            return;
        }

        var rotate = (RotateTransform)group.Children[0];
        var translate = (TranslateTransform)group.Children[1];
        var duration = TimeSpan.FromMilliseconds(milliseconds);

        rotate.BeginAnimation(RotateTransform.AngleProperty,
            new DoubleAnimation(nx * 0.6, duration) { EasingFunction = easing });
        translate.BeginAnimation(TranslateTransform.XProperty,
            new DoubleAnimation(nx * 2.4, duration) { EasingFunction = easing });
        translate.BeginAnimation(TranslateTransform.YProperty,
            new DoubleAnimation(ny * 1.2, duration) { EasingFunction = easing });
    }
    private void TaskRow_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ClickCount < 2)
        {
            return;
        }

        if ((sender as FrameworkElement)?.DataContext is not TodoTask task || task.Done)
        {
            return;
        }

        BeginEdit(task);
        e.Handled = true;
    }

    private void BeginEdit(TodoTask target)
    {
        foreach (var other in _vm.Tasks.Where(t => t.IsEditing && !ReferenceEquals(t, target)))
        {
            CommitEdit(other);
        }

        target.EditTitle = target.Title;
        target.IsEditing = true;
    }

    private void CommitEdit(TodoTask task)
    {
        if (!task.IsEditing)
        {
            return;
        }

        var title = (task.EditTitle ?? string.Empty).Trim();
        task.IsEditing = false;

        if (title.Length == 0 || title == task.Title)
        {
            return;
        }

        task.Title = title;
        _vm.RaiseChanged();
        ScheduleSave();
    }

    private void TaskEdit_KeyDown(object sender, KeyEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not TodoTask task)
        {
            return;
        }

        if (e.Key == Key.Enter)
        {
            CommitEdit(task);
            TaskList.Focus();
            e.Handled = true;
        }
        else if (e.Key == Key.Escape)
        {
            task.IsEditing = false;
            TaskList.Focus();
            e.Handled = true;
        }
    }

    private void TaskEdit_LostFocus(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is TodoTask task)
        {
            CommitEdit(task);
        }
    }

    private void TaskEdit_IsVisibleChanged(object sender, DependencyPropertyChangedEventArgs e)
    {
        if (sender is TextBox box && e.NewValue is true)
        {
            box.Dispatcher.BeginInvoke(new Action(() =>
            {
                box.Focus();
                box.SelectAll();
            }), DispatcherPriority.Input);
        }
    }

    /// <summary>三个标签的指示条：用回弹缓动滑到当前标签下方。</summary>
    private void UpdateTabIndicator(bool animate, RadioButton? tab = null)
    {
        if (!IsLoaded || _vm is null)
        {
            return;
        }

        tab ??= _vm.Filter switch
        {
            TaskFilter.Active => TabActive,
            TaskFilter.Done => TabDone,
            _ => TabAll,
        };

        if (tab.ActualWidth <= 0)
        {
            return;
        }

        double x;
        double width;
        try
        {
            x = tab.TranslatePoint(new Point(0, 0), TabHost).X;
            width = tab.ActualWidth;
        }
        catch
        {
            return;
        }

        if (!animate)
        {
            TabIndicator.BeginAnimation(WidthProperty, null);
            TabIndicatorSlide.BeginAnimation(TranslateTransform.XProperty, null);
            TabIndicator.Width = width;
            TabIndicatorSlide.X = x;
            return;
        }

        TabIndicator.BeginAnimation(WidthProperty, new DoubleAnimation(width, TimeSpan.FromMilliseconds(300))
        {
            EasingFunction = new BackEase { Amplitude = 0.4, EasingMode = EasingMode.EaseOut },
        });
        TabIndicatorSlide.BeginAnimation(TranslateTransform.XProperty,
            new DoubleAnimation(x, TimeSpan.FromMilliseconds(430))
            {
                EasingFunction = new BackEase { Amplitude = 0.55, EasingMode = EasingMode.EaseOut },
            });
    }

    private void TabHost_SizeChanged(object sender, SizeChangedEventArgs e) => UpdateTabIndicator(false);
    private void Filter_Checked(object sender, RoutedEventArgs e)
    {
        if (!IsLoaded || _vm is null)
        {
            return;
        }

        var tag = (sender as FrameworkElement)?.Tag as string;
        var next = tag switch
        {
            "Active" => TaskFilter.Active,
            "Done" => TaskFilter.Done,
            _ => TaskFilter.All,
        };

        UpdateTabIndicator(true, sender as RadioButton);

        if (next == _vm.Filter)
        {
            return;
        }

        // 换页：旧列表先淡出并轻微上移，换完数据再淡入 + 逐字刻写
        try
        {
        var slide = ListSlide;
        var token = ++_filterToken;

        void Apply()
        {
            if (token != _filterToken)
            {
                return;
            }

            _vm.Filter = next;
            UpdateEmptyState();
            UpdateFooter();

            ListHost.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(200))
            {
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
            });
            slide.BeginAnimation(TranslateTransform.YProperty,
                new DoubleAnimation(8, 0, TimeSpan.FromMilliseconds(240))
                {
                    EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
                });

            Dispatcher.BeginInvoke(new Action(() => AnimateRows(40)), DispatcherPriority.Render);
        }

        var fadeOut = new DoubleAnimation(1, 0, TimeSpan.FromMilliseconds(110))
        {
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseIn },
        };
        fadeOut.Completed += (_, _) => Apply();
        slide.BeginAnimation(TranslateTransform.YProperty,
            new DoubleAnimation(0, -6, TimeSpan.FromMilliseconds(110))
            {
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseIn },
            });
        ListHost.BeginAnimation(OpacityProperty, fadeOut);
        }
        catch (Exception)
        {
            _vm.Filter = next;
            UpdateEmptyState();
            UpdateFooter();
            ListHost.Opacity = 1;
            Dispatcher.BeginInvoke(new Action(() => AnimateRows(0)), DispatcherPriority.Render);
        }
    }

    private void ClearDone_Click(object sender, RoutedEventArgs e)
    {
        if (_vm.DoneCount == 0)
        {
            return;
        }

        _vm.ClearCompleted();
        _pendingUndo = null;
        UpdateEmptyState();
        UpdateFooter();
        ScheduleSave();
    }

    // ==========================================================
    // 界面状态
    // ==========================================================

    private void UpdateFooter()
    {
        ClearDoneButton.IsEnabled = _vm.DoneCount > 0;
        UpdateSearchHint();
        UpdateProgress();
    }

    // ==========================================================
    // 搜索（标题 + 备注，和筛选是"与"的关系）
    // ==========================================================

    private void SearchBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (!_ready)
        {
            return;
        }

        _vm.SearchText = SearchBox.Text ?? string.Empty;
        UpdateSearchHint();
        UpdateEmptyState();
    }

    private void UpdateSearchHint()
    {
        if (!_ready)
        {
            return;
        }

        FilterHint.Text = string.IsNullOrWhiteSpace(_vm.SearchText)
            ? "Ctrl + K 搜索"
            : $"匹配 {_vm.VisibleCount} 条 · Esc 退出";
    }

    /// <summary>进度条平滑生长，而不是数字一跳。</summary>
    private void UpdateProgress(bool animate = true)
    {
        const double trackWidth = 150;
        var target = _vm.Total == 0 ? 0 : trackWidth * _vm.DoneCount / _vm.Total;

        if (animate && IsLoaded)
        {
            ProgressFill.BeginAnimation(WidthProperty, new DoubleAnimation(target, TimeSpan.FromMilliseconds(420))
            {
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
            });
            return;
        }

        ProgressFill.Width = target;
    }

    private void UpdateEmptyState()
    {
        if (_vm.Total == 0)
        {
            EmptyTitle.Text = "还没有任务。";
            EmptyHint.Text = "在上面写下今天要做的第一件事，然后按回车。";
            return;
        }

        if (_vm.Filter == TaskFilter.Done)
        {
            EmptyTitle.Text = "还没有完成的任务。";
            EmptyHint.Text = "勾选任务左边的圆圈，它就会出现在这里。";
            return;
        }

        EmptyTitle.Text = "这一栏是空的。";
        EmptyHint.Text = "换一个筛选看看，或者添加一条新任务。";
    }

    private void ShowToast(string message, bool canUndo = true)
    {
        ToastText.Text = message;
        UndoButton.Visibility = canUndo ? Visibility.Visible : Visibility.Collapsed;
        Toast.Visibility = Visibility.Visible;
        Toast.Opacity = 0;

        Toast.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(220))
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        });
        Motion.SlideFadeIn(Toast, 14);

        _toastTimer.Stop();
        _toastTimer.Start();
    }

    private void HideToast()
    {
        Toast.BeginAnimation(OpacityProperty, new DoubleAnimation(0, TimeSpan.FromMilliseconds(200))
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseIn },
        });
        Motion.SlideFadeOut(Toast, 10, () =>
        {
            Toast.Visibility = Visibility.Collapsed;
            _pendingUndo = null;
        });
    }

    private void Undo_Click(object sender, RoutedEventArgs e)
    {
        if (_pendingUndo is null)
        {
            return;
        }

        var task = _pendingUndo;
        var index = Math.Clamp(_pendingUndoIndex, 0, _vm.Tasks.Count);
        _pendingUndo = null;
        _toastTimer.Stop();

        if (!_vm.Tasks.Contains(task))
        {
            _vm.Tasks.Insert(index, task);
        }

        _vm.RaiseChanged();
        UpdateFooter();
        UpdateEmptyState();
        ScheduleSave();
        HideToast();
    }

    private static string BuildDateText()
    {
        var now = DateTime.Now;
        string[] weekdays = { "日", "一", "二", "三", "四", "五", "六" };
        return $"{now.Month} 月 {now.Day} 日 · 星期{weekdays[(int)now.DayOfWeek]}";
    }

    private static string Ellipsize(string text, int max)
    {
        if (string.IsNullOrEmpty(text))
        {
            return string.Empty;
        }

        return text.Length <= max ? text : text[..max] + "…";
    }

    // ==========================================================
    // 持久化
    // ==========================================================

    private void ScheduleSave()
    {
        _saveTimer.Stop();
        _saveTimer.Start();
    }

    private void SaveNow()
    {
        _data.Tasks = _vm.Tasks.ToList();
        _data.Window = CapturePlacement();

        if (_store.Save(_data))
        {
            return;
        }

        if (!_saveWarningShown && IsLoaded && IsVisible)
        {
            _saveWarningShown = true;
            ShowToast($"无法写入数据文件：{_store.DataDirectory}", canUndo: false);
        }
    }

    private WindowPlacement CapturePlacement()
    {
        var maximized = WindowState == WindowState.Maximized;
        var bounds = maximized ? RestoreBounds : new Rect(Left, Top, ActualWidth, ActualHeight);
        if (!IsUsableRect(bounds))
        {
            bounds = new Rect(Left, Top, ActualWidth, ActualHeight);
        }
        if (!IsUsableRect(bounds))
        {
            // 从未还原过 / 首次启动：RestoreBounds 可能是 Empty（NaN），
            // NaN 会让 JSON 序列化直接失败，所以给一个确定值兜底
            bounds = new Rect(0, 0, 960, 640);
        }

        return new WindowPlacement
        {
            Left = bounds.Left,
            Top = bounds.Top,
            Width = bounds.Width,
            Height = bounds.Height,
            Maximized = maximized,
        };
    }

    private static bool IsUsableRect(Rect bounds) =>
        double.IsFinite(bounds.Left) &&
        double.IsFinite(bounds.Top) &&
        double.IsFinite(bounds.Width) &&
        double.IsFinite(bounds.Height) &&
        bounds.Width >= 200 &&
        bounds.Height >= 200;

    private void RestorePlacement()
    {
        var placement = _data.Window;
        if (placement.Width >= MinWidth)
        {
            Width = placement.Width;
        }

        if (placement.Height >= MinHeight)
        {
            Height = placement.Height;
        }

        if (!double.IsNaN(placement.Left) && !double.IsNaN(placement.Top) &&
            IsOnScreen(placement.Left, placement.Top, Width, Height))
        {
            Left = placement.Left;
            Top = placement.Top;
            WindowStartupLocation = WindowStartupLocation.Manual;
        }

        if (placement.Maximized)
        {
            WindowState = WindowState.Maximized;
        }
    }

    private static bool IsOnScreen(double left, double top, double width, double height)
    {
        var virtualLeft = SystemParameters.VirtualScreenLeft;
        var virtualTop = SystemParameters.VirtualScreenTop;
        var virtualRight = virtualLeft + SystemParameters.VirtualScreenWidth;
        var virtualBottom = virtualTop + SystemParameters.VirtualScreenHeight;

        return left + width > virtualLeft + 40 &&
               left < virtualRight - 40 &&
               top >= virtualTop - 10 &&
               top + height > virtualTop + 40 &&
               top < virtualBottom - 40;
    }

    // ==========================================================
    // Win32
    // ==========================================================

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    [DllImport("user32.dll")]
    private static extern bool RegisterHotKey(IntPtr hwnd, int id, uint modifiers, uint virtualKey);

    [DllImport("user32.dll")]
    private static extern bool UnregisterHotKey(IntPtr hwnd, int id);
}