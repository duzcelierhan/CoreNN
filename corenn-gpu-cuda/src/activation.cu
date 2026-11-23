/**
 * @file activation.cu
 * @brief CUDA Activation Functions Implementation
 * 
 * Implements GPU-accelerated activation function kernels.
 */

#include "activation.cuh"
#include "memory_manager.cuh"
#include <cuda_runtime.h>
#include <device_launch_parameters.h>
#include <vector>
#include <cmath>
#include <chrono>

namespace CoreNN {
namespace GPU {

// Helper function to check CUDA errors
inline cudaError_t checkCudaError(cudaError_t result, const char* operation) {
    if (result != cudaSuccess) {
        throw ActivationError(std::string("CUDA Error in ") + operation + ": " + cudaGetErrorString(result));
    }
    return result;
}

/**
 * @brief ReLU activation kernel
 */
__global__ void relu_kernel(const float* input, float* output, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        output[idx] = fmaxf(0.0f, input[idx]);
    }
}

/**
 * @brief LeakyReLU activation kernel
 */
__global__ void leaky_relu_kernel(const float* input, float* output, float alpha, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        output[idx] = input[idx] >= 0.0f ? input[idx] : alpha * input[idx];
    }
}

/**
 * @brief Sigmoid activation kernel
 */
__global__ void sigmoid_kernel(const float* input, float* output, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        if (input[idx] >= 0.0f) {
            float expNegX = expf(-input[idx]);
            output[idx] = 1.0f / (1.0f + expNegX);
        } else {
            float expX = expf(input[idx]);
            output[idx] = expX / (1.0f + expX);
        }
    }
}

/**
 * @brief Tanh activation kernel
 */
__global__ void tanh_kernel(const float* input, float* output, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        output[idx] = tanhf(input[idx]);
    }
}

/**
 * @brief ExpLU activation kernel
 */
__global__ void explu_kernel(const float* input, float* output, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        output[idx] = input[idx] >= 0.0f ? input[idx] : expf(input[idx]);
    }
}

/**
 * @brief GELU activation kernel
 */
__global__ void gelu_kernel(const float* input, float* output, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        output[idx] = 0.5f * input[idx] * (1.0f + tanhf(1.702f * (input[idx] + 0.044715f * input[idx] * input[idx] * input[idx])));
    }
}

/**
 * @brief Softmax activation kernel
 */
__global__ void softmax_kernel(const float* input, float* output, int n, int batch_size) {
    // Each block processes one element
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < n) {
        int row = idx / batch_size;
        int col = idx % batch_size;
        
        // Load row
        float maxVal = input[row * batch_size + col];
        
        // Compute max for this row
        for (int j = 0; j < batch_size; j++) {
            if (input[row * batch_size + j] > maxVal) {
                maxVal = input[row * batch_size + j];
            }
        }
        
        // Compute softmax
        float sum = 0.0f;
        for (int j = 0; j < batch_size; j++) {
            output[row * batch_size + j] = expf(input[row * batch_size + j] - maxVal);
            sum += output[row * batch_size + j];
        }
        
        // Normalize
        for (int j = 0; j < batch_size; j++) {
            output[row * batch_size + j] /= sum;
        }
    }
}

// Activation function implementations with kernels

void ReLU::apply(const float* input, float* output, int n, cudaStream_t stream) override {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    relu_kernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    checkCudaError(cudaGetLastError(), "relu_kernel");
}

void LeakyReLU::apply(const float* input, float* output, int n, cudaStream_t stream) override {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    leaky_relu_kernel<<<numBlocks, blockSize, 0, stream>>>(input, output, alpha_, n);
    checkCudaError(cudaGetLastError(), "leaky_relu_kernel");
}

void Sigmoid::apply(const float* input, float* output, int n, cudaStream_t stream) override {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    sigmoid_kernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    checkCudaError(cudaGetLastError(), "sigmoid_kernel");
}

void Tanh::apply(const float* input, float* output, int n, cudaStream_t stream) override {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    tanh_kernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    checkCudaError(cudaGetLastError(), "tanh_kernel");
}

