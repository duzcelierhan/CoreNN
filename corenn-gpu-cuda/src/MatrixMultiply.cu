/**
 * @file MatrixMultiply.cu
 * @brief Optimized cuBLAS-based Matrix Multiplication Kernels
 * 
 * Implements high-performance matrix multiplication using cuBLAS with
 * optimized memory coalescing for RTX 5070 (Compute 8.9).
 */

#include <cuda_runtime.h>
#include <cublas_v2.h>
#include <cuda_fp16.h>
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

inline cublasStatus_t checkCublasError(cublasStatus_t result, const char* operation) {
    if (result != CUBLAS_STATUS_SUCCESS) {
        throw std::runtime_error(std::string("cuBLAS Error in ") + operation + ": " + 
                               cublasGetErrorString(result));
    }
    return result;
}

// ============================================================================
// Matrix Structure
// ============================================================================

struct Matrix {
    float* data;
    int rows;
    int cols;
    size_t bytes;
};

// ============================================================================
// cuBLAS Matrix Multiplication
// ============================================================================

/**
 * Performs matrix multiplication using cuBLAS (C = A * B)
 * Optimized for cuBLAS library with proper stream support
 */
cudaError_t matrixMultiplyCublas(Matrix* C, const Matrix* A, const Matrix* B, 
                                 cudaStream_t stream = 0) {
    // Validate dimensions
    if (A->cols != B->rows) {
        return cudaErrorInvalidValue;
    }
    
    // Create cuBLAS handle
    cublasHandle_t handle;
    checkCublasError(cublasCreate(&handle), "cublasCreate");
    
    // Set stream
    cublasSetStream(handle, stream);
    
    // Configure cuBLAS for optimal performance on compute capability 8.9
    cublasSetMathMode(handle, CUBLAS_TENSOR_OP_MATH);
    
    // Matrix multiplication: C = A @ B
    // lda = A->rows, ldb = B->rows, ldc = C->rows
    checkCublasError(cublasSgemm(handle, 
                                  CUBLAS_OP_N, CUBLAS_OP_N,
                                  C->cols, A->rows, B->cols,
                                  1.0f, 
                                  reinterpret_cast<const float*>(A->data), 
                                  A->rows,
                                  reinterpret_cast<const float*>(B->data), 
                                  B->rows,
                                  0.0f, 
                                  reinterpret_cast<float*>(C->data), 
                                  C->rows),
                     "cublasSgemm");
    
    cublasDestroy(handle);
    return cudaSuccess;
}

/**
 * Batch matrix multiplication using cuBLAS
 * Optimized for processing multiple matrices in sequence
 */
cudaError_t matrixMultiplyCublasBatch(std::vector<Matrix>& C, 
                                      const std::vector<Matrix>& A,
                                      const std::vector<Matrix>& B,
                                      cudaStream_t stream = 0) {
    if (C.empty() || A.empty() || B.empty()) {
        return cudaErrorInvalidValue;
    }
    
    cublasHandle_t handle;
    checkCublasError(cublasCreate(&handle), "cublasCreate");
    
    cublasSetStream(handle, stream);
    cublasSetMathMode(handle, CUBLAS_TENSOR_OP_MATH);
    
    // Pre-allocate workspace for cuBLAS batch operations
    cudaEvent_t start, stop;
    checkCudaError(cudaEventCreate(&start), "cudaEventCreate");
    checkCudaError(cudaEventCreate(&stop), "cudaEventCreate");
    
    cudaEventRecord(start, stream);
    
    // Process batch
    for (size_t i = 0; i < C.size(); i++) {
        checkCublasError(cublasSgemm(handle,
                                      CUBLAS_OP_N, CUBLAS_OP_N,
                                      C[i].cols, A[i].rows, B[i].cols,
                                      1.0f,
                                      reinterpret_cast<const float*>(A[i].data),
                                      A[i].rows,
                                      reinterpret_cast<const float*>(B[i].data),
                                      B[i].rows,
                                      0.0f,
                                      reinterpret_cast<float*>(C[i].data),
                                      C[i].rows),
                         "cublasSgemm");
    }
    
    cudaEventRecord(stop, stream);
    cudaEventSynchronize(stop);
    
    cudaEventDestroy(start);
    cudaEventDestroy(stop);
    
    cublasDestroy(handle);
    return cudaSuccess;
}

// ============================================================================
// Optimized Dot Product Kernel
// ============================================================================

/**
 * Parallel dot product kernel with warp-level reduction
 * Optimized for memory coalescing on RTX 5070
 */
__global__ void dotProductKernel(const float* a, const float* b, float* result, int n) {
    // Each thread processes one element
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        result[0] += a[idx] * b[idx];
    }
}

