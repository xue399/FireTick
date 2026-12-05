using System.IO;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;
using FireTick.Models;

namespace FireTick.Services;

public sealed class WindowPlacement
{
    public double Left { get; set; } = double.NaN;
    public double Top { get; set; } = double.NaN;
    public double Width { get; set; } = 980;
    public double Height { get; set; } = 760;
    public bool Maximized { get; set; }
}

public sealed class AppData
{
    public int Version { get; set; } = 1;
    public List<TodoTask> Tasks { get; set; } = new();
    public WindowPlacement Window { get; set; } = new();
    public string Theme { get; set; } = "light";
}

/// <summary>
/// 本地数据存储。启动时依次探测可写目录，选中第一个能真正写文件的：
/// 1. 环境变量 FIRETICK_HOME（便携/调试）
/// 2. portable.flag 旁边的 data 目录
/// 3. %APPDATA%\FireTick（默认）
/// 4. %LOCALAPPDATA%\FireTick
/// 5. 程序目录\data
/// 6. %TEMP%\FireTick（最后兜底）
/// </summary>
public sealed class AppStore
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    private readonly List<string> _candidates = new();

    public string DataDirectory { get; private set; } = string.Empty;

    public string PreferredDirectory { get; private set; } = string.Empty;

    /// <summary>是否退到了非首选目录。</summary>
    public bool IsFallback { get; private set; }

    public string? LastError { get; private set; }

    public string DataFile => Path.Combine(DataDirectory, "data.json");

    private static bool IsPortableBuild =>
#if FIRETICK_PORTABLE
        true;
#else
        false;
#endif

    public AppStore()
    {
        var exeDir = AppContext.BaseDirectory;
        var custom = Environment.GetEnvironmentVariable("FIRETICK_HOME");

        if (!string.IsNullOrWhiteSpace(custom))
        {
            PreferredDirectory = custom;
        }
        else if (File.Exists(Path.Combine(exeDir, "portable.flag")) || IsPortableBuild)
        {
            // 便携构建（或旁边放了 portable.flag）：数据跟着程序走
            PreferredDirectory = Path.Combine(exeDir, "data");
        }
        else
        {
            var appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            PreferredDirectory = Path.Combine(appData, "FireTick");
        }

        DataDirectory = PreferredDirectory;

        _candidates.Add(PreferredDirectory);

        var localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        if (!string.IsNullOrWhiteSpace(localAppData))
        {
            _candidates.Add(Path.Combine(localAppData, "FireTick"));
        }

        _candidates.Add(Path.Combine(exeDir, "data"));
        _candidates.Add(Path.Combine(Path.GetTempPath(), "FireTick"));
    }

    /// <summary>启动时调用：挑一个真正可写的目录。</summary>
    public void Prepare()
    {
        foreach (var candidate in _candidates)
        {
            if (!Probe(candidate))
            {
                continue;
            }

            DataDirectory = candidate;
            IsFallback = !string.Equals(
                Path.GetFullPath(candidate),
                Path.GetFullPath(PreferredDirectory),
                StringComparison.OrdinalIgnoreCase);
            return;
        }

        LastError = "所有候选目录都无法写入";
    }

    private static bool Probe(string directory)
    {
        try
        {
            Directory.CreateDirectory(directory);
            var probe = Path.Combine(directory, ".write-probe");
            File.WriteAllText(probe, "ok");
            File.Delete(probe);
            return true;
        }
        catch
        {
            return false;
        }
    }

    public AppData Load()
    {
        try
        {
            Directory.CreateDirectory(DataDirectory);
            if (!File.Exists(DataFile))
            {
                var seeded = new AppData();
                Seed(seeded);
                return seeded;
            }

            var json = File.ReadAllText(DataFile);
            var data = JsonSerializer.Deserialize<AppData>(json, JsonOptions);
            if (data is null)
            {
                throw new JsonException("empty");
            }

            data.Tasks ??= new List<TodoTask>();
            data.Window ??= new WindowPlacement();
            foreach (var t in data.Tasks)
            {
                t.IsEditing = false;
                t.JustAdded = false;
            }

            return data;
        }
        catch (Exception ex)
        {
            LastError = ex.Message;
            TryQuarantine();
            var fresh = new AppData();
            Seed(fresh);
            return fresh;
        }
    }

    public bool Save(AppData data)
    {
        var payload = JsonSerializer.Serialize(data, JsonOptions);

        for (var attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                Directory.CreateDirectory(DataDirectory);
                var tmp = DataFile + ".tmp";
                File.WriteAllText(tmp, payload);

                if (File.Exists(DataFile))
                {
                    File.Replace(tmp, DataFile, null, ignoreMetadataErrors: true);
                }
                else
                {
                    File.Move(tmp, DataFile);
                }

                LastError = null;
                return true;
            }
            catch (IOException ex)
            {
                // 杀软扫描 / 短暂占用：重试
                LastError = ex.Message;
                Thread.Sleep(150);
            }
            catch (UnauthorizedAccessException ex)
            {
                LastError = ex.Message;
                break;
            }
            catch (Exception ex)
            {
                LastError = ex.Message;
                break;
            }
        }

        return false;
    }

    private void TryQuarantine()
    {
        try
        {
            if (!File.Exists(DataFile))
            {
                return;
            }

            var stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss");
            File.Move(DataFile, Path.Combine(DataDirectory, $"data.corrupt-{stamp}.json"), overwrite: true);
        }
        catch
        {
            // 备份失败不影响启动
        }
    }

    private static void Seed(AppData data)
    {
        var now = DateTime.Now;
        data.Tasks.AddRange(new[]
        {
            new TodoTask { Title = "把界面的配色和排版对齐", Important = true, CreatedAt = now },
            new TodoTask { Title = "写下三个必须做完的任务", CreatedAt = now },
            new TodoTask { Title = "试用一下：双击可以改文字", CreatedAt = now },
        });
    }
}
