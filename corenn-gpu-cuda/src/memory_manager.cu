/**
 * @file memory_manager.cu
 * @brief CUDA Memory Manager Implementation
 * 
 * Implements safe memory allocation, deallocation, and memory pool management.
 */

#include "memory_manager.cuh"
#include "memory_pool.cuh"
#include <cuda_runtime.h>
#include <device_launch_parameters.h>
#include <iostream>
#include <sstream>

namespace CoreNN {
namespace GPU {

// Helper function to check CUDA errors
inline cudaError_t checkCudaError(cudaError_t result, const char* operation) {
    if (result != cudaSuccess) {
        std::ostringstream oss;
        oss << "CUDA Error in " << operation << ": " << cudaGetErrorString(result);
        throw MemoryError(oss.str());
    }
    return result;
}

// Memory allocation helper
inline cudaError_t allocateMemory(void** ptr, size_t bytes, cudaMemoryKind_t kind, int* device = nullptr) {
    if (kind == CU_MEMORY_KIND_DEVICE) {
        return checkCudaError(cudaMalloc(ptr, bytes), "cudaMalloc");
    } else {
        return checkCudaError(cudaMallocManaged(ptr, bytes), "cudaMallocManaged");
    }
}

// Memory deallocation helper
inline cudaError_t freeMemory(void* ptr) {
    if (ptr != nullptr) {
        cudaError_t err = cudaFree(ptr);
        if (err != cudaSuccess) {
            throw MemoryError(std::string("cudaFree failed: ") + cudaGetErrorString(err));
        }
    }
    return cudaSuccess;
}

// Host memory allocation
inline cudaError_t allocateHostMemory(void** ptr, size_t bytes, bool pinned = false) {
    if (pinned) {
        cudaError_t err = cudaHostAlloc(ptr, bytes, cudaHostAllocPortable | cudaHostAllocMapped);
        if (err != cudaSuccess) {
            throw MemoryError(std::string("cudaHostAlloc failed: ") + cudaGetErrorString(err));
        }
    } else {
        cudaError_t err = cudaHostAlloc(ptr, bytes, cudaHostAllocDefault);
        if (err != cudaSuccess) {
            throw MemoryError(std::string("cudaHostAlloc failed: ") + cudaGetErrorString(err));
        }
    }
    return cudaSuccess;
}

// Host memory free
inline cudaError_t freeHostMemory(void* ptr) {
    if (ptr != nullptr) {
        cudaError_t err = cudaHostFree(ptr);
        if (err != cudaSuccess) {
            throw MemoryError(std::string("cudaHostFree failed: ") + cudaGetErrorString(err));
        }
    }
    return cudaSuccess;
}

// Allocate device memory
GpuMemory GpuMemory::allocate(size_t bytes, AllocationType type, const Options& options) {
    GpuMemory mem;
    
    void* ptr = nullptr;
    
    try {
        if (type == AllocationType::Unified || options.useUnifiedMemory) {
            // Allocate unified memory
            allocateMemory(&ptr, bytes, CU_MEMORY_KIND_DEVICE);
            mem.type_ = AllocationType::Unified;
            mem.location_ = Location::Unified;
            mem.memory_kind_ = CU_MEMORY_KIND_DEVICE;
        } else if (type == AllocationType::Pinned || options.usePinnedMemory) {
            // Allocate pinned host memory
            allocateHostMemory(&ptr, bytes, true);
            mem.type_ = AllocationType::Pinned;
            mem.location_ = Location::Host;
            mem.memory_kind_ = CU_MEMORY_KIND_HOST;
        } else {
            // Allocate device memory
            allocateMemory(&ptr, bytes, CU_MEMORY_KIND_DEVICE);
            mem.type_ = AllocationType::Device;
            mem.location_ = Location::Device;
            mem.memory_kind_ = CU_MEMORY_KIND_DEVICE;
        }
        
        mem.ptr_ = ptr;
        mem.size_ = bytes;
        mem.initializeAttributes();
        
    } catch (const MemoryError& e) {
        if (!options.allowAllocationFailure) {
            throw;
        }
        return GpuMemory(); // Return empty memory
    }
    
    return mem;
}

// Allocate pinned host memory
GpuMemory GpuMemory::allocatePinned(size_t bytes) {
    return allocate(bytes, AllocationType::Pinned);
}

// Allocate device memory from existing CPU data
GpuMemory GpuMemory::allocateFromData(const float* data, size_t bytes, AllocationType type) {
    GpuMemory mem = allocate(bytes, type);
    
    if (data != nullptr && mem.ptr_ != nullptr) {
        cudaMemcpy(mem.ptr_, data, bytes, cudaMemcpyHostToDevice);
    }
    
    return mem;
}

GpuMemory GpuMemory::allocateFromData(const double* data, size_t bytes, AllocationType type) {
    GpuMemory mem = allocate(bytes, type);
    
    if (data != nullptr && mem.ptr_ != nullptr) {
        cudaMemcpy(mem.ptr_, data, bytes, cudaMemcpyHostToDevice);
    }
    
    return mem;
}

// Allocate unified memory
GpuMemory GpuMemory::allocateUnified(size_t bytes) {
    return allocate(bytes, AllocationType::Unified);
}

// Allocate memory with specific access type
GpuMemory GpuMemory::allocate(size_t bytes, AccessType access) {
    GpuMemory mem;
    
    if (access == AccessType::Read) {
        void* ptr;
        checkCudaError(cudaMalloc(&ptr, bytes), "cudaMalloc");
        mem.ptr_ = ptr;
        mem.size_ = bytes;
        mem.type_ = AllocationType::Device;
        mem.location_ = Location::Device;
        mem.access_type_ = AccessType::Read;
        mem.initializeAttributes();
    } else if (access == AccessType::Write) {
        void* ptr;
        checkCudaError(cudaMalloc(&ptr, bytes), "cudaMalloc");
        mem.ptr_ = ptr;
        mem.size_ = bytes;
        mem.type_ = AllocationType::Device;
        mem.location_ = Location::Device;
        mem.access_type_ = AccessType::Write;
        mem.initializeAttributes();
    } else {
        return allocate(bytes, AllocationType::Device);
    }
    
    return mem;
}

// Initialize pointer attributes
void GpuMemory::initializeAttributes() {
    checkCudaError(cudaPointerGetAttributes(&attributes_, ptr_), "cudaPointerGetAttributes");
}

// Copy from source
void GpuMemory::copyFrom(const void* src, size_t bytes) {
    if (src == nullptr || ptr_ == nullptr || bytes == 0) {
        return;
    }
    
    cudaError_t err = cudaMemcpy(ptr_, src, bytes, cudaMemcpyHostToDevice);
    if (err != cudaSuccess) {
        throw MemoryError(std::string("cudaMemcpy failed: ") + cudaGetErrorString(err));
    }
}

// Copy to destination
void GpuMemory::copyTo(void* dst, size_t bytes) {
    if (dst == nullptr || ptr_ == nullptr || bytes == 0) {
        return;
    }
    
    cudaError_t err = cudaMemcpy(dst, ptr_, bytes, cudaMemcpyDeviceToHost);
    if (err != cudaSuccess) {
        throw MemoryError(std::string("cudaMemcpy failed: ") + cudaGetErrorString(err));
    }
}

// Copy to device
void GpuMemory::copyToDevice(const void* src, size_t bytes) {
    if (src == nullptr || ptr_ == nullptr || bytes == 0) {
        return;
    }
    
    cudaError_t err = cudaMemcpy(ptr_, src, bytes, cudaMemcpyDeviceToDevice);
    if (err != cudaSuccess) {
        throw MemoryError(std::string("cudaMemcpy failed: ") + cudaGetErrorString(err));
    }
}

// Copy to host
void GpuMemory::copyToHost(void* dst, size_t bytes) {
    if (dst == nullptr || ptr_ == nullptr || bytes == 0) {
        return;
    }
    
    cudaError_t err = cudaMemcpy(dst, ptr_, bytes, cudaMemcpyDeviceToHost);
    if (err != cudaSuccess) {
        throw MemoryError(std::string("cudaMemcpy failed: ") + cudaGetErrorString(err));
    }
}

// Float accessors
float* GpuMemory::asFloats() {
    return reinterpret_cast<float*>(ptr_);
}

const float* GpuMemory::asFloats() const {
    return reinterpret_cast<const float*>(ptr_);
}

double* GpuMemory::asDoubles() {
    return reinterpret_cast<double*>(ptr_);
}

const double* GpuMemory::asDoubles() const {
    return reinterpret_cast<const double*>(ptr_);
}

// Span accessors
float* GpuMemory::getFloatSpan() {
    return asFloats();
}

const float* GpuMemory::getFloatSpan() const {
    return asFloats();
}

double* GpuMemory::getDoubleSpan() {
    return asDoubles();
}

const double* GpuMemory::getDoubleSpan() const {
    return asDoubles();
}

// Synchronize
void GpuMemory::synchronize() {
    checkCudaError(cudaDeviceSynchronize(), "cudaDeviceSynchronize");
}

void GpuMemory::waitForEvent(cudaEvent_t event) {
    if (event != nullptr) {
        checkCudaError(cudaEventSynchronize(event), "cudaEventSynchronize");
    }
}

// Reset
void GpuMemory::reset() {
    if (ptr_ != nullptr) {
        cudaError_t err = cudaFree(ptr_);
        if (err != cudaSuccess && err != cudaErrorInvalidDevicePointer) {
            std::cerr << "Warning: Failed to free memory: " << cudaGetErrorString(err) << std::endl;
        }
        ptr_ = nullptr;
    }
    size_ = 0;
    attributes_ = cudaPointerAttribute_t{};
    memory_kind_ = CU_MEMORY_KIND_HOST;
}

void GpuMemory::free() {
    reset();
}

// CudaEvent implementation
bool CudaEvent::create(cudaStream_t stream, bool blocking) {
    reset();
    
    cudaError_t err = cudaEventCreateWithFlags(&event_, 
                                                blocking ? cudaEventDefault : cudaEventBlockingSync);
    if (err != cudaSuccess) {
        return false;
    }
    
    is_blocking_ = blocking;
    is_blocking_timing_ = blocking;
    return true;
}

bool CudaEvent::create(cudaStream_t stream, cudaEventDisableTiming disableTiming, bool blocking) {
    reset();
    
    cudaError_t err = cudaEventCreateWithFlags(&event_, 
                                                blocking ? cudaEventDefault : (disableTiming ? cudaEventDisableTiming : cudaEventBlockingSync));
    if (err != cudaSuccess) {
        return false;
    }
    
    is_blocking_ = blocking;
    is_blocking_timing_ = !disableTiming;
    return true;
}

void CudaEvent::record(cudaStream_t stream) {
    if (event_ != nullptr && stream != nullptr) {
        checkCudaError(cudaEventRecord(event_, stream), "cudaEventRecord");
    }
}

void CudaEvent::synchronize() {
    if (event_ != nullptr) {
        checkCudaError(cudaEventSynchronize(event_), "cudaEventSynchronize");
    }
}

void CudaEvent::reset() {
    if (event_ != nullptr) {
        cudaEventDestroy(event_);
        event_ = nullptr;
    }
    is_blocking_ = false;
    is_blocking_timing_ = false;
}

void CudaEvent::destroy() {
    reset();
}

bool CudaEvent::isCurrent() const {
    if (event_ == nullptr) return false;
    
    cudaError_t err = cudaEventQuery(event_);
    return err == cudaSuccess;
}

void CudaEvent::synchronizeStream(cudaStream_t stream) {
    if (event_ != nullptr && stream != nullptr) {
        checkCudaError(cudaEventSynchronizeStream(event_, stream), "cudaEventSynchronizeStream");
    }
}

// CudaStream implementation
bool CudaStream::create() {
    reset();
    
    cudaError_t err = cudaStreamCreate(&stream_);
    if (err != cudaSuccess) {
        return false;
    }
    
    return true;
}

bool CudaStream::create(cudaStreamPriority_t priority) {
    reset();
    
    cudaError_t err = cudaStreamCreateWithPriority(&stream_, priority);
    if (err != cudaSuccess) {
        return false;
    }
    
    return true;
}

void CudaStream::synchronize() {
    if (stream_ != nullptr) {
        checkCudaError(cudaStreamSynchronize(stream_), "cudaStreamSynchronize");
    }
}

void CudaStream::destroy() {
    if (stream_ != nullptr) {
        cudaStreamDestroy(stream_);
        stream_ = nullptr;
    }
}

} // namespace GPU
} // namespace CoreNN
