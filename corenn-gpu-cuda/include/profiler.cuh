/**
 * @file profiler.cuh
 * @brief CUDA Profiler Header
 * 
 * Provides comprehensive profiling and benchmarking capabilities for CUDA kernels.
 */

#pragma once

#include "memory_manager.cuh"
#include "device_manager.cuh"
#include <cuda_runtime.h>
#include <vector>
#include <string>
#include <map>
#include <mutex>
#include <atomic>

namespace CoreNN {
namespace GPU {

/**
 * @brief Kernel performance metrics
 */
struct KernelMetrics {
    std::string kernelName;
    std::string kernelFile;
    std::string kernelLine;
    
    double startTime;
    double endTime;
    double executionTime;
    
    double gpuTimeMs;
    double cpuTimeMs;
    double cudaLaunchTime;
    double memoryTransferTime;
    
    size_t bytesProcessed;
    size_t opsCount;
    double throughputGBs;
    double opsPerSecond;
    
    int gridSize;
    int blockSize;
    int totalThreads;
    
    int smCount;
    int activeSm;
    int registersPerThread;
    int sharedMemoryPerBlock;
    int warpCount;
    
    float occupancy;
    float occupancyFactor;
    
    std::string error;
    bool success;
    
    KernelMetrics() : startTime(0), endTime(0), executionTime(0),
                      gpuTimeMs(0), cpuTimeMs(0), cudaLaunchTime(0),
                      memoryTransferTime(0), bytesProcessed(0),
                      opsCount(0), throughputGBs(0), opsPerSecond(0),
                      gridSize(0), blockSize(0), totalThreads(0),
                      smCount(0), activeSm(0), registersPerThread(0),
                      sharedMemoryPerBlock(0), warpCount(0),
                      occupancy(0), occupancyFactor(0), success(false) {}
};

/**
 * @brief Event timing metrics
 */
struct EventMetrics {
    cudaEvent_t event;
    cudaStream_t stream;
    double startTime;
    double endTime;
    double elapsedTime;
    bool recorded;
    
    EventMetrics() : event(nullptr), stream(0), startTime(0), 
                     endTime(0), elapsedTime(0), recorded(false) {}
};

/**
 * @brief Profiling mode
 */
enum class ProfileMode {
    Off,
    EventsOnly,
    Profiling,
    Logging,
    All
};

/**
 * @brief Profiling statistics
 */
struct ProfilingStats {
    size_t totalKernels;
    size_t totalLaunches;
    size_t totalEvents;
    size_t totalErrors;
    
    double totalExecutionTime;
    double totalGpuTime;
    double totalCpuTime;
    double totalTime;
    
    double averageKernelTime;
    double averageLaunchTime;
    double averageTransferTime;
    
    size_t totalBytesTransferred;
    double totalThroughputGBs;
    
    std::map<std::string, size_t> kernelCount;
    std::map<std::string, double> kernelTime;
    
    ProfilingStats() : totalKernels(0), totalLaunches(0), totalEvents(0),
                       totalErrors(0), totalExecutionTime(0), totalGpuTime(0),
                       totalCpuTime(0), totalTime(0), averageKernelTime(0),
                       averageLaunchTime(0), averageTransferTime(0),
                       totalBytesTransferred(0), totalThroughputGBs(0) {}
};

/**
 * @brief CUDA profiler class
 */
class Profiler {
public:
    static Profiler& getInstance() {
        static Profiler instance;
        return instance;
    }
    
    Profiler(const Profiler&) = delete;
    Profiler& operator=(const Profiler&) = delete;
    
    // Configuration
    void setMode(ProfileMode mode);
    ProfileMode getMode() const;
    
    void setPrecision(float precision);
    float getPrecision() const;
    
    // Initialization
    bool initialize();
    void shutdown();
    
    // Kernel profiling
    bool startKernel(const std::string& kernelName);
    void endKernel(const std::string& kernelName);
    void logKernel(const std::string& kernelName, const KernelMetrics& metrics);
    
    // Event profiling
    bool createEvent(cudaStream_t stream = 0);
    void recordEvent(cudaStream_t stream);
    void synchronizeEvent();
    void getEventMetrics(EventMetrics& metrics);
    
    // Memory profiling
    void startMemoryTransfer(size_t bytes);
    void endMemoryTransfer(size_t bytes);
    void logMemoryTransfer(size_t bytes);
    
    // Stream profiling
    bool createStream();
    void synchronizeStream();
    cudaStream_t getCurrentStream() const;
    
    // Statistics
    ProfilingStats getStats() const;
    void printStats();
    
