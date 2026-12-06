using System.Windows;

namespace FireTick.Services;

/// <summary>运行时换肤：日间 / 夜间两套画刷字典，样式通过 DynamicResource 自动跟随。</summary>
public static class ThemeManager
{
    private const string LightSource = "Themes/LightTheme.xaml";
    private const string DarkSource = "Themes/DarkTheme.xaml";

    public static bool IsDark { get; private set; }

    public static void Apply(bool dark)
    {
        IsDark = dark;

        var dictionary = new ResourceDictionary
        {
            Source = new Uri(dark ? DarkSource : LightSource, UriKind.Relative),
        };

        var merged = System.Windows.Application.Current.Resources.MergedDictionaries;
        for (var i = merged.Count - 1; i >= 0; i--)
        {
            var source = merged[i].Source?.OriginalString ?? string.Empty;
            if (source.Contains("LightTheme.xaml") || source.Contains("DarkTheme.xaml"))
            {
                merged.RemoveAt(i);
            }
        }

        merged.Insert(0, dictionary);
    }
}
