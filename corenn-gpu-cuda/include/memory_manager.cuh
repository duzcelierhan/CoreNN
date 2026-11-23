/**
 * @file memory_manager.cuh
 * @brief CUDA Memory Manager Header
 * 
 * Provides safe memory allocation, deallocation, and memory pool management.
 * Implements RAII patterns for automatic cleanup.
 */

#pragma once

#include "device_manager.cuh"
#include <cuda_runtime.h>
#include <cub/cub.cuh>
#include <memory>
#include <vector>
#include <stdexcept>
#include <algorithm>

namespace CoreNN {
namespace GPU {

/**
 * @brief CUDA memory error exception
 */
class MemoryError : public std::runtime_error {
public:
    explicit MemoryError(const std::string& message) : std::runtime_error(message) {}
};

/**
 * @brief Memory allocation result
 */
struct AllocationResult {
    cudaPointerAttribute_t attributes;
    bool success;
    std::string error;
    
    bool operator==(const AllocationResult& other) const {
        return success == other.success && 
               error == other.error;
    }
};

/**
 * @brief RAII wrapper for GPU memory pointer
 * 
 * Automatically manages memory allocation and deallocation.
 * Supports both device and unified memory.
 */
class GpuMemory {
public:
    /**
     * @brief Memory allocation flags
     */
    enum class AllocationType {
        Device,      // CUDA device memory
        Unified,     // CUDA unified memory
        Pinned,      // Pinned host memory
        Default     // Auto-select based on location
    };

    /**
     * @brief Memory allocation options
     */
    struct Options {
        bool useUnifiedMemory = false;
        bool usePinnedMemory = false;
        bool allowAllocationFailure = false;
        
        GpuMemory() = default;
    };

    /**
     * @brief Memory access type
     */
    enum class AccessType {
        Read,
        Write,
        ReadWrite
    };

    /**
     * @brief Memory location
     */
    enum class Location {
        Host,    // CPU memory
        Device,  // GPU memory
        Unified  // Unified memory
    };

    GpuMemory() : ptr_(nullptr), size_(0), type_(AllocationType::Device), 
                  location_(Location::Device), device_(0), 
                  access_type_(AccessType::ReadWrite) {}

    ~GpuMemory() {
        reset();
    }

    // Disable copy
    GpuMemory(const GpuMemory&) = delete;
    GpuMemory& operator=(const GpuMemory&) = delete;

    // Enable move
    GpuMemory(GpuMemory&& other) noexcept 
        : ptr_(other.ptr_), size_(other.size_), type_(other.type_),
          location_(other.location_), device_(other.device_),
          access_type_(other.access_type_) {
        other.ptr_ = nullptr;
        other.size_ = 0;
        other.type_ = AllocationType::Device;
        other.location_ = Location::Device;
        other.device_ = 0;
    }

    GpuMemory& operator=(GpuMemory&& other) noexcept {
        if (this != &other) {
            reset();
            ptr_ = other.ptr_;
            size_ = other.size_;
            type_ = other.type_;
            location_ = other.location_;
            device_ = other.device_;
            access_type_ = other.access_type_;
            
            other.ptr_ = nullptr;
            other.size_ = 0;
            other.type_ = AllocationType::Device;
            other.location_ = Location::Device;
            other.device_ = 0;
        }
        return *this;
    }

    /**
     * @brief Allocate device memory
     * @param bytes Number of bytes to allocate
     * @param type Memory type (device, unified, etc.)
     * @param options Allocation options
     * @return GpuMemory pointer
     */
    static GpuMemory allocate(size_t bytes, 
                             AllocationType type = AllocationType::Device,
                             const Options& options = Options());

    /**
     * @brief Allocate pinned host memory
     * @param bytes Number of bytes to allocate
     * @return GpuMemory pointer
     */
    static GpuMemory allocatePinned(size_t bytes);

    /**
     * @brief Allocate device memory from existing CPU data
     * @param data CPU data to copy
     * @param type Memory type
     * @return GpuMemory pointer
     */
    static GpuMemory allocateFromData(const float* data, size_t bytes,
                                     AllocationType type = AllocationType::Device);

    /**
     * @brief Allocate device memory from existing CPU data
     * @param data CPU data to copy
     * @param type Memory type
     * @return GpuMemory pointer
     */
    static GpuMemory allocateFromData(const double* data, size_t bytes,
                                     AllocationType type = AllocationType::Device);

    /**
     * @brief Allocate unified memory
     * @param bytes Number of bytes to allocate
     * @return GpuMemory pointer
     */
    static GpuMemory allocateUnified(size_t bytes);

