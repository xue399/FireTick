// 数据契约往返检查（桌面端一侧）。
//
// 不依赖 xUnit：CI 里 `dotnet run` 就能跑，失败了退出码 1。
// 用的是和 AppStore 同一套序列化选项，验证的是"读进来 → 写回去"一个字段都不少。
//
// 用法：dotnet run --project tools/contract-check -- tests/golden/data-v2.json

using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;
using FireTick.Models;

string path = args.Length > 0 ? args[0] : Path.Combine("tests", "golden", "data-v2.json");
if (!File.Exists(path))
{
    Console.Error.WriteLine($"[contract] 找不到金标文件：{path}");
    return 2;
}

var options = new JsonSerializerOptions
{
    WriteIndented = true,
    Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
};

var failures = new List<string>();
void Check(bool condition, string message)
{
    if (!condition)
    {
        failures.Add(message);
    }
}

var json = File.ReadAllText(path);
var data = JsonSerializer.Deserialize<AppData>(json, options);
if (data is null)
{
    Console.Error.WriteLine("[contract] 反序列化失败");
    return 1;
}

Check(data.Tasks.Count == 2, $"任务数应为 2，实际 {data.Tasks.Count}");
var full = data.Tasks.FirstOrDefault(t => t.Id == "golden-full");
var min = data.Tasks.FirstOrDefault(t => t.Id == "golden-min");
Check(full is not null, "缺少 golden-full");
Check(min is not null, "缺少 golden-min");

if (full is not null)
{
    Check(full.Note == "先列三件事，再决定顺序", "Note 丢失");
    Check(full.Repeat == "weekly", "Repeat 丢失");
    Check(full.DoneAt is not null, "DoneAt 丢失");
    Check(full.SubTasks.Count == 2, "SubTasks 数量不对");
    Check(full.SubTasks.FirstOrDefault()?.Done == true, "SubTasks 勾选状态丢失");
    Check(full.Important, "Important 丢失");
    Check(full.DueAt is not null, "DueAt 丢失");
}

if (min is not null)
{
    Check(min.Done, "Done 丢失");
    Check(min.Note.Length == 0, "空备注不该被改写");
    Check(min.SubTasks.Count == 0, "空子任务不该被改写");
}

// 未知字段：任务的 FutureField、根上的 Desktop 段，都必须原样写回
Check(full?.Extra is { } extra && extra.ContainsKey("FutureField"), "任务级未知字段没进 Extra");
Check(full?.Extra is { } hasTimeExtra && hasTimeExtra.ContainsKey("HasTime"), "HasTime 没被桌面端原样保留");
Check(data.Extra is { } rootExtra && rootExtra.ContainsKey("Desktop"), "根级未知字段没进 Extra");

var written = JsonSerializer.Serialize(data, options);
Check(written.Contains("\"FutureField\": \"keep-me\""), "任务级未知字段没写回");
Check(written.Contains("\"Desktop\""), "根级未知字段（Desktop 段）没写回");
Check(written.Contains("\"Repeat\": \"weekly\""), "Repeat 没写回");
Check(written.Contains("\"SubTasks\""), "SubTasks 没写回");

// 写回后再读一遍，语义字段必须一致（幂等）
var again = JsonSerializer.Deserialize<AppData>(written, options);
Check(again is not null, "写回后无法再次反序列化");
if (again is not null)
{
    var againFull = again.Tasks.FirstOrDefault(t => t.Id == "golden-full");
    Check(againFull?.Note == full?.Note, "二次往返 Note 不一致");
    Check(againFull?.SubTasks.Count == full?.SubTasks.Count, "二次往返 SubTasks 不一致");
    Check(againFull?.Extra?["FutureField"].ToString() == "keep-me", "二次往返未知字段不一致");
}

if (failures.Count > 0)
{
    foreach (var failure in failures)
    {
        Console.Error.WriteLine($"[contract] FAIL {failure}");
    }
    return 1;
}

Console.WriteLine($"[contract] OK — {path}：字段齐全，未知字段原样往返");
return 0;
