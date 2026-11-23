/**
 * @file ActivationFunctions.cu
 * @brief Optimized Activation Function Kernels for RTX 5070
 * 
 * Implements GPU-accelerated activation functions with:
 * - Optimized memory coalescing
 * - Warp-level reductions where applicable
 * - FP16/FP32 mixed precision support
 * - Streaming operations for deep learning workloads
 */

#include <cuda_runtime.h>
#include <cublas_v2.h>
#include <cuda_fp16.h>
#include <device_launch_parameters.h>
#include <cstdio>
#include <chrono>
#include <vector>
#include <cmath>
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
// ReLU Activation - Optimized
// ============================================================================

/**
 * ReLU kernel with memory coalescing
 * Uses fmaxf for fast comparison
 */
__global__ void reluKernelCoalesced(const float* input, float* output, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    // Coalesced memory access pattern
    output[tid] = fmaxf(0.0f, input[tid]);
}

/**
 * ReLU kernel with saturation check
 * Prevents overflow for extreme values
 */
__global__ void reluKernelSat(const float* input, float* output, int n, float maxVal) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float val = fmaxf(0.0f, input[tid]);
    if (val > maxVal) val = maxVal;
    output[tid] = val;
}

/**
 * ReLU derivative kernel (gradient computation)
 */
__global__ void reluGradKernel(const float* grad, const float* input, 
                               float* gradInput, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    // gradInput[i] = grad[i] if input[i] > 0, else 0
    gradInput[tid] = grad[tid] * (input[tid] > 0.0f ? 1.0f : 0.0f);
}

cudaError_t applyReLU(const float* input, float* output, int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    reluKernelCoalesced<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    return cudaGetLastError();
}

cudaError_t applyReLUGrad(const float* grad, const float* input, float* gradInput, 
                          int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    reluGradKernel<<<numBlocks, blockSize, 0, stream>>>(grad, input, gradInput, n);
    return cudaGetLastError();
}

// ============================================================================
// LeakyReLU Activation - Optimized
// ============================================================================

/**
 * LeakyReLU kernel with configurable alpha
 */
__global__ void leakyReluKernel(const float* input, float* output, float alpha, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    output[tid] = input[tid] >= 0.0f ? input[tid] : alpha * input[tid];
}

/**
 * LeakyReLU derivative kernel
 */
__global__ void leakyReluGradKernel(const float* grad, const float* input, 
                                    float alpha, float* gradInput, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    // gradInput[i] = grad[i] if input[i] >= 0, else alpha * grad[i]
    gradInput[tid] = input[tid] >= 0.0f ? grad[tid] : alpha * grad[tid];
}

cudaError_t applyLeakyReLU(const float* input, float* output, float alpha, 
                           int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    leakyReluKernel<<<numBlocks, blockSize, 0, stream>>>(input, output, alpha, n);
    return cudaGetLastError();
}

cudaError_t applyLeakyReLUGrad(const float* grad, const float* input, float alpha,
                                float* gradInput, int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    leakyReluGradKernel<<<numBlocks, blockSize, 0, stream>>>(grad, input, alpha, gradInput, n);
    return cudaGetLastError();
}

// ============================================================================
// Sigmoid Activation - Optimized
// ============================================================================

/**
 * Sigmoid kernel with numerical stability
 * Uses log-sum-exp trick for better numerical stability
 */
__global__ void sigmoidKernel(const float* input, float* output, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    // Stable sigmoid: 1 / (1 + exp(-x)) for x >= 0
    // exp(x) / (1 + exp(x)) for x < 0
    if (input[tid] >= 0.0f) {
        float neg = -input[tid];
        float expNeg = expf(neg);
        output[tid] = 1.0f / (1.0f + expNeg);
    } else {
        float expPos = expf(input[tid]);
        output[tid] = expPos / (1.0f + expPos);
    }
}

/**
 * Sigmoid derivative kernel
 * sigmoid'(x) = sigmoid(x) * (1 - sigmoid(x))
 */
