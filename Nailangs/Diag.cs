using System.IO;

namespace Nailangs;

/// Temporary, best-effort trace to a file so CI can see what the input path does
/// on a real Windows runner (there is no console). Writes to the app's local data
/// folder; in the packaged build that is
/// %LOCALAPPDATA%\Packages\<family>\LocalState\nailangs-trace.log.
public static class Diag
{
    private static readonly object Gate = new();
    private static readonly string Path_ = BuildPath();

    private static string BuildPath()
    {
        try
        {
            var dir = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            return System.IO.Path.Combine(dir, "nailangs-trace.log");
        }
        catch { return System.IO.Path.Combine(System.IO.Path.GetTempPath(), "nailangs-trace.log"); }
    }

    public static void Log(string line)
    {
        try
        {
            lock (Gate)
                File.AppendAllText(Path_, $"{DateTime.Now:HH:mm:ss.fff} {line}{Environment.NewLine}");
        }
        catch { /* tracing must never affect behaviour */ }
    }
}
