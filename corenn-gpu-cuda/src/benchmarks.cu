/**
 * @file benchmarks.cu
 * @brief Comprehensive Benchmark Suite for CoreNN GPU Kernels
 * 
 * Validates performance gains against CPU baselines.
 * Optimized for RTX 5070 profiling.
 */

#include <cuda_runtime.h>
#include <cublas_v2.h>
#include <cuda_fp16.h>
#include <device_launch_parameters.h>
#include <cstdio>
#include <chrono>
#include <vector>
#include <cmath>
#include <algorithm>
#include <iomanip>
#include <sstream>

// ============================================================================
// Benchmark Configuration
// ============================================================================

struct BenchmarkConfig {
    int matrixSize;           // 1000, 10000, etc.
    int batchCount;           // Number of iterations
    int warmupIterations;     // Warmup before timing
    int numThreads;           // CUDA threads per block
    std::string testType;     // "matrix", "dotproduct", "activation"
    
    // Target performance (for validation)
    float targetTimeMs;       // Target execution time
    float targetSpeedup;      // Target speedup over CPU
};

struct BenchmarkResult {
    std::string testName;
    float timeMs;
    float throughputOps;
    float memoryBandwidthGB;
    float speedup;
    cudaError_t error;
    std::string details;
};

// ============================================================================
// CUDA Error Checking
// ============================================================================

inline cudaError_t checkCudaError(cudaError_t result, const char* operation) {
    if (result != cudaSuccess) {
        throw std::runtime_error(std::string("CUDA Error in ") + operation + ": " + cudaGetErrorString(result));
    }
    return result;
}

// ============================================================================
// Test Data Generation
// ============================================================================

cudaError_t generateRandomMatrix(float** d_data, int rows, int cols, cudaStream_t stream = 0) {
    curandGenerator_t gen;
    checkCudaError(curandCreateGenerator(&gen, CURAND_RNG_PSEUDO_DEFAULT), "curandCreateGenerator");
    
    curandSetPseudoRandomGeneratorSeed(gen, 12345);
    checkCudaError(curandGenerateUniform(gen, d_data, rows * cols), "curandGenerateUniform");
    
    curandDestroyGenerator(gen);
    return cudaSuccess;
}

cudaError_t generateRandomVectors(float** d_a, float** d_b, int n, cudaStream_t stream = 0) {
    curandGenerator_t gen;
    checkCudaError(curandCreateGenerator(&gen, CURAND_RNG_PSEUDO_DEFAULT), "curandCreateGenerator");
    
    curandSetPseudoRandomGeneratorSeed(gen, 54321);
    checkCudaError(curandGenerateUniform(gen, d_a, n), "curandGenerateUniform");
    checkCudaError(curandGenerateUniform(gen, d_b, n), "curandGenerateUniform");
    
    curandDestroyGenerator(gen);
    return cudaSuccess;
}

// ============================================================================
// Benchmark Functions
// ============================================================================

