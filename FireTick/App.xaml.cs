using System.Threading;
using System.Windows;
using System.Windows.Threading;
using FireTick.Services;

namespace FireTick;

public partial class App : Application
{
    private Mutex? _singleInstance;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        _singleInstance = new Mutex(true, "FireTick.SingleInstance.v1", out var isFirst);
        if (!isFirst)
        {
            MessageBox.Show("FireTick 已经在运行了。", "FireTick",
                MessageBoxButton.OK, MessageBoxImage.Information);
            Shutdown();
            return;
        }

        DispatcherUnhandledException += OnUnhandled;

        // 先把主题装好，再创建窗口，避免启动瞬间闪一下默认配色
        var store = new AppStore();
        store.Prepare();
        var data = store.Load();
        ThemeManager.Apply(IsDarkTheme(data.Theme));

        if (store.LastError is { Length: > 0 } loadError)
        {
            // 数据文件坏了会被隔离成 .corrupt-*，然后回退到示例数据。
            // 以前这里是完全静默的，用户会以为"数据丢了还多了三条示例"。
            MessageBox.Show(
                "数据文件读取失败，已原样备份到数据目录（.corrupt-*.json），本次以示例清单启动。\n\n" +
                $"原因：{loadError}\n\n目录：{store.DataDirectory}",
                "FireTick", MessageBoxButton.OK, MessageBoxImage.Warning);
        }

        var window = new MainWindow(store, data);
        MainWindow = window;
        window.Show();
    }

    private static bool IsDarkTheme(string? theme) =>
        string.Equals(theme, "dark", StringComparison.OrdinalIgnoreCase);

    private static void OnUnhandled(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        MessageBox.Show("出现了一个未处理的问题，应用会继续运行。\n\n" + e.Exception.Message,
            "FireTick", MessageBoxButton.OK, MessageBoxImage.Warning);
        e.Handled = true;
    }

    protected override void OnExit(ExitEventArgs e)
    {
        _singleInstance?.Dispose();
        base.OnExit(e);
    }
}