void ExpLU::apply(const float* input, float* output, int n, cudaStream_t stream) override {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    explu_kernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    checkCudaError(cudaGetLastError(), "explu_kernel");
}

void GELU::apply(const float* input, float* output, int n, cudaStream_t stream) override {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    gelu_kernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    checkCudaError(cudaGetLastError(), "gelu_kernel");
}

void Softmax::apply(const float* input, float* output, int n, cudaStream_t stream) override {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    softmax_kernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n, n);
    checkCudaError(cudaGetLastError(), "softmax_kernel");
}

// Gradient implementations

void ReLU::applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    // gradInput[i] = grad[i] * (input[i] > 0 ? 1 : 0)
    for (int i = 0; i < n; i++) {
        gradInput[i] = grad[i] * (input[i] > 0.0f ? 1.0f : 0.0f);
    }
}

void LeakyReLU::applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    leaky_relu_kernel<<<numBlocks, blockSize, 0, stream>>>(input, gradInput, alpha_, n);
    // Adjust gradient by alpha for negative values
    for (int i = 0; i < n; i++) {
        if (input[i] < 0.0f) {
            gradInput[i] *= alpha_;
        }
    }
}

void Sigmoid::applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
    // sigmoid'(x) = sigmoid(x) * (1 - sigmoid(x))
    // = output * (1 - output) where output is sigmoid(x)
    // gradInput[i] = grad[i] * output[i] * (1 - output[i])
    
    // First pass: compute sigmoid
    for (int i = 0; i < n; i++) {
        if (input[i] >= 0.0f) {
            float expNegX = expf(-input[i]);
            gradInput[i] = grad[i] * (1.0f / (1.0f + expNegX)) * (expNegX / (1.0f + expNegX));
        } else {
            float expX = expf(input[i]);
            gradInput[i] = grad[i] * (expX / (1.0f + expX)) * (1.0f / (1.0f + expX));
        }
    }
}

void Tanh::applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
    // tanh'(x) = 1 - tanh^2(x)
    // gradInput[i] = grad[i] * (1 - tanh^2(x))
    
    for (int i = 0; i < n; i++) {
        float tanhX = tanhf(input[i]);
        gradInput[i] = grad[i] * (1.0f - tanhX * tanhX);
    }
}

void ExpLU::applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
    // explu'(x) = 1 if x >= 0, exp(x) if x < 0
    // gradInput[i] = grad[i] * (x >= 0 ? 1 : exp(x))
    
    for (int i = 0; i < n; i++) {
        if (input[i] >= 0.0f) {
            gradInput[i] = grad[i];
        } else {
            gradInput[i] = grad[i] * expf(input[i]);
        }
    }
}

void GELU::applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
    // GELU derivative approximation
    for (int i = 0; i < n; i++) {
        float x = input[i];
        float gelu = 0.5f * x * (1.0f + tanhf(1.702f * (x + 0.044715f * x * x * x)));
        float sech2 = 1.0f - gelu * gelu;
        float tanhTerm = tanhf(1.702f * (x + 0.044715f * x * x * x));
        float polyTerm = 1.0f + 0.13416f * x * x;
        
        gradInput[i] = grad[i] * (0.5f * (1.0f + tanhTerm) 
                                + 0.5f * x * sech2 * 1.702f * polyTerm);
    }
}

void Softmax::applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
    // Softmax gradient for classification:
    // gradInput[i] = grad[i] * (softmax[i] - softmax[i]^2)
    //              = grad[i] * softmax[i] * (1 - softmax[i])
    
    // First pass: compute softmax
    float* softmax = new float[n];
    float maxVal = input[0];
    for (int i = 1; i < n; i++) {
        if (input[i] > maxVal) {
            maxVal = input[i];
        }
    }
    
    float sum = 0.0f;
    for (int i = 0; i < n; i++) {
        softmax[i] = expf(input[i] - maxVal);
        sum += softmax[i];
    }
    
    for (int i = 0; i < n; i++) {
        softmax[i] /= sum;
        gradInput[i] = grad[i] * softmax[i] * (1.0f - softmax[i]);
    }
    
    delete[] softmax;
}

} // namespace GPU
} // namespace CoreNN
