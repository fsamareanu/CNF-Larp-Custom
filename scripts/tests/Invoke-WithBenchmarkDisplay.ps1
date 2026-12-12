# Run a local benchmark while keeping the Windows display state stable.
[CmdletBinding(DefaultParameterSetName = 'Run')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Run')]
    [scriptblock]$Benchmark,

    [Parameter(Mandatory, ParameterSetName = 'Validate')]
    [switch]$ValidateOnly,

    [Parameter(Mandatory, ParameterSetName = 'Check')]
    [switch]$CheckDisplayOn
)

$ErrorActionPreference = 'Stop'

if (-not ('LarpBenchmarkDisplay' -as [type])) {
    Add-Type @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

public static class LarpBenchmarkDisplay {
    private const uint Continuous = 0x80000000;
    private const uint DisplayRequired = 0x00000002;
    private const uint SystemCommand = 0x0112;
    private const uint MonitorPower = 0xF170;

    [DllImport("kernel32.dll")]
    private static extern uint SetThreadExecutionState(uint flags);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateWindowEx(
        uint exStyle, string className, string title, uint style,
        int x, int y, int width, int height, IntPtr parent, IntPtr menu,
        IntPtr instance, IntPtr parameter);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr DefWindowProc(
        IntPtr window, uint message, UIntPtr command, IntPtr argument);

    [DllImport("user32.dll")]
    private static extern bool DestroyWindow(IntPtr window);

    [StructLayout(LayoutKind.Sequential)]
    private struct MouseInput {
        public int X, Y;
        public uint Data, Flags, Time;
        public UIntPtr ExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Input {
        public uint Type;
        public MouseInput Mouse;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint SendInput(uint count, Input[] inputs, int size);

    public static void NudgePointer() {
        // This runs only before launch. Restore the pointer without clicking or typing.
        Input[] movement = new Input[2];
        movement[0].Mouse.X = 1;
        movement[1].Mouse.X = -1;
        movement[0].Mouse.Flags = movement[1].Mouse.Flags = 1; // MOUSEEVENTF_MOVE
        if (SendInput(2, movement, Marshal.SizeOf(typeof(Input))) != 2) {
            throw new InvalidOperationException("Windows refused the display wake input.");
        }
    }

    public static uint HoldAwake() {
        uint previous = SetThreadExecutionState(Continuous | DisplayRequired);
        if (previous == 0) {
            throw new InvalidOperationException("Windows refused the temporary display request.");
        }
        return previous;
    }

    public static void Restore(uint previous) {
        if (SetThreadExecutionState(previous | Continuous) == 0) {
            throw new InvalidOperationException("Windows did not restore the thread display request.");
        }
    }

    public static void SetPower(int state) {
        // Use a private hidden window. No messages go to the user's apps.
        IntPtr window = CreateWindowEx(
            0, "STATIC", null, 0, 0, 0, 0, 0, IntPtr.Zero, IntPtr.Zero,
            IntPtr.Zero, IntPtr.Zero);
        if (window == IntPtr.Zero) {
            throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        try {
            DefWindowProc(window, SystemCommand, (UIntPtr)MonitorPower, (IntPtr)state);
        } finally {
            DestroyWindow(window);
        }
    }
}

public sealed class LarpDisplayState : IDisposable {
    private static readonly Guid DisplaySetting = new Guid("6FE69556-704A-47A0-8F24-C28D936FDA47");
    private const uint DeviceNotifyCallback = 2;
    private const uint PowerSettingChange = 0x8013;
    private const int DisplayOn = 1;

    [UnmanagedFunctionPointer(CallingConvention.Winapi)]
    private delegate uint PowerCallback(IntPtr context, uint type, IntPtr setting);

    [StructLayout(LayoutKind.Sequential)]
    private struct Subscription {
        public PowerCallback Callback;
        public IntPtr Context;
    }

    [DllImport("powrprof.dll")]
    private static extern int PowerSettingRegisterNotification(ref Guid setting, uint flags,
        ref Subscription subscription, out IntPtr registration);

    [DllImport("powrprof.dll")]
    private static extern int PowerSettingUnregisterNotification(IntPtr registration);

    private readonly PowerCallback callback;
    private IntPtr registration;
    private int state = -1;
    private int interruptions;

    public LarpDisplayState() {
        callback = OnChange;
        Subscription recipient = new Subscription { Callback = callback };
        Guid setting = DisplaySetting;
        int error = PowerSettingRegisterNotification(ref setting, DeviceNotifyCallback, ref recipient, out registration);
        if (error != 0) throw new Win32Exception(error);
    }

    private uint OnChange(IntPtr context, uint type, IntPtr setting) {
        // POWERBROADCAST_SETTING contains a GUID, a DWORD length, then the DWORD state.
        if (type == PowerSettingChange && setting != IntPtr.Zero && Marshal.ReadInt32(setting, 16) == 4) {
            int next = Marshal.ReadInt32(setting, 20);
            if (next != DisplayOn) Interlocked.Increment(ref interruptions);
            Volatile.Write(ref state, next);
        }
        return 0;
    }

    public bool WaitForOn(int timeoutMs, int stableMs) {
        Stopwatch total = Stopwatch.StartNew();
        Stopwatch stable = new Stopwatch();
        int seen = Volatile.Read(ref interruptions);
        do {
            int current = Volatile.Read(ref interruptions);
            if (current != seen || Volatile.Read(ref state) != DisplayOn) stable.Reset();
            seen = current;
            if (Volatile.Read(ref state) == DisplayOn) {
                stable.Start();
                if (stable.ElapsedMilliseconds >= stableMs) return true;
            }
            Thread.Sleep(25);
        } while (total.ElapsedMilliseconds < timeoutMs);
        return false;
    }

    public void Dispose() {
        if (registration == IntPtr.Zero) return;
        int error = PowerSettingUnregisterNotification(registration);
        if (error != 0) throw new Win32Exception(error);
        registration = IntPtr.Zero;
        GC.KeepAlive(callback);
    }
}
'@
}

if ($ValidateOnly) {
    Write-Host 'Display commands compiled. Validation did not change display state.'
    return
}

$state = [LarpDisplayState]::new()
try {
    if ($CheckDisplayOn) {
        if (!$state.WaitForOn(3000, 0)) { throw 'Windows did not report the display on.' }
        Write-Host 'Windows confirmed the display is on.'
        return
    }

    $previous = [LarpBenchmarkDisplay]::HoldAwake()
    $started = $false
    try {
        if (!$state.WaitForOn(500, 0)) {
            [LarpBenchmarkDisplay]::SetPower(-1)
            if (!$state.WaitForOn(750, 0)) { [LarpBenchmarkDisplay]::NudgePointer() }
        }
        if (!$state.WaitForOn(6000, 2000)) { throw 'Windows did not confirm two seconds of display-on state. The benchmark was not started.' }
        Write-Host 'Windows confirmed the display is on and settled.'
        $started = $true
        & $Benchmark
    } finally {
        try {
            [LarpBenchmarkDisplay]::Restore($previous)
        } finally {
            if ($started) { [LarpBenchmarkDisplay]::SetPower(2) }
        }
    }
} finally {
    $state.Dispose()
}