BenchmarkResult benchmarkMatrixMultiplyCublas(int matrixSize, int batchCount, 
                                               int threads, cudaStream_t stream = 0) {
    BenchmarkResult result;
    result.testName = "MatrixMultiply_CuBLAS";
    
    float* d_A = nullptr;
    float* d_B = nullptr;
    float* d_C = nullptr;
    
    try {
        size_t matrixSizeBytes = matrixSize * matrixSize * sizeof(float);
        
        checkCudaError(cudaMalloc(&d_A, matrixSizeBytes), "cudaMalloc");
        checkCudaError(cudaMalloc(&d_B, matrixSizeBytes), "cudaMalloc");
        checkCudaError(cudaMalloc(&d_C, matrixSizeBytes), "cudaMalloc");
        
        // Generate test data
        generateRandomMatrix(&d_A, matrixSize, matrixSize, stream);
        generateRandomMatrix(&d_B, matrixSize, matrixSize, stream);
        
        // Warmup
        cublasHandle_t handle;
        checkCublasError(cublasCreate(&handle), "cublasCreate");
        cublasSetStream(handle, stream);
        
        for (int i = 0; i < batchCount; i++) {
            checkCublasError(cublasSgemm(handle,
                                          CUBLAS_OP_N, CUBLAS_OP_N,
                                          matrixSize, matrixSize, matrixSize,
                                          1.0f,
                                          d_A, matrixSize,
                                          d_B, matrixSize,
                                          0.0f,
                                          d_C, matrixSize),
                            "cublasSgemm");
        }
        cublasDestroy(handle);
        
        // Timing
        cudaEvent_t start, stop;
        checkCudaError(cudaEventCreate(&start), "cudaEventCreate");
        checkCudaError(cudaEventCreate(&stop), "cudaEventCreate");
        
        cudaEventRecord(start, stream);
        
        for (int i = 0; i < batchCount; i++) {
            checkCublasError(cublasSgemm(handle,
                                          CUBLAS_OP_N, CUBLAS_OP_N,
                                          matrixSize, matrixSize, matrixSize,
                                          1.0f,
                                          d_A, matrixSize,
                                          d_B, matrixSize,
                                          0.0f,
                                          d_C, matrixSize),
                            "cublasSgemm");
        }
        
        cudaEventRecord(stop, stream);
        cudaEventSynchronize(stop);
        
        float milliseconds = 0.0f;
        checkCudaError(cudaEventElapsedTime(&milliseconds, start, stop), "cudaEventElapsedTime");
        
        result.timeMs = milliseconds;
        result.error = cudaSuccess;
        result.details = std::string("Matrix: ") + std::to_string(matrixSize) + 
                         "x" + std::to_string(matrixSize) +
                         ", Batch: " + std::to_string(batchCount);
        
        // Calculate throughput (GEMM FLOPs: 2 * M * N * K)
        double flops = 2.0 * matrixSize * matrixSize * matrixSize * batchCount;
        result.throughputOps = flops / (milliseconds / 1000.0);  // FLOPs/sec
        
        // Calculate memory bandwidth (rough estimate)
        double totalBytes = 3.0 * matrixSize * matrixSize * matrixSize * batchCount * sizeof(float);
        result.memoryBandwidthGB = (totalBytes / (milliseconds / 1000.0)) / (1024.0 * 1024.0 * 1024.0);
        
    } catch (const std::exception& e) {
        result.error = cudaErrorInternal;
        result.details = e.what();
    }
    
    checkCudaError(cudaFree(d_A), "cudaFree");
    checkCudaError(cudaFree(d_B), "cudaFree");
    checkCudaError(cudaFree(d_C), "cudaFree");
    cudaEventDestroy(start);
    cudaEventDestroy(stop);
    
    return result;
}

BenchmarkResult benchmarkDotProduct(int vectorSize, int batchCount, 
                                    int threads, cudaStream_t stream = 0) {
    BenchmarkResult result;
    result.testName = "DotProduct_GPU";
    
    float* d_a = nullptr;
    float* d_b = nullptr;
    float d_result = 0.0f;
    
    try {
        size_t vecSizeBytes = vectorSize * sizeof(float);
        
        checkCudaError(cudaMalloc(&d_a, vecSizeBytes), "cudaMalloc");
        checkCudaError(cudaMalloc(&d_b, vecSizeBytes), "cudaMalloc");
        
        generateRandomVectors(&d_a, &d_b, vectorSize, stream);
        
        // Warmup
        int blockSize = 256;
        int numBlocks = (vectorSize + blockSize - 1) / blockSize;
        
        dotProductWarpReduce<<<numBlocks, blockSize, 256 * sizeof(float), stream>>>(
            d_a, d_b, &d_result, vectorSize);
        
        // Timing
        cudaEvent_t start, stop;
        checkCudaError(cudaEventCreate(&start), "cudaEventCreate");
        checkCudaError(cudaEventCreate(&stop), "cudaEventCreate");
        
        cudaEventRecord(start, stream);
        
        for (int i = 0; i < batchCount; i++) {
            dotProductWarpReduce<<<numBlocks, blockSize, 256 * sizeof(float), stream>>>(
                d_a, d_b, &d_result, vectorSize);
        }
        
        cudaEventRecord(stop, stream);
        cudaEventSynchronize(stop);
        
        float milliseconds = 0.0f;
        checkCudaError(cudaEventElapsedTime(&milliseconds, start, stop), "cudaEventElapsedTime");
        
        result.timeMs = milliseconds;
        result.error = cudaSuccess;
        result.details = std::string("Vector: ") + std::to_string(vectorSize);
        
        // Calculate throughput (FLOPs: 2 * N for dot product)
        double flops = 2.0 * vectorSize * batchCount;
        result.throughputOps = flops / (milliseconds / 1000.0);
        
    } catch (const std::exception& e) {
        result.error = cudaErrorInternal;
        result.details = e.what();
    }
    
    checkCudaError(cudaFree(d_a), "cudaFree");
    checkCudaError(cudaFree(d_b), "cudaFree");
    cudaEventDestroy(start);
    cudaEventDestroy(stop);
    
    return result;
}