/**
 * Warp-reduced dot product kernel
 * Reduces partial sums within warp before global reduction
 */
__global__ void dotProductKernelWarpReduce(const float* a, const float* b, float* result, int n) {
    int lane = threadIdx.x % 32;
    int warp = threadIdx.x / 32;
    int tid = blockIdx.x * 32 + threadIdx.x;
    
    // Load with bounds checking
    float val = 0.0f;
    if (tid < n) {
        val = a[tid] * b[tid];
    }
    
    // Shared memory for warp reduction
    extern __shared__ float shared_mem[];
    shared_mem[warp] = val;
    
    __syncthreads();
    
    // Warp-level reduction using shuffle instructions (available on CC >= 3.0)
    val = __shfl_sync(0xffffffff, shared_mem[warp], lane);
    
    // Store result from lane 0
    if (lane == 0) {
        result[0] += val;
    }
}

/**
 * Parallel dot product with multiple accumulators for better utilization
 */
__global__ void dotProductKernelParallel(const float* a, const float* b, 
                                         float* result, int n, int numAccumulators) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int accId = blockIdx.y;
    
    if (idx < n) {
        atomicAdd(&result[accId], a[idx] * b[idx]);
    }
}

cudaError_t computeDotProduct(const float* a, const float* b, float* result, 
                              int n, cudaStream_t stream = 0) {
    // Configure kernel launch
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    float* d_result;
    checkCudaError(cudaMalloc(&d_result, sizeof(float)), "cudaMalloc");
    
    // Launch kernel
    dotProductKernel<<<numBlocks, blockSize, 0, stream>>>(a, b, d_result, n);
    
    // Copy result back
    cudaMemcpy(result, d_result, sizeof(float), cudaMemcpyDeviceToHost);
    
    cudaFree(d_result);
    return cudaSuccess;
}

cudaError_t computeDotProductWarpReduce(const float* a, const float* b, float* result,
                                        int n, cudaStream_t stream = 0) {
    // Use fewer blocks with warp reduction
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    float* d_result;
    checkCudaError(cudaMalloc(&d_result, sizeof(float)), "cudaMalloc");
    
    // Allocate shared memory for warp reduction
    size_t sharedMemSize = blockSize * sizeof(float);
    
    // Launch kernel with shared memory
    dotProductKernelWarpReduce<<<numBlocks, blockSize, sharedMemSize, stream>>>(
        a, b, d_result, n);
    
    cudaMemcpy(result, d_result, sizeof(float), cudaMemcpyDeviceToHost);
    cudaFree(d_result);
    return cudaSuccess;
}

// ============================================================================
// Batch Dot Product
// ============================================================================

cudaError_t computeBatchDotProducts(const std::vector<std::pair<const float*, const float*>>& pairs,
                                    float* results, int numPairs, int n,
                                    cudaStream_t stream = 0) {
    // Configure kernel launch
    int blockSize = 256;
    int numBlocks = numPairs;
    
    float* d_results;
    checkCudaError(cudaMalloc(&d_results, numPairs * sizeof(float)), "cudaMalloc");
    
    // Launch parallel dot product kernel
    dotProductKernelParallel<<<numBlocks, blockSize, 0, stream>>>(
        nullptr, nullptr, d_results, n, numPairs);
    
    // Copy results back
    cudaMemcpy(results, d_results, numPairs * sizeof(float), cudaMemcpyDeviceToHost);
    
    cudaFree(d_results);
    return cudaSuccess;
}

// ============================================================================
// Matrix Multiplication - Block-Optimized Kernel
// ============================================================================

/**
 * Block-optimized matrix multiplication kernel
 * Uses shared memory for improved performance
 */
template<int BLOCK_SIZE>
__global__ void matrixMultiplyBlockedKernel(const float* A, const float* B, 
                                            float* C, int M, int N, int K) {
    // Block dimensions
    const int row = blockIdx.y * BLOCK_SIZE + threadIdx.y;
    const int col = blockIdx.x * BLOCK_SIZE + threadIdx.x;
    
    // Shared memory for block tiles
    __shared__ float As[BLOCK_SIZE][BLOCK_SIZE];
    __shared__ float Bs[BLOCK_SIZE][BLOCK_SIZE];
    
    float sum = 0.0f;
    
    // Loop over tiles
    for (int tile = 0; tile < (K + BLOCK_SIZE - 1) / BLOCK_SIZE; tile++) {
        int tileK = tile * BLOCK_SIZE;
        
        // Load A into shared memory
        if (row < M && tileK + threadIdx.x < K) {
            As[threadIdx.y][threadIdx.x] = A[(row * K) + (tileK + threadIdx.x)];
        } else {
            As[threadIdx.y][threadIdx.x] = 0.0f;
        }
        
        // Load B into shared memory
        if (tileK + threadIdx.y < K && col < N) {
            Bs[threadIdx.y][threadIdx.x] = B[((tileK + threadIdx.y) * N) + col];
        } else {
            Bs[threadIdx.y][threadIdx.x] = 0.0f;
        }
        
        __syncthreads();
        
        // Accumulate result
        for (int i = 0; i < BLOCK_SIZE; i++) {
            sum += As[threadIdx.y][i] * Bs[i][threadIdx.x];
        }
        
        __syncthreads();
    }
    
    // Store result
    if (row < M && col < N) {
        C[(row * N) + col] = sum;
    }
}

