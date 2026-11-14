using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

internal static class Program
{
    private static void Main()
    {
        Check().GetAwaiter().GetResult();
        Console.WriteLine("Lighting session check passed.");
    }

    private static void Assert(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static async Task Check()
    {
        var fake = new FakeHid();
        var client = new PkrgClient(fake);
        using (var session = new LightingSession(client))
        {
            await session.Begin();
            Assert(fake.Brightness == 0 && fake.Mode == 1 && fake.Effect == 6, "Initialization failed.");
            Assert(fake.Colors.All(value => value == 0), "Other LEDs were not cleared.");

            await session.Apply(13, 255, 128, 0, 4);
            Assert(fake.Brightness == 4 && fake.OnlyLed(13, 255, 128, 0), "First LED or brightness incorrect.");
            await session.Apply(35, 1, 2, 3, 9);
            Assert(fake.Brightness == 9 && fake.OnlyLed(35, 1, 2, 3), "Previous LED remained on.");
            await session.Apply(35, 30, 60, 90, 0);
            Assert(fake.Brightness == 0 && fake.OnlyLed(35, 30, 60, 90), "Color update incorrect.");
            await session.Restore();
            Assert(fake.IsOriginal(), "Original state was not restored.");
        }

        var enabled = new FakeHid { Mode = 1 };
        using (var session = new LightingSession(new PkrgClient(enabled)))
        {
            await session.Begin();
            await session.Apply(13, 255, 128, 0, 5);
            await session.Restore();
            Assert(enabled.IsOriginal(1), "An originally enabled override was not restored.");
        }

        var incompatible = new FakeHid { CorruptNextResponse = true };
        using (var session = new LightingSession(new PkrgClient(incompatible)))
        {
            try { await session.Begin(); throw new Exception("Corrupt capabilities were accepted."); }
            catch (InvalidDataException) { }
            await session.Restore();
            Assert(incompatible.Writes == 1 && incompatible.IsOriginal(), "An incompatible device was modified.");
        }

        var broken = new FakeHid();
        var brokenClient = new PkrgClient(broken);
        using (var session = new LightingSession(brokenClient))
        {
            await session.Begin();
            broken.CorruptNextResponse = true;
            try { await session.Apply(13, 255, 0, 0, 9); throw new Exception("Corrupt reply was accepted."); }
            catch (InvalidDataException) { }
            Assert(brokenClient.Faulted, "Corrupt reply did not fault the connection.");
            int writes = broken.Writes;
            try { await session.Restore(); throw new Exception("Unsafe restore was accepted."); }
            catch (IOException) { }
            Assert(broken.Writes == writes, "Restore wrote to an out-of-sync connection.");
        }
    }
}

// Simulates only the PKRG/OEM commands used by the test session; never opens hardware.
internal sealed class FakeHid : Stream
{
    internal readonly byte[] Colors = Enumerable.Range(0, 276).Select(i => (byte)(i % 251)).ToArray();
    internal byte Mode, Brightness = 4, Effect = 7;
    internal bool CorruptNextResponse;
    internal int Writes;
    private byte[] reply;

    internal bool OnlyLed(int led, byte red, byte green, byte blue)
    {
        byte[] color = { red, green, blue };
        for (int i = 0; i < Colors.Length; i++)
            if (Colors[i] != (i >= led * 3 && i < led * 3 + 3 ? color[i - led * 3] : 0)) return false;
        return true;
    }

    internal bool IsOriginal(byte expectedMode = 0)
    {
        return Mode == expectedMode && Brightness == 4 && Effect == 7 &&
               Enumerable.Range(0, Colors.Length).All(i => Colors[i] == (byte)(i % 251));
    }

    public override bool CanRead { get { return true; } }
    public override bool CanSeek { get { return false; } }
    public override bool CanWrite { get { return true; } }
    public override long Length { get { throw new NotSupportedException(); } }
    public override long Position { get { throw new NotSupportedException(); } set { throw new NotSupportedException(); } }
    public override void Flush() { }
    public override long Seek(long offset, SeekOrigin origin) { throw new NotSupportedException(); }
    public override void SetLength(long value) { throw new NotSupportedException(); }

    public override void Write(byte[] buffer, int offset, int count)
    {
        if (count != 33 || buffer[offset] != 0) throw new InvalidDataException("Invalid HID report.");
        Writes++;
        reply = new byte[33];
        Buffer.BlockCopy(buffer, offset, reply, 0, count);
        byte command = reply[1], channel = reply[2], operation = reply[3];
        if (channel == 0x7F)
        {
            reply[4] = 0;
            if (operation == 0 && command == 8)
            {
                reply[5] = (byte)'P'; reply[6] = (byte)'K'; reply[7] = (byte)'R'; reply[8] = (byte)'G';
                reply[9] = 2; reply[10] = 92; reply[11] = 8; reply[12] = Mode; reply[13] = 9; reply[14] = 11;
            }
            else if (operation == 1)
            {
                if (command == 7)
                {
                    if (Brightness != 0) throw new InvalidDataException("Mode changed at nonzero brightness.");
                    Mode = reply[5];
                }
                reply[5] = Mode;
            }
            else if (operation == 2)
            {
                int start = reply[5], length = reply[6];
                if (length < 1 || length > 8 || start + length > 92) throw new InvalidDataException("Bad LED range.");
                if (command == 7) Buffer.BlockCopy(reply, 7, Colors, start * 3, length * 3);
                else if (command == 8) Buffer.BlockCopy(Colors, start * 3, reply, 7, length * 3);
                else throw new InvalidDataException("Bad RGB command.");
            }
            else throw new InvalidDataException("Bad PKRG operation.");
        }
        else if (channel == 3 && (operation == 1 || operation == 2))
        {
            if (command == 7)
            {
                if (operation == 1) Brightness = reply[4];
                else
                {
                    if (Brightness != 0) throw new InvalidDataException("Effect changed at nonzero brightness.");
                    Effect = reply[4];
                }
            }
            reply[4] = operation == 1 ? Brightness : Effect;
        }
        else throw new InvalidDataException("Unexpected command.");
        if (CorruptNextResponse) { reply[3] ^= 1; CorruptNextResponse = false; }
    }

    public override int Read(byte[] buffer, int offset, int count)
    {
        if (reply == null || count < reply.Length) throw new InvalidDataException("Missing HID response.");
        Buffer.BlockCopy(reply, 0, buffer, offset, reply.Length);
        reply = null;
        return 33;
    }

    public override Task WriteAsync(byte[] buffer, int offset, int count, CancellationToken token)
    {
        Write(buffer, offset, count);
        return Task.FromResult(0);
    }

    public override Task<int> ReadAsync(byte[] buffer, int offset, int count, CancellationToken token)
    {
        return Task.FromResult(Read(buffer, offset, count));
    }
}
