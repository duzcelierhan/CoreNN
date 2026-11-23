/**
 * @file memory_pool.cu
 * @brief CUDA Memory Pool Implementation
 * 
 * Implements memory pool for efficient allocation and deallocation.
 */

#include "memory_pool.cuh"
#include <cuda_runtime.h>
#include <cub/cub.cuh>
#include <mutex>
#include <atomic>
#include <vector>
#include <algorithm>
#include <chrono>

namespace CoreNN {
namespace GPU {

// Helper function to check CUDA errors
inline cudaError_t checkCudaError(cudaError_t result, const char* operation) {
    if (result != cudaSuccess) {
        throw MemoryError(std::string("CUDA Error in ") + operation + ": " + cudaGetErrorString(result));
    }
    return result;
}

// MemoryPool implementation
MemoryPool::MemoryPool(const PoolConfig& config)
    : config_(config), base_(nullptr), capacity_(0),
      allocated_count_(0), allocation_count_(0), free_count_(0), peak_allocations_(0),
      total_allocations_(0), total_frees_(0), total_alloc_time_(0.0), total_free_time_(0.0),
      current_allocations_(0) {
    
    initPool();
}

MemoryPool::~MemoryPool() {
    cleanupPool();
}

void MemoryPool::setConfig(const PoolConfig& config) {
    std::lock_guard<std::mutex> lock(allocation_mutex_);
    config_ = config;
    cleanupPool();
    initPool();
}

PoolConfig MemoryPool::getConfig() const {
    return config_;
}

void MemoryPool::initPool() {
    if (base_ != nullptr) {
        cleanupPool();
    }
    
    // Allocate pool memory with proper alignment
    cudaError_t err = cudaMalloc(&base_, config_.blockSize * config_.maxBlocks);
    if (err != cudaSuccess) {
        throw MemoryError(std::string("Failed to allocate pool: ") + cudaGetErrorString(err));
    }
    
    capacity_ = config_.blockSize * config_.maxBlocks;
    allocated_count_ = 0;
    allocation_count_ = 0;
    free_count_ = 0;
    peak_allocations_ = 0;
    total_allocations_ = 0;
    total_frees_ = 0;
    current_allocations_ = 0;
}

void MemoryPool::cleanupPool() {
    if (base_ != nullptr) {
        cudaFree(base_);
        base_ = nullptr;
    }
    capacity_ = 0;
}

void MemoryPool::synchronize() {
    cudaError_t err = cudaDeviceSynchronize();
    if (err != cudaSuccess) {
        throw MemoryError(std::string("Failed to synchronize: ") + cudaGetErrorString(err));
    }
}

size_t MemoryPool::getFreeCapacity() const {
    return capacity_ - (allocated_count_ * config_.blockSize);
}

MemoryPool::Allocation MemoryPool::allocate(size_t size, size_t alignment) {
    return allocate(size, alignment, 0);
}

MemoryPool::Allocation MemoryPool::allocate(size_t size, size_t alignment, cudaStream_t stream) {
    Allocation alloc;
    
    auto start = std::chrono::high_resolution_clock::now();
    
    {
        std::lock_guard<std::mutex> lock(allocation_mutex_);
        
        // Check if allocation is possible
        size_t requiredSize = alignment != 0 ? (size + alignment - 1) & ~(alignment - 1) : size;
        
        if (allocated_count_ * config_.blockSize + requiredSize > capacity_) {
            alloc.pointer = nullptr;
            alloc.size = 0;
            alloc.alignment = 0;
            return alloc;
        }
        
        // Allocate new block if needed
        if (free_count_ == 0) {
            void* newBlock;
            cudaError_t err = cudaMalloc(&newBlock, config_.blockSize);
            if (err != cudaSuccess) {
                alloc.pointer = nullptr;
                alloc.size = 0;
                alloc.alignment = 0;
                return alloc;
            }
            cudaError_t err2 = cudaMemcpy(base_ + (free_count_ * config_.blockSize), 
                                         newBlock, config_.blockSize, cudaMemcpyDefault);
            if (err2 != cudaSuccess) {
                cudaFree(newBlock);
                alloc.pointer = nullptr;
                alloc.size = 0;
                alloc.alignment = 0;
                return alloc;
            }
            free_count_++;
        }
        
        // Allocate from free block
        size_t offset = free_count_ * config_.blockSize;
        cudaError_t err = cudaMemAdvise(base_ + offset, config_.blockSize, 
                                       cudaMemAdviseSetAccessedBy, static_cast<int>(stream));
        if (err != cudaSuccess && err != cudaErrorInvalidValue) {
            // Non-fatal, continue
        }
        
        alloc.pointer = base_ + offset;
        alloc.size = config_.blockSize;
        alloc.alignment = alignment;
        
        // Initialize with zero
        cudaMemset(alloc.pointer, 0, config_.blockSize);
        
        allocated_count_++;
        allocation_count_++;
        allocation_count_.fetch_add(1, std::memory_order_relaxed);
        
        size_t current = allocation_count_.load(std::memory_order_relaxed);
        size_t peak = peak_allocations_.load(std::memory_order_relaxed);
        while (current > peak) {
            if (!peak_allocations_.compare_exchange_weak(peak, current)) {
                peak = peak_allocations_.load(std::memory_order_relaxed);
            }
        }
        
        free_count_--;
    }
    
    auto end = std::chrono::high_resolution_clock::now();
    total_alloc_time_ += std::chrono::duration<double>(end - start).count();
    total_allocations_++;
    
    alloc.attributes = cudaPointerAttribute_t{};
    cudaPointerGetAttributes(&alloc.attributes, alloc.pointer);
    
    return alloc;
}

std::vector<MemoryPool::Allocation> MemoryPool::allocateBatch(std::vector<size_t> sizes, size_t alignment) {
    std::vector<Allocation> allocations;
    allocations.reserve(sizes.size());
    
    for (size_t size : sizes) {
        allocations.push_back(allocate(size, alignment));
    }
    
    return allocations;
}

void MemoryPool::deallocate(const Allocation& alloc) {
    deallocate(alloc.pointer);
}

void MemoryPool::deallocate(void* ptr) {
    if (ptr == nullptr) {
        return;
    }
    
    auto start = std::chrono::high_resolution_clock::now();
    
    {
        std::lock_guard<std::mutex> lock(allocation_mutex_);
        
        // Find and mark block as free
        size_t offset = static_cast<size_t>(ptr - base_);
        if (offset % config_.blockSize == 0) {
            size_t index = offset / config_.blockSize;
            if (index < config_.maxBlocks) {
                cudaError_t err = cudaMemAdvise(base_ + offset, config_.blockSize, 
                                               cudaMemAdviseSetAccessedBy, 0);
                if (err != cudaSuccess && err != cudaErrorInvalidValue) {
                    // Non-fatal
                }
                
                free_count_++;
                allocation_count_--;
                current_allocations_--;
            }
        }
    }
    
    auto end = std::chrono::high_resolution_clock::now();
    total_free_time_ += std::chrono::duration<double>(end - start).count();
    total_frees_++;
}

void MemoryPool::freeAll() {
    std::lock_guard<std::mutex> lock(allocation_mutex_);
    allocated_count_ = 0;
    allocation_count_ = 0;
    free_count_ = 0;
}

MemoryPool::Status MemoryPool::getStatus() {
    Status status;
    status.totalCapacity = capacity_;
    status.allocatedCapacity = allocated_count_ * config_.blockSize;
    status.freeCapacity = getFreeCapacity();
    status.numAllocations = allocation_count_.load();
    status.numFrees = free_count_.load();
    status.utilization = (capacity_ > 0) ? 
                        (static_cast<double>(status.allocatedCapacity) / capacity_ * 100.0) : 0.0;
    status.isFull = (status.allocatedCapacity >= (capacity_ - config_.blockSize));
    status.isExhausted = (status.freeCapacity == 0);
    
    return status;
}

MemoryPool::Statistics MemoryPool::getStatistics() {
    Statistics stats;
    stats.totalAllocations = total_allocations_.load();
    stats.totalFrees = total_frees_.load();
    stats.peakAllocations = peak_allocations_.load();
    stats.currentAllocations = current_allocations_.load();
    stats.averageAllocTime = (total_allocations_.load() > 0) ? 
                            total_alloc_time_ / total_allocations_.load() : 0.0;
    stats.averageFreeTime = (total_frees_.load() > 0) ? 
                           total_free_time_ / total_frees_.load() : 0.0;
    
    return stats;
}

// ThreadLocalMemoryPool implementation
ThreadLocalMemoryPool::ThreadLocalMemoryPool() {
    pool_ptr_ = nullptr;
}

ThreadLocalMemoryPool::~ThreadLocalMemoryPool() {
}

std::vector<MemoryPool> ThreadLocalMemoryPool::pools_;
std::mutex ThreadLocalMemoryPool::pools_mutex_;

ThreadLocalMemoryPool& ThreadLocalMemoryPool::getInstance() {
    static ThreadLocalMemoryPool instance;
    return instance;
}

MemoryPool& ThreadLocalMemoryPool::getPool() {
    if (pool_ptr_ == nullptr) {
        std::lock_guard<std::mutex> lock(pools_mutex_);
        if (pool_ptr_ == nullptr) {
            pools_.push_back(MemoryPool());
            pool_ptr_ = &pools_.back();
        }
    }
    return *pool_ptr_;
}

void ThreadLocalMemoryPool::setPool(MemoryPool& pool) {
    pool_ptr_ = &pool;
}

MemoryPool* ThreadLocalMemoryPool::getPoolPtr() {
    return pool_ptr_;
}

} // namespace GPU
} // namespace CoreNN
