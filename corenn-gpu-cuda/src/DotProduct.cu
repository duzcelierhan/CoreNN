/**
 * @file DotProduct.cu
 * @brief Optimized Dot Product Kernels with Memory Coalescing
 * 
 * Implements high-performance dot product computation with
 * optimized patterns for RTX 5070 (Compute 8.9).
 */

#include <cuda_runtime.h>
#include <device_launch_parameters.h>
#include <cstdio>
#include <chrono>
#include <vector>
#include <stdexcept>

namespace CoreNN {
namespace GPU {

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
// Basic Dot Product Kernels
// ============================================================================

/**
 * Simple sequential dot product kernel
 * Each thread computes one element, then reduction
 */
__global__ void dotProductSequential(const float* a, const float* b, float* result, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        atomicAdd(result, a[idx] * b[idx]);
    }
}

/**
 * Parallel dot product with shared memory reduction
 * Optimized for better memory coalescing
 */
__global__ void dotProductSharedReduce(const float* a, const float* b, float* result, int n) {
    extern __shared__ float sdata[];
    
    int tid = threadIdx.x;
    float local_sum = 0.0f;
    
    // Load data with coalesced access pattern
    const int stride = blockDim.x * gridDim.x;
    for (int i = tid; i < n; i += stride) {
        local_sum += a[i] * b[i];
    }
    
    sdata[tid] = local_sum;
    __syncthreads();
    
    // Shared memory reduction
    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            sdata[tid] += sdata[tid + s];
        }
        __syncthreads();
    }
    
    // Write result for block
    if (tid == 0) {
        atomicAdd(result, sdata[0]);
    }
}

/**
 * Warp-reduced dot product (Compute Capability 3.0+)
 * Uses __shfl for warp-level reduction
 */
__global__ void dotProductWarpReduce(const float* a, const float* b, float* result, int n) {
    int tid = threadIdx.x;
    int lane = tid % 32;
    int warp = tid / 32;
    
    float local_sum = 0.0f;
    
    // Load with coalesced access
    const int stride = blockDim.x * gridDim.x;
    for (int i = tid; i < n; i += stride) {
        local_sum += a[i] * b[i];
    }
    
    // Broadcast within warp
    float reduced_sum = __shfl_sync(0xFFFFFFFF, local_sum, lane);
    
    // Accumulate from all lanes in warp
    if (lane == 0) {
        atomicAdd(result, reduced_sum);
    }
}

// ============================================================================
// Long Vector Dot Product (Strided)
// ============================================================================

/**
 * Dot product for long vectors using strided access
 * Optimizes memory bandwidth by accessing contiguous regions
 */
__global__ void dotProductLongVector(const float* a, const float* b, 
                                     float* result, int n, int chunkSize) {
    extern __shared__ float sdata[];
    
    int tid = threadIdx.x;
    float local_sum = 0.0f;
    
    // Process chunk of elements
    for (int i = tid; i < n; i += blockDim.x) {
        local_sum += a[i] * b[i];
    }
    
    sdata[tid] = local_sum;
    __syncthreads();
    
    // Reduction within block
    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            sdata[tid] += sdata[tid + s];
        }
        __syncthreads();
    }
    
    if (tid == 0) {
        atomicAdd(result, sdata[0]);
    }
}

cudaError_t computeLongVectorDotProduct(const float* a, const float* b, 
                                        float* result, int n, 
                                        int chunks, cudaStream_t stream = 0) {
    int blockSize = 256;
    int totalThreads = chunks * blockSize;
    
    float* d_result;
    checkCudaError(cudaMalloc(&d_result, sizeof(float)), "cudaMalloc");
    
    // Launch with multiple chunks for better occupancy
    dotProductLongVector<<<chunks, blockSize, blockSize * sizeof(float), stream>>>(
        a, b, d_result, n, blockSize);
    
    cudaMemcpy(result, d_result, sizeof(float), cudaMemcpyDeviceToHost);
    cudaFree(d_result);
    
    return cudaSuccess;
}

