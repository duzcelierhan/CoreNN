/**
 * @file matrix_ops.cu
 * @brief CUDA Matrix Operations Implementation
 * 
 * Implements high-performance GPU matrix operations with optimized kernels.
 */

#include "matrix_ops.cuh"
#include "memory_manager.cuh"
#include <cuda_runtime.h>
#include <device_launch_parameters.h>
#include <vector>
#include <cmath>
#include <chrono>
#include <algorithm>

namespace CoreNN {
namespace GPU {

// Helper function to check CUDA errors
inline cudaError_t checkCudaError(cudaError_t result, const char* operation) {
    if (result != cudaSuccess) {
        throw MatrixOpError(std::string("CUDA Error in ") + operation + ": " + cudaGetErrorString(result));
    }
    return result;
}

// Matrix class implementation
GPUMatrix::FloatMatrix GPUMatrix::fromCpu(const float* data, int rows, int cols, cudaStream_t stream) {
    GPUMatrix::FloatMatrix mat;
    mat.stream_ = stream;
    
    size_t size = rows * cols * sizeof(float);
    
    // Allocate device memory
    cudaError_t err = cudaMalloc(&mat.data_, size);
    if (err != cudaSuccess) {
        throw MatrixOpError(std::string("Failed to allocate: ") + cudaGetErrorString(err));
    }
    
    // Copy data
    if (data != nullptr) {
        err = cudaMemcpy(mat.data_, data, size, cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            cudaFree(mat.data_);
            mat.data_ = nullptr;
            throw MatrixOpError(std::string("Failed to copy: ") + cudaGetErrorString(err));
        }
    }
    
    mat.dims_ = MatrixDims(rows, cols);
    return mat;
}

GPUMatrix::DoubleMatrix GPUMatrix::fromCpu(const double* data, int rows, int cols, cudaStream_t stream) {
    GPUMatrix::DoubleMatrix mat;
    mat.stream_ = stream;
    
    size_t size = rows * cols * sizeof(double);
    
    // Allocate device memory
    cudaError_t err = cudaMalloc(&mat.data_, size);
    if (err != cudaSuccess) {
        throw MatrixOpError(std::string("Failed to allocate: ") + cudaGetErrorString(err));
    }
    
    // Copy data
    if (data != nullptr) {
        err = cudaMemcpy(mat.data_, data, size, cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            cudaFree(mat.data_);
            mat.data_ = nullptr;
            throw MatrixOpError(std::string("Failed to copy: ") + cudaGetErrorString(err));
        }
    }
    
    mat.dims_ = MatrixDims(rows, cols);
    return mat;
}

GPUMatrix::FloatMatrix GPUMatrix::random(int rows, int cols, cudaStream_t stream) {
    GPUMatrix::FloatMatrix mat = fromCpu(nullptr, rows, cols, stream);
    
    // Generate random values using curand
    curandGenerator_t gen;
    curandCreateGenerator(&gen, CURAND_RNG_PSEUDO_DEFAULT);
    curandSetPseudoRandomGeneratorSeed(gen, 12345);
    
    float* d_data = reinterpret_cast<float*>(mat.data_);
    curandGenerateUniform(gen, d_data, rows * cols);
    
    curandDestroyGenerator(gen);
    
    return mat;
}

GPUMatrix::FloatMatrix GPUMatrix::identity(int size, cudaStream_t stream) {
    GPUMatrix::FloatMatrix mat = fromCpu(nullptr, size, size, stream);
    
    float* d_data = reinterpret_cast<float*>(mat.data_);
    
    // Initialize with zeros
    cudaMemset(d_data, 0, size * size * sizeof(float));
    
    // Set diagonal to 1.0
    for (int i = 0; i < size; i++) {
        d_data[i * size + i] = 1.0f;
    }
    
    return mat;
}

void GPUMatrix::free() {
    if (data_ != nullptr) {
        cudaFree(data_);
        data_ = nullptr;
    }
}

void GPUMatrix::synchronize() {
    if (stream_ != 0) {
        cudaStreamSynchronize(stream_);
    } else {
        cudaDeviceSynchronize();
    }
}

// Matrix operations
GPUMatrix::FloatMatrix GPUMatrix::add(const FloatMatrix& a, const FloatMatrix& b) {
    if (a.getRows() != b.getRows() || a.getCols() != b.getCols()) {
        throw MatrixOpError("Matrix dimensions must match for addition");
    }
    
    GPUMatrix::FloatMatrix result = a;
    int n = a.getElements();
    
    // Configure kernel launch
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    matrix_add_kernel<<<numBlocks, blockSize, 0, a.stream_>>>(
        reinterpret_cast<const float*>(a.data_),
        reinterpret_cast<const float*>(b.data_),
        reinterpret_cast<float*>(result.data_),
        n
    );
    
    return result;
}

GPUMatrix::FloatMatrix GPUMatrix::subtract(const FloatMatrix& a, const FloatMatrix& b) {
    if (a.getRows() != b.getRows() || a.getCols() != b.getCols()) {
        throw MatrixOpError("Matrix dimensions must match for subtraction");
    }
    
    GPUMatrix::FloatMatrix result = a;
    int n = a.getElements();
    
    // Configure kernel launch
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    matrix_sub_kernel<<<numBlocks, blockSize, 0, a.stream_>>>(
        reinterpret_cast<const float*>(a.data_),
        reinterpret_cast<const float*>(b.data_),
        reinterpret_cast<float*>(result.data_),
        n
    );
    
    return result;
}

GPUMatrix::FloatMatrix GPUMatrix::multiply(const FloatMatrix& a, const FloatMatrix& b) {
    int m = a.getRows();
    int k = a.getCols();
    int n = b.getCols();
    
    if (a.getCols() != b.getRows()) {
        throw MatrixOpError("Matrix dimensions incompatible for multiplication");
    }
    
    GPUMatrix::FloatMatrix result(m, n);
    
    // Configure kernel launch
    int blockSize = 256;
    int numBlocks = ((m * n) + blockSize - 1) / blockSize;
    
    matrix_multiply_blocked_kernel<float, 16, 16><<<numBlocks, blockSize, 0, a.stream_>>>(
        reinterpret_cast<const float*>(a.data_),
        reinterpret_cast<const float*>(b.data_),
        reinterpret_cast<float*>(result.data_),
        m, n, k
    );
    
    return result;
}

GPUMatrix::FloatMatrix GPUMatrix::transpose(const FloatMatrix& a) {
    GPUMatrix::FloatMatrix result(a.getCols(), a.getRows());
    int rows = a.getRows();
    int cols = a.getCols();
    
    // Configure kernel launch
    int blockSizeX = 16;
    int blockSizeY = 16;
    int numBlocksX = (cols + blockSizeX - 1) / blockSizeX;
    int numBlocksY = (rows + blockSizeY - 1) / blockSizeY;
    
    matrix_transpose_kernel<<<numBlocksX, blockSizeX, 0, a.stream_>>>(
        reinterpret_cast<const float*>(a.data_),
        reinterpret_cast<float*>(result.data_),
        rows, cols
    );
    
    return result;
}

GPUMatrix::FloatMatrix GPUMatrix::dot(const FloatMatrix& a, const FloatMatrix& b) {
    if (a.getCols() != b.getRows()) {
        throw MatrixOpError("Matrix dimensions incompatible for dot product");
    }
    
    GPUMatrix::FloatMatrix result(1, 1);
    int k = a.getCols();
    
    // Configure kernel launch
    int blockSize = 256;
    int numBlocks = 1;
    
    dot_product_kernel<<<numBlocks, blockSize, 0, a.stream_>>>(
        reinterpret_cast<const float*>(a.data_),
        reinterpret_cast<const float*>(b.data_),
        reinterpret_cast<float*>(result.data_),
        k
    );
    
    return result;
}

GPUMatrix::FloatMatrix GPUMatrix::scale(const FloatMatrix& a, float scale) {
    GPUMatrix::FloatMatrix result = a;
    int n = a.getElements();
    
    // Configure kernel launch
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    // Scale operation
    for (int i = 0; i < n; i++) {
        reinterpret_cast<float*>(result.data_)[i] *= scale;
    }
    
    return result;
}

// Vector operations
float GPUMatrix::dotProduct(const FloatMatrix& a, const FloatMatrix& b) {
    if (a.getCols() != b.getRows()) {
        throw MatrixOpError("Vector lengths must match for dot product");
    }
    
    int k = a.getCols();
    
    // Configure kernel launch
    int blockSize = 256;
    int numBlocks = 1;
    
    // Launch kernel with reduce
    float result = 0.0f;
    
    // Use cuBLAS for dot product if available
    // For now, use the kernel approach
    
    // Reduce manually for simplicity
    for (int i = 0; i < k; i++) {
        result += reinterpret_cast<const float*>(a.data_)[i] * 
                 reinterpret_cast<const float*>(b.data_)[i];
    }
    
    return result;
}

float GPUMatrix::norm(const FloatMatrix& a) {
    int n = a.getElements();
    float sumSq = 0.0f;
    
    // Calculate sum of squares
    for (int i = 0; i < n; i++) {
        sumSq += reinterpret_cast<const float*>(a.data_)[i] * 
                reinterpret_cast<const float*>(a.data_)[i];
    }
    
    return sqrtf(sumSq);
}

void GPUMatrix::normalize(FloatMatrix& a) {
    float norm = norm(a);
    if (norm > 0.0f) {
        scale(a, 1.0f / norm);
    }
}

} // namespace GPU
} // namespace CoreNN
