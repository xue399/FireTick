using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Windows.Data;
using FireTick.Models;

namespace FireTick.ViewModels;

public enum TaskFilter
{
    All,
    Active,
    Done
}

public sealed class MainViewModel : INotifyPropertyChanged
{
    private TaskFilter _filter = TaskFilter.All;
    private string _searchText = string.Empty;

    public ObservableCollection<TodoTask> Tasks { get; } = new();

    public ICollectionView View { get; }

    public MainViewModel(IEnumerable<TodoTask> tasks)
    {
        foreach (var task in tasks)
        {
            Tasks.Add(task);
        }

        View = CollectionViewSource.GetDefaultView(Tasks);
        View.Filter = Match;
    }

    public TaskFilter Filter
    {
        get => _filter;
        set
        {
            if (_filter == value)
            {
                return;
            }

            _filter = value;
            View.Refresh();
            NotifyComputed();
        }
    }

    public int Total => Tasks.Count;

    public int DoneCount => Tasks.Count(t => t.Done);

    public int ActiveCount => Total - DoneCount;

    public string ProgressText => $"{DoneCount} / {Total}";

    public double ProgressValue => Total == 0 ? 0 : DoneCount * 100.0 / Total;

    public string SummaryText => Total switch
    {
        0 => string.Empty,
        _ when ActiveCount == 0 => $"全部完成 · 共 {Total} 项",
        _ => $"剩余 {ActiveCount} 项 · 共 {Total} 项",
    };

    public bool HasTasks => Total > 0;

    /// <summary>
    /// 搜索词（标题或备注，忽略大小写）。空串表示不过滤。
    ///
    /// 和筛选是"与"的关系：先按全部/进行中/已完成，再按搜索词。
    /// </summary>
    public string SearchText
    {
        get => _searchText;
        set
        {
            var next = value ?? string.Empty;
            if (_searchText == next)
            {
                return;
            }

            _searchText = next;
            View.Refresh();
            Notify(nameof(SearchText));
            Notify(nameof(VisibleCount));
        }
    }

    /// <summary>当前视图里实际显示的任务数（筛选 + 搜索之后）。</summary>
    public int VisibleCount => View.Cast<object>().Count();

    public event PropertyChangedEventHandler? PropertyChanged;

    public event EventHandler? Changed;

    public TodoTask Add(string title, bool important, DateTime? dueAt = null)
    {
        var task = new TodoTask
        {
            Title = title.Trim(),
            Important = important,
            DueAt = dueAt,
            CreatedAt = DateTime.Now,
            JustAdded = true,
        };

        Tasks.Insert(0, task);
        RaiseChanged();
        return task;
    }

    public void Remove(TodoTask task)
    {
        if (Tasks.Remove(task))
        {
            RaiseChanged();
        }
    }

    public void ClearCompleted()
    {
        var done = Tasks.Where(t => t.Done).ToList();
        foreach (var task in done)
        {
            Tasks.Remove(task);
        }

        if (done.Count > 0)
        {
            RaiseChanged();
        }
    }

    public void NotifyComputed()
    {
        Notify(nameof(Total));
        Notify(nameof(DoneCount));
        Notify(nameof(ActiveCount));
        Notify(nameof(ProgressText));
        Notify(nameof(ProgressValue));
        Notify(nameof(SummaryText));
        Notify(nameof(HasTasks));
        Notify(nameof(VisibleCount));
    }

    public void RaiseChanged(bool refreshView = true)
    {
        if (refreshView)
        {
            View.Refresh();
        }

        NotifyComputed();
        Changed?.Invoke(this, EventArgs.Empty);
    }

    private bool Match(object item)
    {
        if (item is not TodoTask task)
        {
            return false;
        }

        var matchesFilter = _filter switch
        {
            TaskFilter.Active => !task.Done,
            TaskFilter.Done => task.Done,
            _ => true,
        };
        if (!matchesFilter)
        {
            return false;
        }

        if (_searchText.Length == 0)
        {
            return true;
        }

        return task.Title.Contains(_searchText, StringComparison.OrdinalIgnoreCase)
            || task.Note.Contains(_searchText, StringComparison.OrdinalIgnoreCase);
    }

    private void Notify([CallerMemberName] string? name = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
}
