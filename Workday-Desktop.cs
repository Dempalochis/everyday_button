using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace EverydayButton
{
    public struct Rectangle
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    public sealed class AppWindow
    {
        public IntPtr Handle;
        public int ProcessId;
        public string Title;
    }

    public static class Desktop
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct Point { public int X; public int Y; }
        [StructLayout(LayoutKind.Sequential)]
        private struct FlashInfo
        {
            public uint Size;
            public IntPtr Window;
            public uint Flags;
            public uint Count;
            public uint Timeout;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct MonitorInfo
        {
            public int Size;
            public Rectangle Monitor;
            public Rectangle Work;
            public uint Flags;
        }

        private delegate bool EnumWindowCallback(IntPtr window, IntPtr parameter);

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromWindow(IntPtr window, uint flags);
        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromPoint(Point point, uint flags);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool GetCursorPos(out Point point);
        [DllImport("user32.dll")]
        private static extern bool FlashWindowEx(ref FlashInfo info);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool GetMonitorInfo(IntPtr monitor, ref MonitorInfo info);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool EnumWindows(EnumWindowCallback callback, IntPtr parameter);
        [DllImport("user32.dll")]
        private static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32.dll")]
        private static extern bool IsWindow(IntPtr window);
        [DllImport("user32.dll")]
        private static extern IntPtr GetShellWindow();
        [DllImport("user32.dll")]
        private static extern IntPtr GetDesktopWindow();
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool PostMessage(IntPtr window, uint message, IntPtr wparam, IntPtr lparam);
        [DllImport("user32.dll")]
        private static extern IntPtr GetWindow(IntPtr window, uint command);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongW")]
        private static extern int GetWindowLong(IntPtr window, int index);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetWindowText(IntPtr window, StringBuilder text, int length);
        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr window, out int processId);
        [DllImport("user32.dll")]
        private static extern bool ShowWindow(IntPtr window, int command);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool GetWindowRect(IntPtr window, out Rectangle rectangle);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y,
            int width, int height, uint flags);
        [DllImport("dwmapi.dll")]
        private static extern int DwmGetWindowAttribute(IntPtr window, int attribute,
            out Rectangle rectangle, int size);
        [DllImport("dwmapi.dll")]
        private static extern int DwmFlush();

        private static IntPtr EnterDpiContext()
        {
            IntPtr previous = SetThreadDpiAwarenessContext(new IntPtr(-4));
            if (previous == IntPtr.Zero) { throw new Win32Exception(); }
            return previous;
        }

        public static Rectangle GetLaunchWorkArea()
        {
            return GetWorkArea("Foreground");
        }

        public static Rectangle GetWorkArea(string selection)
        {
            IntPtr previous = EnterDpiContext();
            try
            {
                IntPtr monitor;
                if (selection == "Mouse")
                {
                    Point point;
                    if (!GetCursorPos(out point)) { throw new Win32Exception(); }
                    monitor = MonitorFromPoint(point, 2);
                }
                else if (selection == "Primary") { monitor = MonitorFromPoint(new Point(), 1); }
                else if (selection == "Foreground") { monitor = MonitorFromWindow(GetForegroundWindow(), 2); }
                else { throw new ArgumentException("Unknown monitor selection.", "selection"); }
                MonitorInfo info = new MonitorInfo();
                info.Size = Marshal.SizeOf(typeof(MonitorInfo));
                if (!GetMonitorInfo(monitor, ref info)) { throw new Win32Exception(); }
                return info.Work;
            }

            finally { SetThreadDpiAwarenessContext(previous); }
        }

        public static void FlashWindow(IntPtr window)
        {
            if (!IsWindow(window)) { throw new InvalidOperationException("The timer window is no longer available."); }
            FlashInfo info = new FlashInfo();
            info.Size = (uint)Marshal.SizeOf(typeof(FlashInfo));
            info.Window = window;
            info.Flags = 15;
            info.Count = 6;
            FlashWindowEx(ref info);
        }

        public static AppWindow[] GetWindows()
        {
            List<AppWindow> windows = new List<AppWindow>();
            bool success = EnumWindows(delegate(IntPtr window, IntPtr parameter)
            {
                if (!IsWindowVisible(window) || GetWindow(window, 4) != IntPtr.Zero ||
                    (GetWindowLong(window, -20) & 0x80) != 0) { return true; }
                StringBuilder title = new StringBuilder(1024);
                GetWindowText(window, title, title.Capacity);
                if (title.Length == 0) { return true; }
                int processId;
                GetWindowThreadProcessId(window, out processId);
                windows.Add(new AppWindow { Handle = window, ProcessId = processId, Title = title.ToString() });
                return true;
            }, IntPtr.Zero);
            if (!success) { throw new Win32Exception(); }
            return windows.ToArray();
        }

        public static void RevealWindow(IntPtr window)
        {
            ShowWindow(window, 1);
            if (!IsWindowVisible(window))
            {
                throw new InvalidOperationException("The application window could not be made visible.");
            }
        }

        public static bool IsShellWindow(IntPtr window)
        {
            return window == GetShellWindow() || window == GetDesktopWindow();
        }

        public static bool IsWindowForProcess(IntPtr window, int expectedProcessId)
        {
            int processId;
            return IsWindow(window) && GetWindowThreadProcessId(window, out processId) != 0 &&
                processId == expectedProcessId;
        }

        public static bool IsVisibleWindowForProcess(IntPtr window, int expectedProcessId)
        {
            return IsWindowForProcess(window, expectedProcessId) && IsWindowVisible(window);
        }

        public static void RequestWindowClose(IntPtr window, int expectedProcessId)
        {
            if (!IsWindowForProcess(window, expectedProcessId))
            {
                throw new InvalidOperationException("The selected window changed or closed. Refresh the application list.");
            }
            if (!PostMessage(window, 0x10, IntPtr.Zero, IntPtr.Zero))
            {
                throw new Win32Exception();
            }
        }

        public static void PlaceWindow(IntPtr window, int x, int y, int width, int height)
        {
            IntPtr previous = EnterDpiContext();
            try
            {
                ShowWindow(window, 9);
                // Cross the monitor boundary without resizing so any DPI change settles first.
                if (!SetWindowPos(window, IntPtr.Zero, x, y, 0, 0, 0x15)) { throw new Win32Exception(); }
                // Move to the destination first so frame measurements use that monitor's DPI.
                if (!SetWindowPos(window, IntPtr.Zero, x, y, width, height, 0x14))
                {
                    throw new Win32Exception();
                }
                Rectangle outer;
                Rectangle frame;
                WaitForWindowBounds(window, out outer, out frame);
                // Exclude the invisible resize border from the visible layout.
                int leftBorder = frame.Left - outer.Left;
                int topBorder = frame.Top - outer.Top;
                int rightBorder = outer.Right - frame.Right;
                int bottomBorder = outer.Bottom - frame.Bottom;
                if (!SetWindowPos(window, IntPtr.Zero, x - leftBorder, y - topBorder,
                    width + leftBorder + rightBorder, height + topBorder + bottomBorder, 0x14))
                {
                    throw new Win32Exception();
                }
                Rectangle placed;
                WaitForWindowBounds(window, out outer, out placed);
                if (Math.Abs(placed.Left - x) > 3 || Math.Abs(placed.Top - y) > 3 ||
                    Math.Abs(placed.Right - x - width) > 3 || Math.Abs(placed.Bottom - y - height) > 3)
                {
                    throw new InvalidOperationException(
                        String.Format("The application did not fit the configured layout. " +
                            "Expected {0},{1} {2}x{3}; actual {4},{5} {6}x{7}. " +
                            "Check its minimum size and DPI compatibility.", x, y, width, height,
                            placed.Left, placed.Top, placed.Right - placed.Left, placed.Bottom - placed.Top));
                }
            }
            finally { SetThreadDpiAwarenessContext(previous); }
        }

        private static void WaitForWindowBounds(IntPtr window, out Rectangle outer, out Rectangle frame)
        {
            Rectangle previousOuter = new Rectangle();
            Rectangle previousFrame = new Rectangle();
            int stable = 0;
            Stopwatch clock = Stopwatch.StartNew();
            do
            {
                int result = DwmFlush();
                if (result != 0) { Marshal.ThrowExceptionForHR(result); }
                if (!GetWindowRect(window, out outer)) { throw new Win32Exception(); }
                frame = GetVisibleBounds(window);
                // DWM can still report the old frame during restore, resize or a monitor/DPI transition.
                // Do not mistake that difference for an invisible resize border.
                bool contained = frame.Left >= outer.Left && frame.Top >= outer.Top &&
                    frame.Right <= outer.Right && frame.Bottom <= outer.Bottom;
                if (contained && outer.Equals(previousOuter) && frame.Equals(previousFrame)) { stable++; }
                else { stable = 0; }
                if (stable >= 3) { return; }
                previousOuter = outer;
                previousFrame = frame;
                Thread.Sleep(50);
            } while (clock.ElapsedMilliseconds < 1500);
            throw new InvalidOperationException("The application window bounds did not settle after moving or resizing.");
        }

        [DllImport("kernel32.dll")]
        private static extern IntPtr GetConsoleWindow();
        [DllImport("user32.dll")]
        private static extern IntPtr GetAncestor(IntPtr window, uint flags);
        [DllImport("user32.dll")]
        private static extern bool IsIconic(IntPtr window);

        public static IntPtr[] GetConsoleWindows()
        {
            IntPtr console = GetConsoleWindow();
            if (console == IntPtr.Zero) { return new IntPtr[0]; }
            // Windows Terminal hosts consoles in an owner window of a different process.
            return new IntPtr[] { console, GetWindow(console, 4), GetAncestor(console, 3) };
        }

        public static int MinimizeWindows(int[] keepProcessIds, IntPtr[] keepWindows)
        {
            return MinimizeWindows(keepProcessIds, keepWindows, null);
        }

        public static int MinimizeWindows(int[] keepProcessIds, IntPtr[] keepWindows, int[] onlyProcessIds)
        {
            HashSet<int> processes = new HashSet<int>(keepProcessIds ?? new int[0]);
            HashSet<IntPtr> windows = new HashSet<IntPtr>(keepWindows ?? new IntPtr[0]);
            HashSet<int> only = onlyProcessIds == null ? null : new HashSet<int>(onlyProcessIds);
            int count = 0;
            foreach (AppWindow window in GetWindows())
            {
                if ((only != null && !only.Contains(window.ProcessId)) ||
                    processes.Contains(window.ProcessId) || windows.Contains(window.Handle) ||
                    IsShellWindow(window.Handle) || IsIconic(window.Handle)) { continue; }
                // SW_SHOWMINNOACTIVE keeps the progress console in front.
                ShowWindow(window.Handle, 7);
                count++;
            }
            return count;
        }

        public static Rectangle GetVisibleBounds(IntPtr window)
        {
            IntPtr previous = EnterDpiContext();
            try
            {
                Rectangle rectangle;
                int result = DwmGetWindowAttribute(window, 9, out rectangle, Marshal.SizeOf(typeof(Rectangle)));
                if (result != 0) { Marshal.ThrowExceptionForHR(result); }
                return rectangle;
            }
            finally { SetThreadDpiAwarenessContext(previous); }
        }
    }

    public sealed class ConsoleSpinner : IDisposable
    {
        private static readonly object Sync = new object();
        private readonly string label;
        private readonly int delay;
        private readonly ManualResetEvent stopped = new ManualResetEvent(false);
        private readonly Stopwatch clock = Stopwatch.StartNew();
        private readonly Thread thread;
        private int drawnLength;
        private int drawnLeft = -1;
        private int drawnTop = -1;

        public ConsoleSpinner(string label, int delayMilliseconds)
        {
            this.label = label;
            delay = delayMilliseconds;
            thread = new Thread(Run);
            thread.IsBackground = true;
            thread.Start();
        }

        private void Run()
        {
            const string frames = "|/-\\";
            int frame = 0;
            try
            {
                if (stopped.WaitOne(delay)) { return; }
                do
                {
                    lock (Sync) { Draw(frames[frame++ % frames.Length]); }
                } while (!stopped.WaitOne(150));
                lock (Sync) { Clear(); }
            }
            catch (Exception) { }
        }

        private void Draw(char frame)
        {
            // Other output moved the cursor: draw on a new line instead of overwriting it.
            if ((Console.CursorLeft != drawnLeft || Console.CursorTop != drawnTop) && Console.CursorLeft != 0)
            {
                Console.Write(Environment.NewLine);
                drawnLength = 0;
            }
            string text = String.Format("  {0} {1} ({2:0}s)", frame, label, clock.Elapsed.TotalSeconds);
            Console.Write("\r" + text.PadRight(drawnLength));
            drawnLength = text.Length;
            drawnLeft = Console.CursorLeft;
            drawnTop = Console.CursorTop;
        }

        private void Clear()
        {
            if (drawnLength > 0 && Console.CursorLeft == drawnLeft && Console.CursorTop == drawnTop)
            {
                Console.Write("\r" + new String(' ', drawnLength) + "\r");
            }
        }

        public void Dispose()
        {
            stopped.Set();
            thread.Join(1000);
            stopped.Dispose();
        }
    }
}