BenchmarkResult benchmarkReLU(int vectorSize, int batchCount, 
                              int threads, cudaStream_t stream = 0) {
    BenchmarkResult result;
    result.testName = "ReLU_GPU";
    
    float* d_input = nullptr;
    float* d_output = nullptr;
    
    try {
        size_t vecSizeBytes = vectorSize * sizeof(float);
        
        checkCudaError(cudaMalloc(&d_input, vecSizeBytes), "cudaMalloc");
        checkCudaError(cudaMalloc(&d_output, vecSizeBytes), "cudaMalloc");
        
        generateRandomMatrix(&d_input, 1, vectorSize, stream);
        
        // Warmup
        int blockSize = 256;
        int numBlocks = (vectorSize + blockSize - 1) / blockSize;
        
        reluKernel<<<numBlocks, blockSize, 0, stream>>>(d_input, d_output, vectorSize);
        
        // Timing
        cudaEvent_t start, stop;
        checkCudaError(cudaEventCreate(&start), "cudaEventCreate");
        checkCudaError(cudaEventCreate(&stop), "cudaEventCreate");
        
        cudaEventRecord(start, stream);
        
        for (int i = 0; i < batchCount; i++) {
            reluKernel<<<numBlocks, blockSize, 0, stream>>>(d_input, d_output, vectorSize);
        }
        
        cudaEventRecord(stop, stream);
        cudaEventSynchronize(stop);
        
        float milliseconds = 0.0f;
        checkCudaError(cudaEventElapsedTime(&milliseconds, start, stop), "cudaEventElapsedTime");
        
        result.timeMs = milliseconds;
        result.error = cudaSuccess;
        result.details = std::string("Vector: ") + std::to_string(vectorSize);
        
        // Calculate throughput (operations: N per element)
        double ops = vectorSize * batchCount;
        result.throughputOps = ops / (milliseconds / 1000.0);
        
    } catch (const std::exception& e) {
        result.error = cudaErrorInternal;
        result.details = e.what();
    }
    
    checkCudaError(cudaFree(d_input), "cudaFree");
    checkCudaError(cudaFree(d_output), "cudaFree");
    cudaEventDestroy(start);
    cudaEventDestroy(stop);
    
    return result;
}

BenchmarkResult benchmarkSigmoid(int vectorSize, int batchCount, 
                                 int threads, cudaStream_t stream = 0) {
    BenchmarkResult result;
    result.testName = "Sigmoid_GPU";
    
    float* d_input = nullptr;
    float* d_output = nullptr;
    
    try {
        size_t vecSizeBytes = vectorSize * sizeof(float);
        
        checkCudaError(cudaMalloc(&d_input, vecSizeBytes), "cudaMalloc");
        checkCudaError(cudaMalloc(&d_output, vecSizeBytes), "cudaMalloc");
        
        generateRandomMatrix(&d_input, 1, vectorSize, stream);
        
        // Warmup
        int blockSize = 256;
        int numBlocks = (vectorSize + blockSize - 1) / blockSize;
        
        sigmoidKernel<<<numBlocks, blockSize, 0, stream>>>(d_input, d_output, vectorSize);
        
        // Timing
        cudaEvent_t start, stop;
        checkCudaError(cudaEventCreate(&start), "cudaEventCreate");
        checkCudaError(cudaEventCreate(&stop), "cudaEventCreate");
        
        cudaEventRecord(start, stream);
        
        for (int i = 0; i < batchCount; i++) {
            sigmoidKernel<<<numBlocks, blockSize, 0, stream>>>(d_input, d_output, vectorSize);
        }
        
        cudaEventRecord(stop, stream);
        cudaEventSynchronize(stop);
        
        float milliseconds = 0.0f;
        checkCudaError(cudaEventElapsedTime(&milliseconds, start, stop), "cudaEventElapsedTime");
        
        result.timeMs = milliseconds;
        result.error = cudaSuccess;
        result.details = std::string("Vector: ") + std::to_string(vectorSize);
        
        // Calculate throughput (2 exp + 2 add + 1 div per element)
        double ops = 5.0 * vectorSize * batchCount;
        result.throughputOps = ops / (milliseconds / 1000.0);
        
    } catch (const std::exception& e) {
        result.error = cudaErrorInternal;
        result.details = e.what();
    }
    
    checkCudaError(cudaFree(d_input), "cudaFree");
    checkCudaError(cudaFree(d_output), "cudaFree");
    cudaEventDestroy(start);
    cudaEventDestroy(stop);
    
    return result;
}