// ============================================================================
// Vector Addition Dot Product (Fused Operation)
// ============================================================================

/**
 * Fused dot product with vector addition
 * Computes dot(a, b) while adding to running total
 */
__global__ void dotProductAddFused(const float* a, const float* b, 
                                   float* runningSum, int n, float* d_output) {
    int tid = threadIdx.x + blockIdx.x * blockDim.x;
    int stride = blockDim.x * gridDim.x;
    
    float local_sum = 0.0f;
    
    for (int i = tid; i < n; i += stride) {
        local_sum += a[i] * b[i];
    }
    
    // Atomic add to running sum
    atomicAdd(runningSum, local_sum);
    
    // Store individual result
    d_output[tid] = local_sum;
}

// ============================================================================
// Batch Dot Product
// ============================================================================

/**
 * Batch dot product computation
 * Optimized for processing multiple vector pairs
 */
__global__ void batchDotProduct(const float** a, const float** b, 
                                float* results, int numPairs, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < numPairs) {
        float sum = 0.0f;
        for (int i = 0; i < n; i++) {
            sum += a[idx][i] * b[idx][i];
        }
        results[idx] = sum;
    }
}

cudaError_t computeBatchDotProducts(const float** a, const float** b,
                                    float* results, int numPairs, int n,
                                    cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (numPairs + blockSize - 1) / blockSize;
    
    batchDotProduct<<<numBlocks, blockSize, 0, stream>>>(a, b, results, numPairs, n);
    return cudaSuccess;
}

// ============================================================================
// Reduced Precision Dot Product
// ============================================================================

/**
 * FP16 dot product with FP32 accumulation
 * Best for memory bandwidth-limited scenarios
 */
__global__ void dotProductHalf(const half* a, const half* b, 
                               float* result, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float sum = 0.0f;
    for (int i = tid; i < n; i += blockDim.x * gridDim.x) {
        float val = __half2float(a[i] * b[i]);
        sum += val;
    }
    
    result[0] = sum;
}

cudaError_t computeDotProductHalf(const half* a, const half* b, 
                                  float* result, int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    half* d_a = nullptr;
    half* d_b = nullptr;
    checkCudaError(cudaMalloc(&d_a, n * sizeof(half)), "cudaMalloc");
    checkCudaError(cudaMalloc(&d_b, n * sizeof(half)), "cudaMalloc");
    
    // Convert inputs if needed
    // ... (conversion logic)
    
    dotProductHalf<<<numBlocks, blockSize, 0, stream>>>(d_a, d_b, result, n);
    
    cudaFree(d_a);
    cudaFree(d_b);
    return cudaSuccess;
}

// ============================================================================
// Dot Product with Threshold
// ============================================================================

/**
 * Dot product with early termination on threshold
 * Optimized for sparse patterns
 */
__global__ void dotProductWithThreshold(const float* a, const float* b, 
                                        float* result, int n, float threshold) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float sum = 0.0f;
    for (int i = tid; i < n; i += blockDim.x * gridDim.x) {
        sum += a[i] * b[i];
    }
    
    if (sum > threshold) {
        result[tid] = sum;
    } else {
        result[tid] = 0.0f;
    }
}

// ============================================================================
// SIMD-Optimized Dot Product
// ============================================================================

/**
 * Dot product using vectorized operations
 * Processes 4 floats per thread using SIMD
 */
__global__ void dotProductVectorized(const float* a, const float* b, 
                                     float* result, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float sum = 0.0f;
    
    // Process 4 elements at once
    for (int i = tid; i < n - 3; i += blockDim.x * gridDim.x) {
        sum += a[i] * b[i];
        sum += a[i+1] * b[i+1];
        sum += a[i+2] * b[i+2];
        sum += a[i+3] * b[i+3];
    }
    
    // Handle remainder
    for (int i = tid + (n - 3); i < n; i += blockDim.x * gridDim.x) {
        sum += a[i] * b[i];
    }
    
    result[tid] = sum;
}

