using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;

internal static class Program
{
    private static int Main()
    {
        return RunAsync().GetAwaiter().GetResult();
    }

    private static async Task<int> RunAsync()
    {
        var cancellation = new CancellationTokenSource();
        ConsoleCancelEventHandler onCancel = (sender, e) => { e.Cancel = true; cancellation.Cancel(); };
        Console.CancelKeyPress += onCancel;
        PkrgClient device = null;
        LightingState original = null;
        Exception failure = null;
        Exception restoreFailure = null;
        bool changed = false;
        bool canceled = false;
        try
        {
            string path = WindowsHid.FindPath();
            Console.WriteLine("HID interface: " + path);
            device = new PkrgClient(WindowsHid.Open(path));
            await device.CheckCapabilities();
            cancellation.Token.ThrowIfCancellationRequested();
            original = await device.Capture();
            cancellation.Token.ThrowIfCancellationRequested();

            Console.WriteLine("All keys will temporarily go dark. LED 13 should then turn red for 10 seconds.");
            changed = true;
            await device.SetOem(1, 0); // Hide intermediate effects during the switch.
            cancellation.Token.ThrowIfCancellationRequested();
            await device.SetMode(0);
            cancellation.Token.ThrowIfCancellationRequested();
            await device.WriteFrame(new byte[92 * 3]);
            cancellation.Token.ThrowIfCancellationRequested();
            await device.SetOem(2, 6); // Per-key effect
            cancellation.Token.ThrowIfCancellationRequested();
            await device.SetMode(1);
            cancellation.Token.ThrowIfCancellationRequested();
            await device.WriteRange(13, new byte[] { 255, 0, 0 });
            cancellation.Token.ThrowIfCancellationRequested();
            await device.SetOem(1, 9); // Show the test pattern.
            cancellation.Token.ThrowIfCancellationRequested();

            byte[] frame = await device.ReadFrame();
            for (int i = 0; i < frame.Length; i++)
            {
                byte expected = i == 13 * 3 ? (byte)255 : (byte)0;
                if (frame[i] != expected)
                    throw new InvalidDataException("The LED frame did not match the requested colors.");
            }
            Console.WriteLine("LED 13 was written and read back. Check the AudioMute key now.");
            await Task.Delay(TimeSpan.FromSeconds(10), cancellation.Token);
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
        {
            canceled = true;
        }
        catch (Exception error)
        {
            failure = error;
        }
        finally
        {
            if (changed && original != null)
            {
                try
                {
                    if (device.Faulted)
                        throw new IOException("HID communication is out of sync; automatic restoration is not safe.");
                    await device.SetOem(1, 0);
                    await device.SetMode(0);
                    await device.WriteFrame(original.Colors);
                    await device.SetOem(2, original.Effect);
                    await device.SetMode(original.Enabled);
                    await device.SetOem(1, original.Brightness);
                    LightingState restored = await device.Capture();
                    if (!original.EqualsState(restored))
                        throw new InvalidDataException("The restored lighting state did not match the original state.");
                    Console.WriteLine("Original lighting state restored and verified.");
                }
                catch (Exception error)
                {
                    restoreFailure = error;
                }
            }
            if (device != null)
            {
                try { device.Dispose(); }
                catch (Exception error) { if (restoreFailure == null) restoreFailure = error; }
            }
            Console.CancelKeyPress -= onCancel;
            cancellation.Dispose();
        }

        if (failure != null) Console.Error.WriteLine("Test failed: " + failure);
        if (restoreFailure != null) Console.Error.WriteLine("Lighting restoration failed: " + restoreFailure);
        if (failure != null || restoreFailure != null) return 1;
        if (canceled)
        {
            Console.Error.WriteLine("Test canceled.");
            return 130;
        }
        return 0;
    }
}
