/**
 * @file CudaDeviceManager.cu
 * @brief CUDA Device Manager - GPU Enumeration and Selection
 * 
 * Provides comprehensive GPU device management with:
 * - Device enumeration
 * - Context management
 * - Error handling with diagnostics
 * - Memory pool integration
 */

#include <cuda_runtime.h>
#include <device_launch_parameters.h>
#include <vector>
#include <mutex>
#include <atomic>
#include <sstream>
#include <iomanip>
#include <iostream>

namespace CoreNN {
namespace GPU {

// ============================================================================
// Device Info Structure
// ============================================================================

struct DeviceInfo {
    int deviceId;
    std::string name;
    size_t totalMemory;
    size_t freeMemory;
    size_t usedMemory;
    float usagePercent;
    int computeMajor;
    int computeMinor;
    bool isAvailable;
    size_t clockRate;
    int multiProcessorCount;
    int maxThreadsPerBlock;
    int sharedMemPerBlock;
    
    std::string toString() const {
        std::ostringstream oss;
        oss << "Device " << deviceId << ": " << name
            << " (Compute " << computeMajor << "." << computeMinor << ")\n"
            << "  Memory: " << (totalMemory / (1024 * 1024)) << " MB total, "
            << (freeMemory / (1024 * 1024)) << " MB free\n"
            << "  Clock: " << (clockRate / 1000) << " MHz\n"
            << "  SMs: " << multiProcessorCount << "\n";
        return oss.str();
    }
};

// ============================================================================
// CUDA Error Handling
// ============================================================================

inline cudaError_t checkCudaError(cudaError_t result, const char* operation) {
    if (result != cudaSuccess) {
        throw std::runtime_error(
            std::string("CUDA Error in ") + operation + ": " +
            cudaGetErrorString(result) + " (code: " +
            std::to_string(result) + ")");
    }
    return result;
}

inline cudaError_t checkCudaErrorSilent(cudaError_t result, const char* operation) {
    if (result != cudaSuccess) {
        // Log but don't throw for non-fatal errors
        std::cerr << "Warning: " << operation << " failed: " 
                  << cudaGetErrorString(result) << std::endl;
    }
    return result;
}

// ============================================================================
// Device Manager Class
// ============================================================================

class DeviceManager {
public:
    static DeviceManager& getInstance() {
        static DeviceManager instance;
        return instance;
    }
    
    // Initialization
    bool initialize(int deviceId = -1) {
        std::lock_guard<std::mutex> lock(mutex_);
        
        // Reset if already initialized
        if (isInitialized_) {
            shutdown();
        }
        
        // Check CUDA availability
        if (!isCudaAvailable()) {
            throw std::runtime_error("CUDA is not available");
        }
        
        // Get device count
        int deviceCount = 0;
        checkCudaError(cudaGetDeviceCount(&deviceCount), "cudaGetDeviceCount");
        
        if (deviceCount == 0) {
            throw std::runtime_error("No CUDA devices found");
        }
        
        // Select device or use default (0)
        if (deviceId < 0) {
            deviceId = 0;
        }
        
        if (deviceId >= deviceCount) {
            std::ostringstream oss;
            oss << "Requested device " << deviceId << " not found. Available: 0-" << deviceCount - 1;
            throw std::runtime_error(oss.str());
        }
        
        // Initialize device
        checkCudaError(cudaSetDevice(deviceId), "cudaSetDevice");
        
        // Get device properties
        cudaDeviceProp prop;
        checkCudaError(cudaGetDeviceProperties(&prop, deviceId), "cudaGetDeviceProperties");
        
        // Populate device info
        devices_.push_back(DeviceInfo{
            .deviceId = deviceId,
            .name = prop.name,
            .totalMemory = prop.totalGlobalMem,
            .freeMemory = prop.freeGlobalMem,
            .usedMemory = prop.totalGlobalMem - prop.freeGlobalMem,
            .usagePercent = (prop.totalGlobalMem > 0) ?
                (100.0f * prop.usedGlobalMem / prop.totalGlobalMem) : 0.0f,
            .computeMajor = prop.major,
            .computeMinor = prop.minor,
            .isAvailable = true,
            .clockRate = prop.clockRate,
            .multiProcessorCount = prop.multiProcessorCount,
            .maxThreadsPerBlock = prop.maxThreadsPerBlock,
            .sharedMemPerBlock = prop.sharedMemPerBlock
        });
        
        selectedDeviceId_ = deviceId;
        isInitialized_ = true;
        
        std::cout << "Initialized CUDA on device " << deviceId << ": " << prop.name << std::endl;
        return true;
    }
    