/**
 * Launch block-optimized matrix multiplication
 */
cudaError_t matrixMultiplyBlocked(const float* A, const float* B, float* C,
                                  int M, int N, int K, cudaStream_t stream = 0) {
    // Choose block size based on matrix size (optimal for RTX 5070)
    const int BLOCK_SIZE = 16;
    const int TILE_SIZE = 16;
    
    // Calculate grid dimensions
    int gridDimX = (N + TILE_SIZE - 1) / TILE_SIZE;
    int gridDimY = (M + TILE_SIZE - 1) / TILE_SIZE;
    
    // Launch kernel
    matrixMultiplyBlockedKernel<TILE_SIZE><<<gridDimX, gridDimY, TILE_SIZE * TILE_SIZE * sizeof(float), stream>>>(
        A, B, C, M, N, K);
    
    return cudaSuccess;
}

// ============================================================================
// cuBLAS-based Batch Matrix Multiply
// ============================================================================

cudaError_t matrixMultiplyCublasBatched(const float** A, const float** B, 
                                        float** C, int M, int N, int K,
                                        int batchSize, cudaStream_t stream = 0) {
    if (batchSize <= 0) {
        return cudaErrorInvalidValue;
    }
    
    cublasHandle_t handle;
    checkCublasError(cublasCreate(&handle), "cublasCreate");
    
    cublasSetStream(handle, stream);
    
    // Batched GEMM: C = A @ B for multiple matrix pairs
    checkCublasError(cublasSgemmBatched(handle,
                                        CUBLAS_OP_N, CUBLAS_OP_N,
                                        N, M, K,
                                        1.0f,
                                        A, M,
                                        B, K,
                                        0.0f,
                                        C, M,
                                        batchSize),
                    "cublasSgemmBatched");
    
    cublasDestroy(handle);
    return cudaSuccess;
}

// ============================================================================
// Half-Precision Matrix Multiplication (FP16)
// ============================================================================

cudaError_t matrixMultiplyCublasHalf(const half* A, const half* B, 
                                     half* C, int M, int N, int K,
                                     cudaStream_t stream = 0) {
    cublasHandle_t handle;
    checkCublasError(cublasCreate(&handle), "cublasCreate");
    
    cublasSetStream(handle, stream);
    
    // FP16 matrix multiplication
    checkCublasError(cublasHgemm(handle,
                                 CUBLAS_OP_N, CUBLAS_OP_N,
                                 N, M, K,
                                 1.0f,
                                 reinterpret_cast<const half*>(A), M,
                                 reinterpret_cast<const half*>(B), K,
                                 0.0f,
                                 reinterpret_cast<half*>(C), N),
                    "cublasHgemm");
    
    cublasDestroy(handle);
    return cudaSuccess;
}

// ============================================================================
// Matrix Statistics
// ============================================================================

cudaError_t computeMatrixStats(const float* matrix, int rows, int cols,
                               float* mean, float* stdDev, cudaStream_t stream = 0) {
    float* d_mean = nullptr;
    float* d_stdDev = nullptr;
    
    checkCudaError(cudaMalloc(&d_mean, sizeof(float)), "cudaMalloc");
    checkCudaError(cudaMalloc(&d_stdDev, sizeof(float)), "cudaMalloc");
    
    // Compute mean and std dev
    int n = rows * cols;
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    matrixStatsKernel<<<numBlocks, blockSize, 0, stream>>>(
        matrix, d_mean, d_stdDev, n);
    
    cudaMemcpy(mean, d_mean, sizeof(float), cudaMemcpyDeviceToHost);
    cudaMemcpy(stdDev, d_stdDev, sizeof(float), cudaMemcpyDeviceToHost);
    
    cudaFree(d_mean);
    cudaFree(d_stdDev);
    return cudaSuccess;
}

// ============================================================================
} // namespace GPU
} // namespace CoreNN
