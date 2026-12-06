using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace FireTick.Models;

/// <summary>一条任务。持久化字段 + 若干仅 UI 使用的瞬态字段。</summary>
public sealed class TodoTask : INotifyPropertyChanged
{
    private string _title = string.Empty;
    private bool _done;
    private bool _important;
    private bool _isEditing;
    private string _editTitle = string.Empty;
    private bool _justAdded;
    private DateTime? _dueAt;

    public string Id { get; set; } = Guid.NewGuid().ToString("N");

    /// <summary>备注（手机端可编辑；桌面端暂时只保存，不做界面）。</summary>
    public string Note { get; set; } = string.Empty;

    /// <summary>
    /// 重复规则：`none` / `daily` / `weekdays` / `weekly` / `monthly`。
    ///
    /// 用字符串而不是枚举是对外契约的一部分：手机端写的就是枚举名，
    /// 桌面端不认识时也必须原样写回，不能改成默认值。
    /// </summary>
    public string Repeat { get; set; } = "none";

    /// <summary>完成时间（手机端用来画热力图；桌面端只保存）。</summary>
    public DateTime? DoneAt { get; set; }

    /// <summary>子任务（手机端编辑；桌面端只保存）。</summary>
    public List<SubTask> SubTasks { get; set; } = new();

    /// <summary>
    /// 不认识的字段原样保留。
    ///
    /// 这是这份数据能"两端共用"的真正保险：以后手机端再加字段，
    /// 桌面端读进来放进这里，保存时一字不差写回去，不会再静默丢数据。
    /// </summary>
    [JsonExtensionData]
    public Dictionary<string, JsonElement>? Extra { get; set; }

    public string Title
    {
        get => _title;
        set => Set(ref _title, value);
    }

    public bool Done
    {
        get => _done;
        set
        {
            if (Set(ref _done, value))
            {
                Notify(nameof(IsNotDone));
                Notify(nameof(DisplayTitle));
            }
        }
    }

    public bool Important
    {
        get => _important;
        set => Set(ref _important, value);
    }

    public DateTime CreatedAt { get; set; } = DateTime.Now;

    /// <summary>截止时间，可为空。</summary>
    public DateTime? DueAt
    {
        get => _dueAt;
        set
        {
            if (Set(ref _dueAt, value))
            {
                Notify(nameof(DueDisplay));
                Notify(nameof(HasDue));
                Notify(nameof(IsOverdue));
            }
        }
    }

    [JsonIgnore]
    public bool HasDue => _dueAt is not null;

    [JsonIgnore]
    public bool IsOverdue => _dueAt is { } due && !Done && due < DateTime.Now;

    [JsonIgnore]
    public string DueDisplay => DueAt is { } due ? FormatDue(due, HasExplicitTime) : string.Empty;

    /// <summary>移动端写入的"是否带具体时刻"（旧数据没有该字段，按 23:59 推断）。</summary>
    [JsonIgnore]
    public bool HasExplicitTime
    {
        get
        {
            if (Extra is not null && Extra.TryGetValue("HasTime", out var value))
            {
                return value.ValueKind != JsonValueKind.False;
            }

            return DueAt is not { } due || !(due.Hour == 23 && due.Minute == 59);
        }
    }

    /// <summary>定时短标签：今天 18:00 / 明天 09:30 / 12-24 07:45。</summary>
    public static string FormatDue(DateTime due, bool hasTime = true)
    {
        var today = DateTime.Today;
        var day = due.Date;
        var time = due.ToString("HH:mm");
        var dateOnly = !hasTime || (due.Hour == 23 && due.Minute == 59);

        if (dateOnly)
        {
            if (day == today)
            {
                return "今天";
            }

            if (day == today.AddDays(1))
            {
                return "明天";
            }

            if (day == today.AddDays(2))
            {
                return "后天";
            }

            return due.Year == today.Year
                ? $"{due.Month:00}-{due.Day:00}"
                : $"{due.Year}-{due.Month:00}-{due.Day:00}";
        }

        if (day == today)
        {
            return $"今天 {time}";
        }

        if (day == today.AddDays(1))
        {
            return $"明天 {time}";
        }

        if (day == today.AddDays(2))
        {
            return $"后天 {time}";
        }

        return due.Year == today.Year
            ? $"{due.Month:00}-{due.Day:00} {time}"
            : $"{due.Year}-{due.Month:00}-{due.Day:00} {time}";
    }

    [JsonIgnore]
    public bool IsNotDone => !Done;

    [JsonIgnore]
    public string DisplayTitle => Title;

    [JsonIgnore]
    public bool IsEditing
    {
        get => _isEditing;
        set
        {
            if (Set(ref _isEditing, value))
            {
                Notify(nameof(IsNotEditing));
            }
        }
    }

    [JsonIgnore]
    public bool IsNotEditing => !IsEditing;

    [JsonIgnore]
    public string EditTitle
    {
        get => _editTitle;
        set => Set(ref _editTitle, value);
    }

    [JsonIgnore]
    public bool JustAdded
    {
        get => _justAdded;
        set => Set(ref _justAdded, value);
    }

    public event PropertyChangedEventHandler? PropertyChanged;

    private bool Set<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value))
        {
            return false;
        }

        field = value;
        Notify(name);
        return true;
    }

    private void Notify(string? name) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
}
