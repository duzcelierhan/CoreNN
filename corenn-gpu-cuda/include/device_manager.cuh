/**
 * @file device_manager.cuh
 * @brief CUDA Device Manager Header
 * 
 * Provides device detection, selection, and context management.
 */

#pragma once

#include <cuda_runtime.h>
#include <stdexcept>
#include <vector>
#include <string>
#include <mutex>
#include <atomic>

namespace CoreNN {
namespace GPU {

/**
 * @brief CUDA error exception
 */
class CudaError : public std::runtime_error {
public:
    explicit CudaError(const char* message) : std::runtime_error(message) {}
    explicit CudaError(const std::string& message) : std::runtime_error(message) {}
};

/**
 * @brief GPU device information
 */
struct DeviceInfo {
    int deviceId;
    std::string name;
    size_t totalMemory;
    size_t freeMemory;
    int computeCapabilityMajor;
    int computeCapabilityMinor;
    bool isAvailable;
    
    DeviceInfo() : deviceId(0), totalMemory(0), freeMemory(0), 
                   computeCapabilityMajor(0), computeCapabilityMinor(0),
                   isAvailable(false) {}
};

/**
 * @brief CUDA device manager for device selection and context management
 * 
 * Handles GPU device enumeration, selection, and CUDA context lifecycle.
 * Implements RAII patterns for automatic cleanup.
 */
class DeviceManager {
public:
    static DeviceManager& getInstance() {
        static DeviceManager instance;
        return instance;
    }
    
    DeviceManager(const DeviceManager&) = delete;
    DeviceManager& operator=(const DeviceManager&) = delete;
    
    /**
     * @brief Initialize the device manager
     * @param deviceId Optional device ID to initialize on
     * @return true if initialization succeeded
     */
    bool initialize(int deviceId = -1);
    
    /**
     * @brief Shutdown and clean up CUDA context
     */
    void shutdown();
    
    /**
     * @brief Get the currently selected device ID
     * @return Device ID or -1 if not initialized
     */
    int getSelectedDevice() const { return selectedDevice_; }
    
    /**
     * @brief Set the selected device
     * @param deviceId Device ID to select
     * @return true if successful
     */
    bool setDevice(int deviceId);
    
    /**
     * @brief Get all available GPU devices
     * @return Vector of device information
     */
    std::vector<DeviceInfo> getDevices();
    
    /**
     * @brief Get the best available device based on criteria
     * @param prioritizeMemory If true, prefer devices with more memory
     * @param minComputeCap Minimum compute capability (e.g., 8 for compute 8.x)
     * @return DeviceInfo for the best device
     */
    DeviceInfo getBestDevice(bool prioritizeMemory = true, int minComputeCap = 8);
    
    /**
     * @brief Check if CUDA is available
     * @return true if CUDA is available
     */
    static bool isCudaAvailable();
    
    /**
     * @brief Get CUDA version
     * @return CUDA version string
     */
    static std::string getCudaVersion();
    
    /**
     * @brief Get the currently selected device info
     * @return DeviceInfo for selected device
     */
    DeviceInfo getDeviceInfo();
    
    /**
     * @brief Get memory info for selected device
     * @return Memory statistics
     */
    struct MemoryInfo {
        size_t total;
        size_t free;
        size_t used;
        float usagePercent;
    } getMemoryInfo();
    
    /**
     * @brief Synchronize all GPU contexts
     */
    void synchronize();
    
    /**
     * @brief Get detailed device capabilities
     * @return Device capabilities
     */
    struct DeviceCapabilities {
        int maxThreadsPerBlock;
        int maxThreadBlockSize;
        int maxBlocksPerGrid;
        int maxGridDimX;
        int maxGridDimY;
        int maxGridDimZ;
        int maxBlocksPerMultiprocessor;
        int threadsPerMultiProcessor;
        size_t sharedMemoryPerBlock;
        int clockRate; // MHz
        int multiProcessorCount;
        int constantMemorySize;
        int kernelExecTimeoutEnabled;
    };
    
    DeviceCapabilities getCapabilities();

private:
    DeviceManager();
    ~DeviceManager();
    
    int selectedDevice_;
    std::vector<DeviceInfo> devices_;
    std::vector<DeviceInfo> lastError_;
    std::mutex mutex_;
    bool initialized_;
    bool deviceSelected_;
};

} // namespace GPU
} // namespace CoreNN