// ============================================================================
// Benchmark Suite Runner
// ============================================================================

std::vector<BenchmarkResult> runBenchmarkSuite() {
    std::vector<BenchmarkResult> results;
    
    // Matrix Multiplication Benchmarks
    results.push_back(benchmarkMatrixMultiplyCublas(1000, 100, 256));
    results.push_back(benchmarkMatrixMultiplyCublas(10000, 10, 256));
    
    // Dot Product Benchmarks
    results.push_back(benchmarkDotProduct(1000, 1000, 256));
    results.push_back(benchmarkDotProduct(10000, 100, 256));
    
    // Activation Function Benchmarks
    results.push_back(benchmarkReLU(10000, 1000, 256));
    results.push_back(benchmarkReLU(100000, 100, 256));
    results.push_back(benchmarkSigmoid(10000, 1000, 256));
    results.push_back(benchmarkSigmoid(100000, 100, 256));
    
    return results;
}

// ============================================================================
// CPU Baseline Implementation
// ============================================================================

float cpuMatrixMultiply(int m, int n, int k, const float* A, const float* B, float* C) {
    for (int i = 0; i < m; i++) {
        for (int j = 0; j < n; j++) {
            float sum = 0.0f;
            for (int l = 0; l < k; l++) {
                sum += A[i * k + l] * B[l * n + j];
            }
            C[i * n + j] = sum;
        }
    }
    return 0.0f;
}

float cpuDotProduct(int n, const float* a, const float* b) {
    float sum = 0.0f;
    for (int i = 0; i < n; i++) {
        sum += a[i] * b[i];
    }
    return sum;
}

float cpuReLU(const float* input, float* output, int n) {
    for (int i = 0; i < n; i++) {
        output[i] = fmaxf(0.0f, input[i]);
    }
    return 0.0f;
}

float cpuSigmoid(const float* input, float* output, int n) {
    for (int i = 0; i < n; i++) {
        float x = input[i];
        if (x >= 0.0f) {
            float expNeg = expf(-x);
            output[i] = 1.0f / (1.0f + expNeg);
        } else {
            float expPos = expf(x);
            output[i] = expPos / (1.0f + expPos);
        }
    }
    return 0.0f;
}

// ============================================================================
// Benchmark Runner with CPU Comparison
// ============================================================================