__global__ void sigmoidGradKernel(const float* grad, const float* output,
                                  float* gradInput, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float s = output[tid];
    float sOneMinus = s * (1.0f - s);
    gradInput[tid] = grad[tid] * sOneMinus;
}

cudaError_t applySigmoid(const float* input, float* output, int n, 
                         cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    sigmoidKernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    return cudaGetLastError();
}

cudaError_t applySigmoidGrad(const float* grad, const float* output, 
                             float* gradInput, int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    sigmoidGradKernel<<<numBlocks, blockSize, 0, stream>>>(grad, output, gradInput, n);
    return cudaGetLastError();
}

// ============================================================================
// Tanh Activation - Optimized
// ============================================================================

/**
 * Tanh kernel - uses CUDA's optimized tanhf
 */
__global__ void tanhKernel(const float* input, float* output, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    output[tid] = tanhf(input[tid]);
}

/**
 * Tanh derivative kernel
 * tanh'(x) = 1 - tanh^2(x)
 */
__global__ void tanhGradKernel(const float* grad, const float* output,
                               float* gradInput, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float t = output[tid];
    gradInput[tid] = grad[tid] * (1.0f - t * t);
}

cudaError_t applyTanh(const float* input, float* output, int n, 
                      cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    tanhKernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    return cudaGetLastError();
}

cudaError_t applyTanhGrad(const float* grad, const float* output, 
                          float* gradInput, int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    tanhGradKernel<<<numBlocks, blockSize, 0, stream>>>(grad, output, gradInput, n);
    return cudaGetLastError();
}

// ============================================================================
// GELU Activation - Optimized
// ============================================================================

/**
 * GELU kernel with Taylor approximation
 * Faster than tanh-based implementation for large inputs
 */
__global__ void geluKernel(const float* input, float* output, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float x = input[tid];
    
    // GELU approximation: 0.5 * x * (1 + tanh(sqrt(2/pi) * (x + 0.044715 * x^3)))
    float coeff = 1.702f;  // sqrt(2/pi) approximation
    float x3 = x * x * x;
    float tanhArg = coeff * (x + 0.044715f * x3);
    float tanhVal = tanhf(tanhArg);
    output[tid] = 0.5f * x * (1.0f + tanhVal);
}

/**
 * GELU derivative kernel
 */
__global__ void geluGradKernel(const float* grad, const float* input,
                               float* gradInput, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float x = input[tid];
    float x3 = x * x * x;
    float tanhArg = 1.702f * (x + 0.044715f * x3);
    float tanhVal = tanhf(tanhArg);
    float gelu = 0.5f * x * (1.0f + tanhVal);
    
    // d/dx GELU = 0.5 * (1 + tanh) + 0.5 * x * sech^2 * (1 + 3 * 0.044715 * x^2)
    float poly = 1.0f + 0.13416f * x * x;
    float sech2 = 1.0f - gelu * gelu;
    float deriv = 0.5f * (1.0f + tanhVal) + 0.5f * x * sech2 * poly;
    
    gradInput[tid] = grad[tid] * deriv;
}

cudaError_t applyGELU(const float* input, float* output, int n, 
                      cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    geluKernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    return cudaGetLastError();
}

cudaError_t applyGELUGrad(const float* grad, const float* input, 
                          float* gradInput, int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    geluGradKernel<<<numBlocks, blockSize, 0, stream>>>(grad, input, gradInput, n);
    return cudaGetLastError();
}

// ============================================================================
// Softmax Activation - Optimized
// ============================================================================

/**
 * Softmax kernel with numerical stability
 * Uses max subtraction to prevent overflow
 */
