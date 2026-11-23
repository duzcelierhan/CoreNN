/**
 * @file matrix_ops.cuh
 * @brief CUDA Matrix Operations Header
 * 
 * Provides high-performance GPU matrix operations including multiplication,
 * dot products, vector operations, and more.
 */

#pragma once

#include "memory_manager.cuh"
#include "device_manager.cuh"
#include <cuda_runtime.h>
#include <cub/cub.cuh>
#include <vector>
#include <cmath>
#include <algorithm>

namespace CoreNN {
namespace GPU {

/**
 * @brief Matrix dimensions structure
 */
struct MatrixDims {
    int rows;
    int cols;
    int elements;
    
    MatrixDims() : rows(0), cols(0), elements(0) {}
    MatrixDims(int r, int c) : rows(r), cols(c), elements(r * c) {}
};

/**
 * @brief Matrix operation result statistics
 */
struct MatrixOpStats {
    double executionTimeMs;
    double throughputGBs;
    double bandwidthUtilization;
    double fpops;
    double flopsPerFlop;
    std::vector<int> occupancy;
    std::string kernelName;
};

/**
 * @brief Matrix multiplication algorithm selection
 */
enum class MatrixAlgo {
    Standard,      // Standard row-column multiplication
    Blocked,      // Blocked/tiled multiplication
    Striped,      // Striped (row-major)
    WARP,         // Warp-level parallelism
    BLOCK,        // Block-level parallelism
};

/**
 * @brief Matrix multiplication options
 */
struct MatrixMultiplyOptions {
    MatrixAlgo algorithm = MatrixAlgo::Standard;
    int tileRows = 16;
    int tileCols = 16;
    bool useSharedMemory = true;
    bool useWarpShuffle = true;
    int blockSize = 256;
    bool async = false;
    cudaStream_t stream = 0;
    
    MatrixMultiplyOptions() = default;
};

/**
 * @brief Matrix operation result
 */
template<typename T>
struct MatrixResult {
    T* data;
    MatrixDims dims;
    MatrixOpStats stats;
    bool success;
    std::string error;
    
    MatrixResult() : data(nullptr), success(false) {}
    
    ~MatrixResult() {
        if (data != nullptr) {
            cudaFree(data);
        }
    }
    
    MatrixResult(MatrixResult&& other) noexcept 
        : data(other.data), dims(other.dims), stats(other.stats), 
          success(other.success), error(other.error) {
        other.data = nullptr;
        other.success = false;
    }
    
    MatrixResult& operator=(MatrixResult&& other) noexcept {
        if (this != &other) {
            if (data != nullptr) {
                cudaFree(data);
            }
            data = other.data;
            dims = other.dims;
            stats = other.stats;
            success = other.success;
            error = other.error;
            other.data = nullptr;
            other.success = false;
        }
        return *this;
    }
};

/**
 * @brief Matrix class for GPU-based matrix operations
 */
class GPUMatrix {
public:
    using FloatMatrix = GPUMatrix<float>;
    using DoubleMatrix = GPUMatrix<double>;
    
    GPUMatrix() : data_(nullptr), dims_(), stream_(nullptr) {}
    
    ~GPUMatrix() {
        free();
    }
    
    // Disable copy
    GPUMatrix(const GPUMatrix&) = delete;
    GPUMatrix& operator=(const GPUMatrix&) = delete;
    
    // Enable move
    GPUMatrix(GPUMatrix&& other) noexcept = default;
    GPUMatrix& operator=(GPUMatrix&& other) noexcept = default;
    
    /**
     * @brief Create matrix from CPU data
     * @param data CPU data pointer
     * @param rows Number of rows
     * @param cols Number of columns
     * @param stream CUDA stream
     * @return GPUMatrix
     */
    static FloatMatrix fromCpu(const float* data, int rows, int cols, cudaStream_t stream = 0);
    
    /**
     * @brief Create matrix from CPU data
     * @param data CPU data pointer
     * @param rows Number of rows
     * @param cols Number of columns
     * @param stream CUDA stream
     * @return GPUMatrix
     */
    static DoubleMatrix fromCpu(const double* data, int rows, int cols, cudaStream_t stream = 0);
    
    /**
     * @brief Create random matrix
     * @param rows Number of rows
     * @param cols Number of columns
     * @param stream CUDA stream
     * @return GPUMatrix
     */
    static FloatMatrix random(int rows, int cols, cudaStream_t stream = 0);
    
    /**
     * @brief Create identity matrix
     * @param size Matrix size
     * @param stream CUDA stream
     * @return GPUMatrix
     */
    static FloatMatrix identity(int size, cudaStream_t stream = 0);
    
    // Properties
    void* getData() const { return data_; }
    const float* getData() const { return reinterpret_cast<const float*>(data_); }
    const double* getData() const { return reinterpret_cast<const double*>(data_); }
    
    MatrixDims getDims() const { return dims_; }
    int getRows() const { return dims_.rows; }
    int getCols() const { return dims_.cols; }
    int getElements() const { return dims_.elements; }
    size_t getSizeInBytes() const { 
        return dims_.rows * dims_.cols * sizeof(float); 
    }
    
    cudaStream_t getStream() const { return stream_; }
    
    // Operations
    void free();
    
    // Element access
    float& at(int row, int col) {
        return reinterpret_cast<float*>(data_)[row * dims_.cols + col];
    }
    
    const float& at(int row, int col) const {
        return reinterpret_cast<const float*>(data_)[row * dims_.cols + col];
    }
    
    float& operator()(int row, int col) {
        return at(row, col);
    }
    
