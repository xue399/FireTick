using System.Text.Json;
using System.Text.Json.Serialization;

namespace FireTick.Models;

/// <summary>窗口位置与尺寸的记忆。</summary>
public sealed class WindowPlacement
{
    public double Left { get; set; } = double.NaN;

    public double Top { get; set; } = double.NaN;

    public double Width { get; set; } = 980;

    public double Height { get; set; } = 760;

    public bool Maximized { get; set; }
}

/// <summary>
/// `data.json` 的根对象。**两端共用**，字段变更要先改
/// `docs/data-contract.md` 和 `tests/golden/data-v2.json`。
///
/// 约定：
/// - `Theme` / `Window` 是桌面端的窗口外观，手机端只读不写；
/// - `Tasks` 是唯一由两端都写的部分；
/// - 不认识的顶层字段进 <see cref="Extra"/>，保存时原样写回。
/// </summary>
public sealed class AppData
{
    public int Version { get; set; } = 1;

    public List<TodoTask> Tasks { get; set; } = new();

    public WindowPlacement Window { get; set; } = new();

    public string Theme { get; set; } = "light";

    [JsonExtensionData]
    public Dictionary<string, JsonElement>? Extra { get; set; }
}
