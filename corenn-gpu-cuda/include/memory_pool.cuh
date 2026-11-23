/**
 * @file memory_pool.cuh
 * @brief CUDA Memory Pool Header
 * 
 * Implements memory pool for efficient allocation and deallocation.
 */

#pragma once

#include "memory_manager.cuh"
#include <cuda_runtime.h>
#include <cub/cub.cuh>
#include <memory>
#include <vector>
#include <mutex>
#include <atomic>

namespace CoreNN {
namespace GPU {

/**
 * @brief Memory pool configuration
 */
struct PoolConfig {
    size_t blockSize;      // Pool block size in bytes
    size_t maxBlocks;      // Maximum number of blocks
    size_t alignment;      // Memory alignment
    
    PoolConfig() : blockSize(256 * 1024), maxBlocks(1024), alignment(256) {}
};

/**
 * @brief Memory pool for efficient GPU memory allocation
 * 
 * Provides fast allocation/deallocation with minimal fragmentation.
 * Uses lock-free techniques for multi-threaded safety.
 */
class MemoryPool {
public:
    /**
     * @brief Pool status
     */
    struct Status {
        size_t totalCapacity;
        size_t allocatedCapacity;
        size_t freeCapacity;
        size_t numAllocations;
        size_t numFrees;
        double utilization;
        bool isFull;
        bool isExhausted;
    };

    /**
     * @brief Pool statistics
     */
    struct Statistics {
        size_t totalAllocations;
        size_t totalFrees;
        size_t peakAllocations;
        size_t currentAllocations;
        double averageAllocTime;
        double averageFreeTime;
    };

    /**
     * @brief Memory allocation result
     */
    struct Allocation {
        void* pointer;
        size_t size;
        size_t alignment;
        cudaPointerAttribute_t attributes;
        
        Allocation() : pointer(nullptr), size(0), alignment(0) {}
    };

    MemoryPool(const PoolConfig& config = PoolConfig());
    ~MemoryPool();

    // Disable copy
    MemoryPool(const MemoryPool&) = delete;
    MemoryPool& operator=(const MemoryPool&) = delete;

    // Enable move
    MemoryPool(MemoryPool&& other) noexcept = default;
    MemoryPool& operator=(MemoryPool&& other) noexcept = default;

    // Configuration
    void setConfig(const PoolConfig& config);
    PoolConfig getConfig() const;

    // Allocation
    Allocation allocate(size_t size, size_t alignment = 0);
    Allocation allocate(size_t size, size_t alignment, cudaStream_t stream);
    
    // Batch allocation
    std::vector<Allocation> allocateBatch(std::vector<size_t> sizes, size_t alignment = 0);

    // Deallocation
    void deallocate(const Allocation& alloc);
    void deallocate(void* ptr);
    void freeAll();

    // Status and statistics
    Status getStatus();
    Statistics getStatistics();

    // Memory info
    void* getBaseAddress() const { return base_; }
    size_t getCapacity() const { return capacity_; }
    size_t getFreeCapacity() const;
    
    // Synchronization
    void synchronize();

private:
    PoolConfig config_;
    void* base_;
    size_t capacity_;
    std::atomic<size_t> allocated_count_;
    std::atomic<size_t> allocation_count_;
    std::atomic<size_t> free_count_;
    std::atomic<size_t> peak_allocations_;
    std::mutex allocation_mutex_;
    
    // Statistics
    std::atomic<size_t> total_allocations_;
    std::atomic<size_t> total_frees_;
    double total_alloc_time_;
    double total_free_time_;
    size_t current_allocations_;
    
    // Internal helpers
    void* allocateInternal(size_t size, size_t alignment, cudaStream_t stream);
    void freeInternal(void* ptr, cudaStream_t stream);
    void initPool();
    void cleanupPool();
};

/**
 * @brief Thread-local memory pool
 * 
 * Provides per-thread memory pools for better parallel performance.
 */
class ThreadLocalMemoryPool {
public:
    static ThreadLocalMemoryPool& getInstance();
    
    MemoryPool& getPool();
    void setPool(MemoryPool& pool);
    MemoryPool* getPoolPtr() { return pool_ptr_; }
    
private:
    ThreadLocalMemoryPool();
    ~ThreadLocalMemoryPool();
    
    std::thread_local MemoryPool* pool_ptr_;
    static std::vector<MemoryPool> pools_;
    static std::mutex pools_mutex_;
};

} // namespace GPU
} // namespace CoreNN
