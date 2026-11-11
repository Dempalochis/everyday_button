using System;
using System.Runtime.InteropServices;

namespace EverydayButton
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    internal class DeviceEnumerator { }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"),
        InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int flow, uint mask, out IntPtr devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IAudioDevice device);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"),
        InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAudioDevice
    {
        [PreserveSig] int Activate(ref Guid id, uint context, IntPtr parameters,
            [MarshalAs(UnmanagedType.IUnknown)] out object instance);
    }

    [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"),
        InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IEndpointVolume
    {
        [PreserveSig] int RegisterControlChangeNotify(IntPtr callback);
        [PreserveSig] int UnregisterControlChangeNotify(IntPtr callback);
        [PreserveSig] int GetChannelCount(out uint count);
        [PreserveSig] int SetMasterVolumeLevel(float level, ref Guid context);
        [PreserveSig] int SetMasterVolumeLevelScalar(float level, ref Guid context);
        [PreserveSig] int GetMasterVolumeLevel(out float level);
        [PreserveSig] int GetMasterVolumeLevelScalar(out float level);
        [PreserveSig] int SetChannelVolumeLevel(uint channel, float level, ref Guid context);
        [PreserveSig] int SetChannelVolumeLevelScalar(uint channel, float level, ref Guid context);
        [PreserveSig] int GetChannelVolumeLevel(uint channel, out float level);
        [PreserveSig] int GetChannelVolumeLevelScalar(uint channel, out float level);
        [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool muted, ref Guid context);
        [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool muted);
    }

    public static class Audio
    {
        private static float AccessVolume(int role, bool mute)
        {
            IDeviceEnumerator enumerator = null;
            IAudioDevice device = null;
            object instance = null;
            try
            {
                enumerator = (IDeviceEnumerator)new DeviceEnumerator();
                Marshal.ThrowExceptionForHR(enumerator.GetDefaultAudioEndpoint(0, role, out device));
                Guid id = typeof(IEndpointVolume).GUID;
                Marshal.ThrowExceptionForHR(device.Activate(ref id, 23, IntPtr.Zero, out instance));
                IEndpointVolume volume = (IEndpointVolume)instance;
                if (mute)
                {
                    Guid context = Guid.Empty;
                    Marshal.ThrowExceptionForHR(volume.SetMute(true, ref context));
                    bool muted;
                    Marshal.ThrowExceptionForHR(volume.GetMute(out muted));
                    if (!muted) { throw new InvalidOperationException("The default playback device was not muted."); }
                }
                float current;
                Marshal.ThrowExceptionForHR(volume.GetMasterVolumeLevelScalar(out current));
                return current;
            }
            finally
            {
                if (instance != null) { Marshal.ReleaseComObject(instance); }
                if (device != null) { Marshal.ReleaseComObject(device); }
                if (enumerator != null) { Marshal.ReleaseComObject(enumerator); }
            }
        }

        public static float GetDefaultPlaybackVolume(int role)
        {
            return AccessVolume(role, false);
        }

        public static void MuteDefaultPlayback()
        {
            // Cover console, multimedia, and communications default output devices.
            for (int role = 0; role < 3; role++)
            {
                AccessVolume(role, true);
            }
        }
    }
}