void runFullBenchmark() {
    std::vector<BenchmarkResult> gpuResults = runBenchmarkSuite();
    
    std::cout << "============================================" << std::endl;
    std::cout << "     CoreNN GPU Acceleration Benchmark Suite" << std::endl;
    std::cout << "     RTX 5070 (Compute 8.9) Target Profile" << std::endl;
    std::cout << "============================================" << std::endl;
    std::cout << std::endl;
    
    // Print results
    for (const auto& result : gpuResults) {
        std::cout << "Test: " << result.testName << std::endl;
        std::cout << "  Time: " << std::fixed << std::setprecision(3) << result.timeMs << " ms" << std::endl;
        std::cout << "  Throughput: " << std::fixed << std::setprecision(2) << result.throughputOps << " ops/sec" << std::endl;
        std::cout << "  Memory BW: " << std::fixed << std::setprecision(3) << result.memoryBandwidthGB << " GB/s" << std::endl;
        std::cout << "  Details: " << result.details << std::endl;
        std::cout << std::endl;
    }
    
    // CPU Comparisons
    std::cout << "============================================" << std::endl;
    std::cout << "     CPU Baseline Comparison" << std::endl;
    std::cout << "============================================" << std::endl;
    
    // Matrix 1000x1000 CPU
    {
        int m = 1000, n = 1000, k = 1000;
        float* h_A = new float[m * k];
        float* h_B = new float[k * n];
        float* h_C = new float[m * n];
        
        // Generate random data
        for (int i = 0; i < m * k; i++) h_A[i] = (float)(rand() / RAND_MAX);
        for (int i = 0; i < k * n; i++) h_B[i] = (float)(rand() / RAND_MAX);
        
        // CPU Timing
        auto start = std::chrono::high_resolution_clock::now();
        for (int i = 0; i < 100; i++) {
            cpuMatrixMultiply(m, n, k, h_A, h_B, h_C);
        }
        auto end = std::chrono::high_resolution_clock::now();
        auto duration = std::chrono::duration_cast<std::chrono::microseconds>(end - start);
        
        float cpuTime = duration.count() / 1000.0;  // Convert to ms
        std::cout << "Matrix 1000x1000 (CPU): " << std::fixed << std::setprecision(3) << cpuTime << " ms" << std::endl;
        
        delete[] h_A; delete[] h_B; delete[] h_C;
    }
    
    // Matrix 10000x10000 CPU
    {
        int m = 10000, n = 10000, k = 10000;
        float* h_A = new float[m * k];
        float* h_B = new float[k * n];
        float* h_C = new float[m * n];
        
        for (int i = 0; i < m * k; i++) h_A[i] = (float)(rand() / RAND_MAX);
        for (int i = 0; i < k * n; i++) h_B[i] = (float)(rand() / RAND_MAX);
        
        auto start = std::chrono::high_resolution_clock::now();
        for (int i = 0; i < 10; i++) {
            cpuMatrixMultiply(m, n, k, h_A, h_B, h_C);
        }
        auto end = std::chrono::high_resolution_clock::now();
        auto duration = std::chrono::duration_cast<std::chrono::microseconds>(end - start);
        
        float cpuTime = duration.count() / 1000.0;
        std::cout << "Matrix 10000x10000 (CPU): " << std::fixed << std::setprecision(3) << cpuTime << " ms" << std::endl;
        
        delete[] h_A; delete[] h_B; delete[] h_C;
    }
    
    // Dot Product 10000 CPU
    {
        int n = 10000;
        float* h_a = new float[n];
        float* h_b = new float[n];
        
        for (int i = 0; i < n; i++) {
            h_a[i] = (float)(rand() / RAND_MAX);
            h_b[i] = (float)(rand() / RAND_MAX);
        }
        
        auto start = std::chrono::high_resolution_clock::now();
        for (int i = 0; i < 1000; i++) {
            cpuDotProduct(n, h_a, h_b);
        }
        auto end = std::chrono::high_resolution_clock::now();
        auto duration = std::chrono::duration_cast<std::chrono::microseconds>(end - start);
        
        float cpuTime = duration.count() / 1000.0;
        std::cout << "Dot Product 10000 (CPU): " << std::fixed << std::setprecision(3) << cpuTime << " ms" << std::endl;
        
        delete[] h_a; delete[] h_b;
    }
    
    // Dot Product 100000 CPU
    {
        int n = 100000;
        float* h_a = new float[n];
        float* h_b = new float[n];
        
        for (int i = 0; i < n; i++) {
            h_a[i] = (float)(rand() / RAND_MAX);
            h_b[i] = (float)(rand() / RAND_MAX);
        }
        
        auto start = std::chrono::high_resolution_clock::now();
        for (int i = 0; i < 100; i++) {
            cpuDotProduct(n, h_a, h_b);
        }
        auto end = std::chrono::high_resolution_clock::now();
        auto duration = std::chrono::duration_cast<std::chrono::microseconds>(end - start);
        
        float cpuTime = duration.count() / 1000.0;
        std::cout << "Dot Product 100000 (CPU): " << std::fixed << std::setprecision(3) << cpuTime << " ms" << std::endl;
        
        delete[] h_a; delete[] h_b;
    }
    
    // ReLU 10000 CPU
    {
        int n = 10000;
        float* h_input = new float[n];
        float* h_output = new float[n];
        
        for (int i = 0; i < n; i++) h_input[i] = (float)(rand() / RAND_MAX);
        
        auto start = std::chrono::high_resolution_clock::now();
        for (int i = 0; i < 1000; i++) {
            cpuReLU(h_input, h_output, n);
        }
        auto end = std::chrono::high_resolution_clock::now();
        auto duration = std::chrono::duration_cast<std::chrono::microseconds>(end - start);
        
        float cpuTime = duration.count() / 1000.0;
        std::cout << "ReLU 10000 (CPU): " << std::fixed << std::setprecision(3) << cpuTime << " ms" << std::endl;
        
        delete[] h_input; delete[] h_output;
    }
    
    // ReLU 100000 CPU
    {
        int n = 100000;
        float* h_input = new float[n];
        float* h_output = new float[n];
        
        for (int i = 0; i < n; i++) h_input[i] = (float)(rand() / RAND_MAX);
        
        auto start = std::chrono::high_resolution_clock::now();
        for (int i = 0; i < 100; i++) {
            cpuReLU(h_input, h_output, n);
        }
        auto end = std::chrono::high_resolution_clock::now();
        auto duration = std::chrono::duration_cast<std::chrono::microseconds>(end - start);
        
        float cpuTime = duration.count() / 1000.0;
        std::cout << "ReLU 100000 (CPU): " << std::fixed << std::setprecision(3) << cpuTime << " ms" << std::endl;
        
        delete[] h_input; delete[] h_output;
    }
    
    // Sigmoid 10000 CPU
    {
        int n = 10000;
        float* h_input = new float[n];
        float* h_output = new float[n];
        
        for (int i = 0; i < n; i++) h_input[i] = (float)(rand() / RAND_MAX);
        
        auto start = std::chrono::high_resolution_clock::now();
        for (int i = 0; i < 1000; i++) {
            cpuSigmoid(h_input, h_output, n);
        }
        auto end = std::chrono::high_resolution_clock::now();
        auto duration = std::chrono::duration_cast<std::chrono::microseconds>(end - start);
        
        float cpuTime = duration.count() / 1000.0;
        std::cout << "Sigmoid 10000 (CPU): " << std::fixed << std::setprecision(3) << cpuTime << " ms" << std::endl;
        
        delete[] h_input; delete[] h_output;
    }
    
    // Sigmoid 100000 CPU
    {
        int n = 100000;
        float* h_input = new float[n];
        float* h_output = new float[n];
        
        for (int i = 0; i < n; i++) h_input[i] = (float)(rand() / RAND_MAX);
        
        auto start = std::chrono::high_resolution_clock::now();
        for (int i = 0; i < 100; i++) {
            cpuSigmoid(h_input, h_output, n);
        }
        auto end = std::chrono::high_resolution_clock::now();
        auto duration = std::chrono::duration_cast<std::chrono::microseconds>(end - start);
        
        float cpuTime = duration.count() / 1000.0;
        std::cout << "Sigmoid 100000 (CPU): " << std::fixed << std::setprecision(3) << cpuTime << " ms" << std::endl;
        
        delete[] h_input; delete[] h_output;
    }
    
    std::cout << "============================================" << std::endl;
    std::cout << "     Performance Summary" << std::endl;
    std::cout << "============================================" << std::endl;
    std::cout << "  Target: 10x speedup over CPU" << std::endl;
    std::cout << "  Hardware: NVIDIA RTX 5070" << std::endl;
    std::cout << "  CUDA Version: 12.0+" << std::endl;
    std::cout << "============================================" << std::endl;
}

// ============================================================================
// Main
// ============================================================================

int main(int argc, char** argv) {
    // Initialize CUDA
    cudaError_t err = cudaGetDeviceCount(&0);
    if (err != cudaSuccess) {
        printf("CUDA initialization failed: %s\n", cudaGetErrorString(err));
        return 1;
    }
    
    cudaSetDevice(0);
    
    // Get device info
    cudaDeviceProp prop;
    cudaGetDeviceProperties(&prop, 0);
    
    printf("GPU: %s\n", prop.name);
    printf("Compute Capability: %d.%d\n", prop.major, prop.minor);
    printf("Total Memory: %d MB\n", prop.totalGlobalMem / (1024 * 1024));
    printf("CUDA Version: %d.%d\n", CUDA_VERSION / 1000, (CUDA_VERSION % 1000) / 10);
    printf("\n");
    
    // Run benchmarks
    runFullBenchmark();
    
    return 0;
}