    // Device selection
    bool setDevice(int deviceId) {
        std::lock_guard<std::mutex> lock(mutex_);
        
        if (!isInitialized_) {
            throw std::runtime_error("DeviceManager not initialized");
        }
        
        if (deviceId < 0 || deviceId >= static_cast<int>(devices_.size())) {
            throw std::runtime_error(
                std::string("Invalid device ID: ") + std::to_string(deviceId));
        }
        
        checkCudaError(cudaSetDevice(deviceId), "cudaSetDevice");
        selectedDeviceId_ = deviceId;
        return true;
    }
    
    // Device enumeration
    std::vector<DeviceInfo> getDevices() {
        std::lock_guard<std::mutex> lock(mutex_);
        return devices_;
    }
    
    DeviceInfo getDeviceInfo() {
        std::lock_guard<std::mutex> lock(mutex_);
        
        if (selectedDeviceId_ < 0 || !isInitialized_) {
            return DeviceInfo();
        }
        
        for (const auto& dev : devices_) {
            if (dev.deviceId == selectedDeviceId_) {
                return dev;
            }
        }
        return DeviceInfo();
    }
    
    // Memory info
    DeviceMemoryInfo getMemoryInfo() {
        std::lock_guard<std::mutex> lock(mutex_);
        
        if (selectedDeviceId_ < 0) {
            return DeviceMemoryInfo{};
        }
        
        cudaDeviceProp prop;
        checkCudaError(cudaGetDeviceProperties(&prop, selectedDeviceId_), 
                      "cudaGetDeviceProperties");
        
        return DeviceMemoryInfo{
            .deviceId = selectedDeviceId_,
            .totalMemory = prop.totalGlobalMem,
            .freeMemory = prop.freeGlobalMem,
            .usedMemory = prop.usedGlobalMem,
            .usagePercent = 100.0f * prop.usedGlobalMem / prop.totalGlobalMem
        };
    }
    
    // Capabilities
    struct DeviceCapabilities {
        int maxThreadsPerBlock;
        int maxThreadBlockSize;
        int maxBlocksPerGrid;
        int maxGridDimX;
        int maxGridDimY;
        int maxGridDimZ;
        int maxBlocksPerMultiProcessor;
        int threadsPerMultiProcessor;
        int sharedMemoryPerBlock;
        int clockRate;
        int multiProcessorCount;
        size_t constantMemorySize;
        bool kernelExecTimeoutEnabled;
    };
    
    DeviceCapabilities getCapabilities() {
        std::lock_guard<std::mutex> lock(mutex_);
        
        if (selectedDeviceId_ < 0 || !isInitialized_) {
            return DeviceCapabilities{};
        }
        
        cudaDeviceProp prop;
        checkCudaError(cudaGetDeviceProperties(&prop, selectedDeviceId_),
                      "cudaGetDeviceProperties");
        
        return DeviceCapabilities{
            .maxThreadsPerBlock = prop.maxThreadsPerBlock,
            .maxThreadBlockSize = prop.maxThreadsPerBlock,
            .maxBlocksPerGrid = prop.maxGridDim[0] * prop.maxBlocksPerMultiProcessor * prop.multiProcessorCount,
            .maxGridDimX = prop.maxGridDim[0],
            .maxGridDimY = prop.maxGridDim[1],
            .maxGridDimZ = prop.maxGridDim[2],
            .maxBlocksPerMultiProcessor = prop.maxBlocksPerMultiProcessor,
            .threadsPerMultiProcessor = prop.maxThreadsPerMultiProcessor,
            .sharedMemoryPerBlock = prop.sharedMemPerBlock,
            .clockRate = prop.clockRate,
            .multiProcessorCount = prop.multiProcessorCount,
            .constantMemorySize = prop.totalConstMem,
            .kernelExecTimeoutEnabled = prop.kernelExecTimeoutEnabled
        };
    }
    