    // Report generation
    void generateReport(const std::string& filename);
    void generateJsonReport(const std::string& filename);
    void generateHtmlReport(const std::string& filename);
    
    // Query
    size_t getKernelCount(const std::string& kernelName) const;
    double getKernelTime(const std::string& kernelName) const;
    
    // Memory info
    void getMemoryUsage(size_t* total, size_t* used, size_t* free);
    void getMemoryUsagePerProcess(size_t* host, size_t* device);
    
    // Synchronization
    void synchronize();
    void synchronizeStream(cudaStream_t stream);
    
    // Utilities
    void reset();
    void clearKernelStats();
    void clearEventStats();
    
    // Performance counters
    struct PerformanceCounters {
        uint64_t clocks;
        uint64_t insts;
        uint64_t occupied;
        uint64_t globalMemoryRead;
        uint64_t globalMemoryWrite;
        uint64_t l2Read;
        uint64_t l2Write;
        uint64_t textureRead;
        uint64_t textureWrite;
        uint64_t cacheRead;
        uint64_t cacheWrite;
        uint64_t interconnectRead;
        uint64_t interconnectWrite;
        uint64_t tensorCoreRead;
        uint64_t tensorCoreWrite;
        uint64_t cooperativeRead;
        uint64_t cooperativeWrite;
        uint64_t asyncCopyRead;
        uint64_t asyncCopyWrite;
        uint64_t occupancy;
    } getPerformanceCounters();

private:
    Profiler();
    ~Profiler();
    
    ProfileMode mode_;
    float precision_;
    std::mutex mutex_;
    
    std::map<std::string, KernelMetrics> kernel_metrics_;
    std::map<std::string, size_t> kernel_launch_count_;
    std::atomic<size_t> total_launches_;
    std::atomic<double> total_time_;
    std::atomic<size_t> total_bytes_;
    
    cudaEvent_t start_event_;
    cudaEvent_t end_event_;
    cudaStream_t stream_;
    
    std::vector<EventMetrics> events_;
    size_t next_event_id_;
    
    // Performance counters
    PerformanceCounters perf_counters_;
};

/**
 * @brief Kernel timer
 */
class KernelTimer {
public:
    KernelTimer() : timer_(nullptr), stream_(0) {}
    
    ~KernelTimer() {
        destroy();
    }
    
    KernelTimer(const KernelTimer&) = delete;
    KernelTimer& operator=(const KernelTimer&) = delete;
    
    KernelTimer(KernelTimer&& other) noexcept = default;
    KernelTimer& operator=(KernelTimer&& other) noexcept = default;
    
    bool start(const std::string& name, cudaStream_t stream = 0);
    void stop(const std::string& name);
    void stop(const std::string& name, bool record);
    
    double getElapsed() const { return elapsed_; }
    double getElapsedMs() const { return elapsed_ms_; }
    double getElapsedUs() const { return elapsed_us_; }
    
    void synchronize();
    void destroy();
    
private:
    cudaEvent_t timer_;
    cudaStream_t stream_;
    std::string name_;
    double elapsed_;
    double elapsed_ms_;
    double elapsed_us_;
    bool started_;
};

/**
 * @brief Benchmark runner
 */
class Benchmark {
public:
    Benchmark();
    ~Benchmark();
    
    // Configuration
    void setIterations(int iterations);
    void setWarmupIterations(int iterations);
    void setMinDurationMs(double minDuration);
    
    int getIterations() const { return iterations_; }
    int getWarmupIterations() const { return warmup_iterations_; }
    double getMinDurationMs() const { return min_duration_ms_; }
    
    // Run benchmark
    bool run(const std::string& name, double (*fn)(void*), void* data = nullptr);
    
    // Get results
    struct BenchmarkResult {
        std::string name;
        int iterations;
        double totalTimeMs;
        double totalTimeUs;
        double averageTimeMs;
        double averageTimeUs;
        double minTimeMs;
        double maxTimeMs;
        double throughputGBs;
        std::vector<double> timesMs;
        std::vector<double> timesUs;
        bool success;
        std::string error;
    };
    
    BenchmarkResult getResult() const;
    const std::vector<BenchmarkResult>& getResults() const;
    
    // Report
    void printResults();
    void generateReport(const std::string& filename);
    
private:
    int iterations_;
    int warmup_iterations_;
    double min_duration_ms_;
    
    std::vector<BenchmarkResult> results_;
    std::string last_result_name_;
    BenchmarkResult last_result_;
    
    void warmup();
};

} // namespace GPU
} // namespace CoreNN