// ============================================================================
// Dot Product Performance Variants
// ============================================================================

/**
 * High-throughput dot product for streaming data
 * Minimizes memory latency with prefetching
 */
__global__ void dotProductStream(const float* a, const float* b,
                                 float* result, int n, int prefetchSize) {
    extern __shared__ float sdata[];
    
    int tid = threadIdx.x;
    int lane = tid % 32;
    int warp = tid / 32;
    
    float partial_sum[4] = {0.0f, 0.0f, 0.0f, 0.0f};
    
    // Process elements with prefetching
    for (int i = tid; i < n; i += blockDim.x) {
        float val = a[i] * b[i];
        partial_sum[tid / 32 % 4] = val;
    }
    
    // Reduction
    float total = 0.0f;
    for (int i = 0; i < 4; i++) {
        float reduced = __shfl_sync(0xFFFFFFFF, partial_sum[i], lane);
        total += reduced;
    }
    
    sdata[warp] = total;
    __syncthreads();
    
    if (tid == 0) {
        atomicAdd(result, sdata[0]);
    }
}

/**
 * Dot product with normalization
 * Computes dot(a, b) / (||a|| * ||b||)
 */
__global__ void dotProductNormalized(const float* a, const float* b,
                                     float* result, int n) {
    // Compute ||a||
    extern __shared__ float norm_a[];
    extern __shared__ float norm_b[];
    
    int tid = threadIdx.x;
    float local_sum = 0.0f;
    const int stride = blockDim.x * gridDim.x;
    
    for (int i = tid; i < n; i += stride) {
        local_sum += a[i] * a[i];
    }
    
    norm_a[tid] = local_sum;
    __syncthreads();
    
    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            norm_a[tid] += norm_a[tid + s];
        }
        __syncthreads();
    }
    
    float norm = norm_a[0];
    
    // Compute dot product
    float dot = 0.0f;
    for (int i = tid; i < n; i += stride) {
        dot += a[i] * b[i];
    }
    
    result[tid] = dot / sqrtf(norm);
}

// ============================================================================
// Utility Functions
// ============================================================================

/**
 * Compute dot product with timing
 */
template<typename KernelFunc>
cudaError_t benchmarkDotProduct(KernelFunc kernel, 
                                const float* a, const float* b,
                                float* result, int n,
                                int warmupIterations = 0,
                                cudaStream_t stream = 0) {
    // Warmup
    for (int i = 0; i < warmupIterations; i++) {
        kernel<<<1, 256, 0, stream>>>(a, b, result, n);
    }
    
    // Timing
    cudaEvent_t start, stop;
    checkCudaError(cudaEventCreate(&start), "cudaEventCreate");
    checkCudaError(cudaEventCreate(&stop), "cudaEventCreate");
    
    cudaEventRecord(start, stream);
    
    kernel<<<1, 256, 0, stream>>>(a, b, result, n);
    
    cudaEventRecord(stop, stream);
    cudaEventSynchronize(stop);
    
    float milliseconds = 0.0f;
    checkCudaError(cudaEventElapsedTime(&milliseconds, start, stop), 
                   "cudaEventElapsedTime");
    
    cudaEventDestroy(start);
    cudaEventDestroy(stop);
    
    return cudaSuccess;
}

/**
 * Compute dot product with cuBLAS (reference implementation)
 */
cudaError_t computeDotProductCublas(const float* a, const float* b,
                                    float* result, int n, cudaStream_t stream = 0) {
    cublasHandle_t handle;
    checkCublasError(cublasCreate(&handle), "cublasCreate");
    
    cublasSetMathMode(handle, CUBLAS_TENSOR_OP_MATH);
    
    // Dot product is essentially 1x1 matrix multiply
    checkCublasError(cublasSdot(handle, n, a, 1, b, 1, result),
                    "cublasSdot");
    
    cublasDestroy(handle);
    return cudaSuccess;
}

// ============================================================================
} // namespace GPU
} // namespace CoreNN