    // CUDA version
    std::string getCudaVersion() {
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
    
    // Synchronization
    void synchronize() {
        std::lock_guard<std::mutex> lock(mutex_);
        checkCudaError(cudaDeviceSynchronize(), "cudaDeviceSynchronize");
    }
    
    // Cleanup
    void shutdown() {
        std::lock_guard<std::mutex> lock(mutex_);
        
        if (!isInitialized_) {
            return;
        }
        
        checkCudaError(cudaDeviceReset(), "cudaDeviceReset");
        
        selectedDeviceId_ = -1;
        isInitialized_ = false;
        devices_.clear();
    }
    
    // Query methods
    bool isInitialized() const { return isInitialized_; }
    int getSelectedDevice() const { return selectedDeviceId_; }
    bool isCudaAvailable() {
        try {
            checkCudaErrorSilent(cudaDeviceReset(), "cudaDeviceReset");
            return true;
        } catch (...) {
            return false;
        }
    }
    
    // Get current device count
    int getDeviceCount() {
        int count = 0;
        checkCudaError(cudaGetDeviceCount(&count), "cudaGetDeviceCount");
        return count;
    }

private:
    DeviceManager() : selectedDeviceId_(-1), isInitialized_(false) {}
    
    ~DeviceManager() {
        shutdown();
    }
    
    DeviceManager(const DeviceManager&) = delete;
    DeviceManager& operator=(const DeviceManager&) = delete;
    
    int selectedDeviceId_;
    bool isInitialized_;
    std::vector<DeviceInfo> devices_;
    std::mutex mutex_;
};

// ============================================================================
// Device Memory Info Structure
// ============================================================================

struct DeviceMemoryInfo {
    int deviceId;
    size_t totalMemory;
    size_t freeMemory;
    size_t usedMemory;
    float usagePercent;
    
    std::string toString() const {
        std::ostringstream oss;
        oss << "Device " << deviceId << " Memory:\n"
            << "  Total: " << (totalMemory / (1024 * 1024 * 1024)) << " GB\n"
            << "  Free: " << (freeMemory / (1024 * 1024 * 1024)) << " GB\n"
            << "  Used: " << (usedMemory / (1024 * 1024 * 1024)) << " GB\n"
            << "  Usage: " << std::fixed << std::setprecision(2) << usagePercent << "%";
        return oss.str();
    }
};

// ============================================================================
// Global Device Manager Instance
// ============================================================================

static DeviceManager& getDeviceManager() {
    return DeviceManager::getInstance();
}

// ============================================================================
// Convenience Functions
// ============================================================================

inline bool initCUDA(int deviceId = -1) {
    try {
        getDeviceManager().initialize(deviceId);
        return true;
    } catch (const std::exception& e) {
        std::cerr << "CUDA initialization failed: " << e.what() << std::endl;
        return false;
    }
}

inline DeviceInfo getCUDADeviceInfo() {
    return getDeviceManager().getDeviceInfo();
}

inline DeviceMemoryInfo getCUDAMemoryInfo() {
    return getDeviceManager().getMemoryInfo();
}

inline void syncCUDA() {
    getDeviceManager().synchronize();
}

inline std::string getCUADeviceName() {
    return getDeviceManager().getDeviceInfo().name;
}

// ============================================================================
// CUDA Context Management
// ============================================================================

inline cudaError_t createContext(cudaStream_t* stream, cudaEvent_t* event) {
    cudaError_t err;
    
    if (stream) {
        err = checkCudaError(cudaStreamCreate(stream), "cudaStreamCreate");
        if (err != cudaSuccess) return err;
    }
    
    if (event) {
        err = checkCudaError(cudaEventCreate(event), "cudaEventCreate");
        if (err != cudaSuccess) return err;
    }
    
    return cudaSuccess;
}

inline cudaError_t destroyContext(cudaStream_t stream, cudaEvent_t event) {
    if (stream) {
        checkCudaError(cudaStreamDestroy(stream), "cudaStreamDestroy");
    }
    if (event) {
        checkCudaError(cudaEventDestroy(event), "cudaEventDestroy");
    }
    return cudaSuccess;
}

// ============================================================================
} // namespace GPU
} // namespace CoreNN
