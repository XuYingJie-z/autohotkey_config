using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

internal static class WindowsHid
{
    private const string InterfaceId = "VID_320F&PID_5055&MI_01#";

    internal static string FindPath()
    {
        Guid hidGuid;
        HidD_GetHidGuid(out hidGuid);
        IntPtr devices = SetupDiGetClassDevs(ref hidGuid, IntPtr.Zero, IntPtr.Zero, 0x12);
        if (devices == new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
        var matches = new List<string>();
        try
        {
            for (uint index = 0; ; index++)
            {
                var data = new DeviceInterfaceData();
                data.Size = Marshal.SizeOf(typeof(DeviceInterfaceData));
                if (!SetupDiEnumDeviceInterfaces(devices, IntPtr.Zero, ref hidGuid, index, ref data))
                {
                    int error = Marshal.GetLastWin32Error();
                    if (error == 259) break;
                    throw new Win32Exception(error);
                }
                int size;
                SetupDiGetDeviceInterfaceDetail(devices, ref data, IntPtr.Zero, 0, out size, IntPtr.Zero);
                int detailError = Marshal.GetLastWin32Error();
                if (detailError != 122 || size <= 0) throw new Win32Exception(detailError);
                IntPtr detail = Marshal.AllocHGlobal(size);
                try
                {
                    Marshal.WriteInt32(detail, IntPtr.Size == 8 ? 8 : 6);
                    if (!SetupDiGetDeviceInterfaceDetail(devices, ref data, detail, size, out size, IntPtr.Zero))
                        throw new Win32Exception(Marshal.GetLastWin32Error());
                    string path = Marshal.PtrToStringUni(IntPtr.Add(detail, 4));
                    if (path != null && path.IndexOf(InterfaceId, StringComparison.OrdinalIgnoreCase) >= 0)
                        matches.Add(path);
                }
                finally { Marshal.FreeHGlobal(detail); }
            }
        }
        finally { SetupDiDestroyDeviceInfoList(devices); }
        if (matches.Count != 1)
            throw new InvalidOperationException("Expected one matching HID interface, found " + matches.Count + ".");
        return matches[0];
    }

    internal static FileStream Open(string path)
    {
        SafeFileHandle handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0x40000000, IntPtr.Zero);
        if (handle.IsInvalid)
        {
            int error = Marshal.GetLastWin32Error();
            handle.Dispose();
            throw new Win32Exception(error, "Could not open the HID interface.");
        }
        try
        {
            IntPtr preparsed;
            if (!HidD_GetPreparsedData(handle, out preparsed))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not inspect the HID interface.");
            try
            {
                IntPtr caps = Marshal.AllocHGlobal(64);
                try
                {
                    if (HidP_GetCaps(preparsed, caps) != 0x00110000 ||
                        (ushort)Marshal.ReadInt16(caps, 0) != 0x0061 ||
                        (ushort)Marshal.ReadInt16(caps, 2) != 0xFF60 ||
                        Marshal.ReadInt16(caps, 4) != 33 || Marshal.ReadInt16(caps, 6) != 33)
                        throw new InvalidDataException("The HID usage or report lengths are incompatible.");
                }
                finally { Marshal.FreeHGlobal(caps); }
            }
            finally { HidD_FreePreparsedData(preparsed); }
            return new FileStream(handle, FileAccess.ReadWrite, 1, true);
        }
        catch
        {
            handle.Dispose();
            throw;
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DeviceInterfaceData
    {
        public int Size;
        public Guid ClassGuid;
        public int Flags;
        public IntPtr Reserved;
    }

    [DllImport("hid.dll")]
    private static extern void HidD_GetHidGuid(out Guid guid);
    [DllImport("hid.dll", SetLastError = true)]
    private static extern bool HidD_GetPreparsedData(SafeFileHandle handle, out IntPtr data);
    [DllImport("hid.dll")]
    private static extern bool HidD_FreePreparsedData(IntPtr data);
    [DllImport("hid.dll")]
    private static extern uint HidP_GetCaps(IntPtr data, IntPtr caps);
    [DllImport("setupapi.dll", EntryPoint = "SetupDiGetClassDevsW", ExactSpelling = true, SetLastError = true)]
    private static extern IntPtr SetupDiGetClassDevs(ref Guid guid, IntPtr enumerator, IntPtr parent, uint flags);
    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern bool SetupDiEnumDeviceInterfaces(IntPtr devices, IntPtr data, ref Guid guid, uint index, ref DeviceInterfaceData result);
    [DllImport("setupapi.dll", EntryPoint = "SetupDiGetDeviceInterfaceDetailW", ExactSpelling = true, SetLastError = true)]
    private static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr devices, ref DeviceInterfaceData data, IntPtr detail, int size, out int requiredSize, IntPtr deviceInfo);
    [DllImport("setupapi.dll")]
    private static extern bool SetupDiDestroyDeviceInfoList(IntPtr devices);
    [DllImport("kernel32.dll", EntryPoint = "CreateFileW", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern SafeFileHandle CreateFile(string path, uint access, uint share, IntPtr security, uint creation, uint flags, IntPtr template);
}
