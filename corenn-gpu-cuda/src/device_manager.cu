/**
 * @file device_manager.cu
 * @brief CUDA Device Manager Implementation
 * 
 * Implements GPU device detection, selection, and context management.
 */

#include "device_manager.cuh"
#include <cuda_runtime.h>
#include <device_launch_parameters.h>
#include <iostream>
#include <sstream>
#include <iomanip>
#include <cstring>

namespace CoreNN {
namespace GPU {

// Helper function to check CUDA errors
inline cudaError_t checkCudaError(cudaError_t result, const char* operation) {
    if (result != cudaSuccess) {
        throw CudaError(std::string("CUDA Error in ") + operation + ": " + 
                       cudaGetErrorString(result));
    }
    return result;
}

// Helper function to get device info
inline cudaError_t getDeviceProperties(int device, cudaDeviceProp* prop) {
    return checkCudaError(cudaGetDeviceProperties(prop, device), "cudaGetDeviceProperties");
}

// Helper function to format memory size
inline std::string formatMemorySize(size_t size) {
    const char* units[] = {"B", "KB", "MB", "GB", "TB"};
    int unit = 0;
    double sizeInBytes = static_cast<double>(size);
    
    while (sizeInBytes >= 1024.0 && unit < 4) {
        sizeInBytes /= 1024.0;
        unit++;
    }
    
    std::ostringstream oss;
    oss << std::fixed << std::setprecision(2) << sizeInBytes << " " << units[unit];
    return oss.str();
}

// Initialize a single device
inline cudaError_t initializeDevice(int deviceId) {
    return checkCudaError(cudaSetDevice(deviceId), "cudaSetDevice");
}

// Get device count
inline cudaError_t getDeviceCount(int* count) {
    return checkCudaError(cudaGetDeviceCount(count), "cudaGetDeviceCount");
}

// Check if CUDA is available
inline cudaError_t checkCudaAvailability() {
    return checkCudaError(cudaDeviceReset(), "cudaDeviceReset");
}

DeviceManager::DeviceManager() 
    : selectedDevice_(-1), initialized_(false), deviceSelected_(false) {
}

DeviceManager::~DeviceManager() {
    shutdown();
}

bool DeviceManager::initialize(int deviceId) {
    std::lock_guard<std::mutex> lock(mutex_);
    
    // Reset any existing context
    if (initialized_) {
        shutdown();
    }
    
    // Check CUDA availability
    if (!isCudaAvailable()) {
        throw CudaError("CUDA is not available");
    }
    
    // Get device count
    int deviceCount;
    checkCudaError(getDeviceCount(&deviceCount), "getDeviceCount");
    
    if (deviceCount == 0) {
        throw CudaError("No CUDA devices found");
    }
    
    // Select device or use default (0)
    if (deviceId < 0) {
        deviceId = 0;
    }
    
    if (deviceId >= deviceCount) {
        std::ostringstream oss;
        oss << "Requested device " << deviceId << " not found. Available: 0-" << deviceCount - 1;
        throw CudaError(oss.str());
    }
    
    // Initialize device
    checkCudaError(initializeDevice(deviceId), "initializeDevice");
    
    // Get device properties
    cudaDeviceProp prop;
    checkCudaError(getDeviceProperties(deviceId, &prop), "getDeviceProperties");
    
    // Populate device info
    DeviceInfo info;
    info.deviceId = deviceId;
    info.name = prop.name;
    info.totalMemory = prop.totalGlobalMem;
    info.freeMemory = prop.freeGlobalMem;
    info.computeCapabilityMajor = prop.major;
    info.computeCapabilityMinor = prop.minor;
    info.isAvailable = true;
    
    devices_.push_back(info);
    selectedDevice_ = deviceId;
    initialized_ = true;
    deviceSelected_ = true;
    
    return true;
}

void DeviceManager::shutdown() {
    std::lock_guard<std::mutex> lock(mutex_);
    
    if (!initialized_) {
        return;
    }
    
    // Reset device
    checkCudaError(cudaDeviceReset(), "cudaDeviceReset");
    
    selectedDevice_ = -1;
    deviceSelected_ = false;
    initialized_ = false;
    devices_.clear();
}

bool DeviceManager::setDevice(int deviceId) {
    std::lock_guard<std::mutex> lock(mutex_);
    
    if (!initialized_) {
        throw CudaError("DeviceManager not initialized");
    }
    
    if (deviceId < 0 || deviceId >= static_cast<int>(devices_.size())) {
        throw CudaError(std::string("Invalid device ID: ") + std::to_string(deviceId));
    }
    
    int result = cudaSetDevice(deviceId);
    if (result != cudaSuccess) {
        throw CudaError(cudaGetErrorString(result));
    }
    
    selectedDevice_ = deviceId;
    return true;
}

std::vector<DeviceInfo> DeviceManager::getDevices() {
    std::lock_guard<std::mutex> lock(mutex_);
    return devices_;
}

DeviceInfo DeviceManager::getBestDevice(bool prioritizeMemory, int minComputeCap) {
    std::lock_guard<std::mutex> lock(mutex_);
    
    if (devices_.empty()) {
        throw CudaError("No devices available");
    }
    
    // If only one device, return it
    if (devices_.size() == 1) {
        return devices_[0];
    }
    
    // Sort devices based on criteria
    auto cmp = [&](const DeviceInfo& a, const DeviceInfo& b) {
        // First by compute capability
        if (a.computeCapabilityMajor * 10 + a.computeCapabilityMinor !=
            b.computeCapabilityMajor * 10 + b.computeCapabilityMinor) {
            return a.computeCapabilityMajor * 10 + a.computeCapabilityMinor >
                   b.computeCapabilityMajor * 10 + b.computeCapabilityMinor;
        }
        // Then by memory (if prioritizing memory)
        if (prioritizeMemory) {
            return a.totalMemory > b.totalMemory;
        }
        // Otherwise, prefer devices with more free memory
        return a.freeMemory > b.freeMemory;
    };
    
    std::sort(devices_.begin(), devices_.end(), cmp);
    
    return devices_[0];
}

DeviceInfo DeviceManager::getDeviceInfo() {
    std::lock_guard<std::mutex> lock(mutex_);
    
    if (selectedDevice_ < 0 || !initialized_) {
        return DeviceInfo();
    }
    
    // Find selected device
    for (const auto& dev : devices_) {
        if (dev.deviceId == selectedDevice_) {
            return dev;
        }
    }
    
    return DeviceInfo();
}

bool DeviceManager::isCudaAvailable() {
    try {
        checkCudaError(checkCudaAvailability(), "cudaDeviceReset");
        return true;
    } catch (...) {
        return false;
    }
}

std::string DeviceManager::getCudaVersion() {
    try {
        int major, minor;
        cudaGetVersion(&major);
        return "CUDA " + std::to_string(major / 1000) + "." + 
               std::to_string(major % 1000) + "." + 
               std::to_string(minor / 10);
    } catch (...) {
        return "Unknown";
    }
}

DeviceInfo DeviceManager::getMemoryInfo() {
    std::lock_guard<std::mutex> lock(mutex_);
    
    if (selectedDevice_ < 0) {
        return DeviceInfo();
    }
    
    cudaDeviceProp prop;
    checkCudaError(getDeviceProperties(selectedDevice_, &prop), "getDeviceProperties");
    
    DeviceInfo info;
    info.deviceId = selectedDevice_;
    info.totalMemory = prop.totalGlobalMem;
    info.freeMemory = prop.freeGlobalMem;
    info.isAvailable = true;
    
    info.used = info.totalMemory - info.freeMemory;
    info.usagePercent = (info.totalMemory > 0) ? 
                        (static_cast<float>(info.used) / info.totalMemory * 100.0f) : 0.0f;
    
    return info;
}

void DeviceManager::synchronize() {
    std::lock_guard<std::mutex> lock(mutex_);
    checkCudaError(cudaDeviceSynchronize(), "cudaDeviceSynchronize");
}

DeviceManager::DeviceCapabilities DeviceManager::getCapabilities() {
    std::lock_guard<std::mutex> lock(mutex_);
    
    if (selectedDevice_ < 0 || !initialized_) {
        return DeviceCapabilities{};
    }
    
    cudaDeviceProp prop;
    checkCudaError(getDeviceProperties(selectedDevice_, &prop), "getDeviceProperties");
    
    DeviceCapabilities caps;
    caps.maxThreadsPerBlock = prop.maxThreadsPerBlock;
    caps.maxThreadBlockSize = prop.maxThreadsPerBlock;
    caps.maxBlocksPerGrid = prop.maxBlocksPerBlockDim[0] * prop.maxBlocksPerMultiProcessor * prop.multiProcessorCount;
    caps.maxGridDimX = prop.maxGridDim[0];
    caps.maxGridDimY = prop.maxGridDim[1];
    caps.maxGridDimZ = prop.maxGridDim[2];
    caps.maxBlocksPerMultiprocessor = prop.maxBlocksPerMultiProcessor;
    caps.threadsPerMultiProcessor = prop.maxThreadsPerMultiProcessor;
    caps.sharedMemoryPerBlock = prop.sharedMemPerBlock;
    caps.clockRate = prop.clockRate;
    caps.multiProcessorCount = prop.multiProcessorCount;
    caps.constantMemorySize = prop.totalConstMem;
    caps.kernelExecTimeoutEnabled = prop.kernelExecTimeoutEnabled;
    
    return caps;
}

} // namespace GPU
} // namespace CoreNN
