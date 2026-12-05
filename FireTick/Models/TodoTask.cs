using System.ComponentModel;
using System.Runtime.CompilerServices;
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
    public string DueDisplay => DueAt is { } due ? FormatDue(due) : string.Empty;

    internal static string FormatDue(DateTime due)
    {
        var today = DateTime.Today;
        var day = due.Date;
        var time = due.ToString("HH:mm");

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