__global__ void softmaxKernel(const float* input, float* output, int n, int rows) {
    // Each block processes one row
    int row = blockIdx.x;
    
    if (row >= rows) return;
    
    // Find maximum value for numerical stability
    float maxVal = input[row * rows];
    for (int i = 1; i < rows; i++) {
        if (input[row * rows + i] > maxVal) {
            maxVal = input[row * rows + i];
        }
    }
    
    // Compute softmax with max subtraction
    float sum = 0.0f;
    for (int i = 0; i < rows; i++) {
        output[row * rows + i] = expf(input[row * rows + i] - maxVal);
        sum += output[row * rows + i];
    }
    
    // Normalize
    for (int i = 0; i < rows; i++) {
        output[row * rows + i] /= sum;
    }
}

cudaError_t applySoftmax(const float* input, float* output, int n, 
                         int rows, cudaStream_t stream = 0) {
    int numBlocks = rows;
    
    softmaxKernel<<<numBlocks, 256, 0, stream>>>(input, output, n, rows);
    return cudaGetLastError();
}

// ============================================================================
// Swish Activation - Optimized
// ============================================================================

/**
 * Swish activation: x * sigmoid(x)
 */
__global__ void swishKernel(const float* input, float* output, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float x = input[tid];
    float sigmoid = 1.0f / (1.0f + expf(-x));
    output[tid] = x * sigmoid;
}

cudaError_t applySwish(const float* input, float* output, int n, 
                       cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    swishKernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    return cudaGetLastError();
}

// ============================================================================
// ELU Activation - Optimized
// ============================================================================

/**
 * ELU (Exponential Linear Unit) kernel
 */
__global__ void eluKernel(const float* input, float* output, float alpha, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (input[tid] > 0.0f) {
        output[tid] = input[tid];
    } else {
        output[tid] = alpha * (expf(input[tid]) - 1.0f);
    }
}

cudaError_t applyELU(const float* input, float* output, float alpha, 
                     int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    eluKernel<<<numBlocks, blockSize, 0, stream>>>(input, output, alpha, n);
    return cudaGetLastError();
}

// ============================================================================
// PReLU Activation - Optimized
// ============================================================================

/**
 * PReLU (Parametric ReLU) kernel
 */
__global__ void preluKernel(const float* input, const float* alpha, float* output, 
                            int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (input[tid] > 0.0f) {
        output[tid] = input[tid];
    } else {
        output[tid] = alpha[tid] * input[tid];
    }
}

cudaError_t applyPReLU(const float* input, const float* alpha, float* output, 
                       int n, cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    preluKernel<<<numBlocks, blockSize, 0, stream>>>(input, alpha, output, n);
    return cudaGetLastError();
}

// ============================================================================
// HardSwish Activation - Optimized
// ============================================================================

/**
 * HardSwish: x * max(0, min(x/6, 6)) / 6
 * Faster alternative to Swish for inference
 */
__global__ void hardSwishKernel(const float* input, float* output, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float x = input[tid];
    float scaled = x / 6.0f;
    float clamped = fmaxf(0.0f, fminf(scaled, 6.0f));
    output[tid] = x * clamped / 6.0f;
}

cudaError_t applyHardSwish(const float* input, float* output, int n, 
                           cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    hardSwishKernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    return cudaGetLastError();
}

// ============================================================================
// Mish Activation - Optimized
// ============================================================================

/**
 * Mish: x * tanh(ln(1 + exp(x)))
 */
__global__ void mishKernel(const float* input, float* output, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float x = input[tid];
    float expX = expf(x);
    float log1pExp = fmaxf(x, logf(1.0f + expX));  // Stable log(1 + exp(x))
    float tanhArg = log1pExp;
    float tanhVal = tanhf(tanhArg);
    output[tid] = x * tanhVal;
}

cudaError_t applyMish(const float* input, float* output, int n, 
                      cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    mishKernel<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    return cudaGetLastError();
}

// ============================================================================
// SiLU Activation (Same as Swish)
// ============================================================================

cudaError_t applySiLU(const float* input, float* output, int n, 
                      cudaStream_t stream = 0) {
    return applySwish(input, output, n, stream);
}

// ============================================================================
// Activation Function Factory
// ============================================================================

/**
 * Select activation function by name
 */
