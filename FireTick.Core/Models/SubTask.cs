using System.Text.Json;
using System.Text.Json.Serialization;

namespace FireTick.Models;

/// <summary>
/// 手机端的子任务项（`SubTasks` 数组里的一项）。
///
/// 桌面版目前不提供子任务的编辑界面，但**必须认识并原样保存**：
/// 否则手机上加的子任务，只要在桌面点一次保存就全丢了。
/// 多出来的未知字段用 <see cref="Extra"/> 兜底，以后手机再加东西也不会被吃掉。
/// </summary>
public sealed class SubTask
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N");

    public string Title { get; set; } = string.Empty;

    public bool Done { get; set; }

    [JsonExtensionData]
    public Dictionary<string, JsonElement>? Extra { get; set; }
}