    /**
     * @brief Allocate memory with specific access type
     * @param bytes Number of bytes
     * @param access Access type (read, write, read-write)
     * @return GpuMemory pointer
     */
    static GpuMemory allocate(size_t bytes, AccessType access = AccessType::ReadWrite);

    // Getters
    void* getPointer() const { return ptr_; }
    size_t getSize() const { return size_; }
    cudaPointerAttribute_t getAttributes() const { return attributes_; }
    cudaMemoryKind_t getMemoryKind() const { return memory_kind_; }
    AllocationType getType() const { return type_; }
    Location getLocation() const { return location_; }
    int getDeviceId() const { return device_; }
    AccessType getAccessType() const { return access_type_; }

    // Checkers
    bool isAllocated() const { return ptr_ != nullptr && size_ > 0; }
    bool isNull() const { return ptr_ == nullptr; }
    
    // Setters
    void setDevice(int device) { device_ = device; }
    void setAccessType(AccessType access) { access_type_ = access; }
    void setLocation(Location loc) { location_ = loc; }
    
    // Accessors
    void* operator->() const { return ptr_; }
    void* operator*() const { return ptr_; }
    
    // Copy operations
    void copyFrom(const void* src, size_t bytes);
    void copyTo(void* dst, size_t bytes);
    void copyToDevice(const void* src, size_t bytes);
    void copyToHost(void* dst, size_t bytes);
    
    // Host pointer access
    float* asFloats();
    const float* asFloats() const;
    double* asDoubles();
    const double* asDoubles() const;
    
    // Span-like access
    float* getFloatSpan();
    const float* getFloatSpan() const;
    double* getDoubleSpan();
    const double* getDoubleSpan() const;

    // Synchronization
    void synchronize();
    void waitForEvent(cudaEvent_t event);

    // Reset
    void reset();
    void free();
    
    // Conversion
    operator void*() const { return ptr_; }
    operator bool() const { return isAllocated(); }

private:
    void* ptr_;
    size_t size_;
    cudaPointerAttribute_t attributes_;
    cudaMemoryKind_t memory_kind_;
    AllocationType type_;
    Location location_;
    int device_;
    AccessType access_type_;
    
    GpuMemory();
    void initializeAttributes();
};

/**
 * @brief RAII wrapper for CUDA event
 */
class CudaEvent {
public:
    CudaEvent() : event_(nullptr) {}
    
    ~CudaEvent() {
        reset();
    }
    
    CudaEvent(const CudaEvent&) = delete;
    CudaEvent& operator=(const CudaEvent&) = delete;
    
    CudaEvent(CudaEvent&& other) noexcept : event_(other.event_) {
        other.event_ = nullptr;
    }
    
    CudaEvent& operator=(CudaEvent&& other) noexcept {
        if (this != &other) {
            reset();
            event_ = other.event_;
            other.event_ = nullptr;
        }
        return *this;
    }
    
    bool create(cudaStream_t stream = 0, bool blocking = false);
    bool create(cudaStream_t stream, cudaEventDisableTiming disableTiming, bool blocking);
    
    void record(cudaStream_t stream);
    
    bool isBlocking() const { return is_blocking_; }
    bool isBlockingTiming() const { return is_blocking_timing_; }
    
    void synchronize();
    void reset();
    void destroy();
    
    bool isCurrent() const;
    void synchronizeStream(cudaStream_t stream);
    cudaEvent_t event() const { return event_; }
    
private:
    cudaEvent_t event_;
    bool is_blocking_;
    bool is_blocking_timing_;
};

/**
 * @brief RAII wrapper for CUDA stream
 */
class CudaStream {
public:
    CudaStream() : stream_(nullptr) {}
    
    ~CudaStream() {
        destroy();
    }
    
    CudaStream(const CudaStream&) = delete;
    CudaStream& operator=(const CudaStream&) = delete;
    
    CudaStream(CudaStream&& other) noexcept : stream_(other.stream_) {
        other.stream_ = nullptr;
    }
    
    CudaStream& operator=(CudaStream&& other) noexcept {
        if (this != &other) {
            destroy();
            stream_ = other.stream_;
            other.stream_ = nullptr;
        }
        return *this;
    }
    
    bool create();
    bool create(cudaStreamPriority_t priority);
    
    void synchronize();
    void destroy();
    cudaStream_t get() const { return stream_; }
    bool isAllocated() const { return stream_ != nullptr; }
    
private:
    cudaStream_t stream_;
};

} // namespace GPU
} // namespace CoreNN
