using System;

namespace CoreNN.GpuAbstraction
{
    public static class CudaDeviceManager
    {
        public static bool IsAvailable => false; // CUDA not available on this system

        public static void Initialize() { }
        public static void SelectBestDevice() { }
        public static bool IsGpuAvailable() => false;
        public static void SetSelectedDevice(int deviceId) { }
        public static int GetDevice(int index) => -1;
        public static void FreeDeviceResources() { }
    }
}