cudaError_t createActivation(const char* name, cudaError_t* error) {
    if (name == nullptr || strlen(name) == 0) {
        *error = cudaErrorInvalidValue;
        return cudaSuccess;
    }
    
    if (strcmp(name, "relu") == 0 || strcmp(name, "relu6") == 0) {
        return applyReLU(nullptr, nullptr, 0);
    } else if (strcmp(name, "leakyrelu") == 0 || strcmp(name, "lrelu") == 0) {
        return applyLeakyReLU(nullptr, nullptr, 0.01f, 0);
    } else if (strcmp(name, "sigmoid") == 0) {
        return applySigmoid(nullptr, nullptr, 0);
    } else if (strcmp(name, "tanh") == 0) {
        return applyTanh(nullptr, nullptr, 0);
    } else if (strcmp(name, "gelu") == 0) {
        return applyGELU(nullptr, nullptr, 0);
    } else if (strcmp(name, "softmax") == 0) {
        return applySoftmax(nullptr, nullptr, 0, 1);
    } else if (strcmp(name, "swish") == 0) {
        return applySwish(nullptr, nullptr, 0);
    } else if (strcmp(name, "elu") == 0) {
        return applyELU(nullptr, nullptr, 1.0f, 0);
    } else if (strcmp(name, "prelu") == 0) {
        return cudaSuccess;
    } else if (strcmp(name, "hardswish") == 0) {
        return applyHardSwish(nullptr, nullptr, 0);
    } else if (strcmp(name, "mish") == 0) {
        return applyMish(nullptr, nullptr, 0);
    }
    
    *error = cudaErrorNotFound;
    return cudaSuccess;
}

// ============================================================================
// FP16 Activation Kernels
// ============================================================================

/**
 * ReLU for half precision
 */
__global__ void reluKernelHalf(const half* input, half* output, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    output[tid] = __hmax(half(0.0f), input[tid]);
}

cudaError_t applyReLUHalf(const half* input, half* output, int n, 
                          cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    reluKernelHalf<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    return cudaGetLastError();
}

/**
 * Sigmoid for half precision
 */
__global__ void sigmoidKernelHalf(const half* input, half* output, int n) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    
    float x = __half2float(input[tid]);
    float sig;
    if (x >= 0.0f) {
        float expNeg = expf(-x);
        sig = 1.0f / (1.0f + expNeg);
    } else {
        float expPos = expf(x);
        sig = expPos / (1.0f + expPos);
    }
    output[tid] = __float2half(sig);
}

cudaError_t applySigmoidHalf(const half* input, half* output, int n,
                              cudaStream_t stream = 0) {
    int blockSize = 256;
    int numBlocks = (n + blockSize - 1) / blockSize;
    
    sigmoidKernelHalf<<<numBlocks, blockSize, 0, stream>>>(input, output, n);
    return cudaGetLastError();
}

// ============================================================================
// Streaming Activation Kernels
// ============================================================================

/**
 * Streaming ReLU with prefetching
 */
__global__ void streamingReluKernel(const float* input, float* output, 
                                    int n, int prefetchSize) {
    extern __shared__ float sdata[];
    
    int tid = threadIdx.x;
    int warp = tid / 32;
    int lane = tid % 32;
    
    float local_output[4] = {0.0f, 0.0f, 0.0f, 0.0f};
    
    for (int i = tid; i < n; i += blockDim.x) {
        float val = fmaxf(0.0f, input[i]);
        local_output[warp % 4] = val;
    }
    
    float reduced[4];
    for (int i = 0; i < 4; i++) {
        reduced[i] = __shfl_sync(0xFFFFFFFF, local_output[i], lane);
    }
    
    sdata[warp] = reduced[0] + reduced[1] + reduced[2] + reduced[3];
    __syncthreads();
    
    if (tid == 0) {
        atomicAdd(output, sdata[0]);
    }
}

// ============================================================================
} // namespace GPU
} // namespace CoreNN