    const float& operator()(int row, int col) const {
        return at(row, col);
    }
    
    // Matrix operations
    static FloatMatrix add(const FloatMatrix& a, const FloatMatrix& b);
    static FloatMatrix subtract(const FloatMatrix& a, const FloatMatrix& b);
    static FloatMatrix multiply(const FloatMatrix& a, const FloatMatrix& b);
    static FloatMatrix transpose(const FloatMatrix& a);
    static FloatMatrix dot(const FloatMatrix& a, const FloatMatrix& b);
    static FloatMatrix scale(const FloatMatrix& a, float scale);
    
    // Vector operations
    static float dotProduct(const FloatMatrix& a, const FloatMatrix& b);
    static float norm(const FloatMatrix& a);
    static void normalize(FloatMatrix& a);
    
    // Utilities
    void synchronize();
    bool isAllocated() const { return data_ != nullptr; }
    
private:
    void* data_;
    MatrixDims dims_;
    cudaStream_t stream_;
};

/**
 * @brief Matrix multiplication kernel launch configuration
 */
void multiplyKernelLauncher(const float* A, const float* B, float* C,
                           int m, int n, int k,
                           const MatrixMultiplyOptions& options,
                           cudaStream_t stream);

/**
 * @brief Optimized blocked matrix multiplication
 */
template<int TILE_ROWS = 16, int TILE_COLS = 16>
__global__ void matrix_multiply_blocked_kernel(
    const float* __restrict__ A, 
    const float* __restrict__ B, 
    float* __restrict__ C,
    int m, int n, int k) {
    
    // Compute grid coordinates
    int row = blockIdx.y * TILE_ROWS + threadIdx.y;
    int col = blockIdx.x * TILE_COLS + threadIdx.x;
    
    // Bounds check
    if (row >= m || col >= n) return;
    
    // Initialize accumulator
    float sum = 0.0f;
    
    // Compute blocked matrix multiplication
    for (int tile = 0; tile < (k + TILE_ROWS - 1) / TILE_ROWS; tile++) {
        int tile_row = tile * TILE_ROWS;
        int tile_col = tile * TILE_COLS;
        
        // Shared memory for tile
        __shared__ float shared_A[TILE_ROWS][TILE_COLS];
        __shared__ float shared_B[TILE_ROWS][TILE_COLS];
        
        // Load data into shared memory
        int a_row = row - tile_row;
        int a_col = tile_col + threadIdx.x;
        int b_row = tile_row + threadIdx.y;
        int b_col = col - tile_col;
        
        if (a_row < TILE_ROWS && a_col < k) {
            shared_A[a_row][threadIdx.x] = A[(tile_row * k + a_col) + row * k + a_col];
        }
        
        if (b_row < k && b_col < TILE_COLS) {
            shared_B[threadIdx.y][b_col] = B[(b_row * k) + tile_col + threadIdx.x];
        }
        
        __syncthresh();
        
        // Compute dot product
        for (int tile_col_idx = 0; tile_col_idx < TILE_COLS; tile_col_idx++) {
            sum += shared_A[a_row][tile_col_idx] * shared_B[threadIdx.y][tile_col_idx];
        }
        
        __syncthresh();
    }
    
    // Store result
    C[row * n + col] = sum;
}

/**
 * @brief Optimized dot product kernel
 */
__global__ void dot_product_kernel(
    const float* __restrict__ A, 
    const float* __restrict__ B, 
    float* __restrict__ result,
    int len) {
    
    // Each thread processes multiple elements
    float sum = 0.0f;
    
    for (int i = blockIdx.x * blockDim.x + threadIdx.x; i < len; i += gridDim.x * blockDim.x) {
        sum += A[i] * B[i];
    }
    
    // Only reduce if this is the first thread
    if (threadIdx.x == 0 && blockIdx.x == 0) {
        result[0] = sum;
    }
}

/**
 * @brief Optimized matrix addition kernel
 */
__global__ void matrix_add_kernel(
    const float* __restrict__ A, 
    const float* __restrict__ B, 
    float* __restrict__ C,
    int n) {
    
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        C[idx] = A[idx] + B[idx];
    }
}

/**
 * @brief Optimized matrix subtraction kernel
 */
__global__ void matrix_sub_kernel(
    const float* __restrict__ A, 
    const float* __restrict__ B, 
    float* __restrict__ C,
    int n) {
    
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        C[idx] = A[idx] - B[idx];
    }
}

/**
 * @brief Optimized matrix transpose kernel
 */
__global__ void matrix_transpose_kernel(
    const float* __restrict__ A, 
    float* __restrict__ B,
    int rows, int cols) {
    
    int row = blockIdx.y * blockDim.y + threadIdx.y;
    int col = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (row < rows && col < cols) {
        B[col * rows + row] = A[row * cols + col];
    }
}

/**
 * @brief Optimized activation kernel (generic)
 */
template<typename Activation>
__global__ void activation_kernel(
    const float* __restrict__ input, 
    float* __restrict__ output,
    int n) {
    
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        output[idx] = Activation::apply(input[idx]);
    }
}

/**
 * @brief CUDA error checking macro
 */
#define CUDA_CHECK(call) \
    do { \
        cudaError_t err = call; \
        if (err != cudaSuccess) { \
            throw MatrixOpError(std::string("CUDA error: ") + cudaGetErrorString(err)); \
        } \
    } while(0)

/**
 * @brief Matrix operation error exception
 */
class MatrixOpError : public std::runtime_error {
public:
    explicit MatrixOpError(const std::string& message) : std::runtime_error(message) {}
};

} // namespace GPU
} // namespace CoreNN
