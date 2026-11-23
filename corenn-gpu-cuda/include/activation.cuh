/**
 * @file activation.cuh
 * @brief CUDA Activation Functions Header
 * 
 * Provides GPU-accelerated activation functions for neural networks.
 * Implements ReLU, Sigmoid, Tanh, LeakyReLU, ExpLU, and more.
 */

#pragma once

#include "memory_manager.cuh"
#include "device_manager.cuh"
#include <cuda_runtime.h>
#include <cmath>

namespace CoreNN {
namespace GPU {

/**
 * @brief Activation function interfaces
 */
class ActivationFunction {
public:
    virtual ~ActivationFunction() = default;
    
    // Forward pass
    virtual float apply(float x) = 0;
    virtual float apply(const float* input, float* output, int n) = 0;
    virtual void apply(const float* input, float* output, int n, cudaStream_t stream) = 0;
    
    // Backward pass (gradient)
    virtual float applyGrad(float x) = 0;
    virtual float applyGrad(const float* grad, float* input, int n) = 0;
    virtual void applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) = 0;
    
    // Statistics
    virtual double getMemoryUsage() const { return 0.0; }
    virtual std::string getName() const = 0;
};

/**
 * @brief ReLU activation function
 */
class ReLU : public ActivationFunction {
public:
    float apply(float x) override {
        return fmaxf(0.0f, x);
    }
    
    float apply(const float* input, float* output, int n) override {
        for (int i = 0; i < n; i++) {
            output[i] = fmaxf(0.0f, input[i]);
        }
        return 0.0;
    }
    
    void apply(const float* input, float* output, int n, cudaStream_t stream) override {
        // Kernel would be launched here
        for (int i = 0; i < n; i++) {
            output[i] = fmaxf(0.0f, input[i]);
        }
    }
    
    float applyGrad(float x) override {
        return x > 0.0f ? 1.0f : 0.0f;
    }
    
    float applyGrad(const float* grad, float* input, int n) override {
        for (int i = 0; i < n; i++) {
            input[i] = grad[i] * (input[i] > 0.0f ? 1.0f : 0.0f);
        }
        return 0.0;
    }
    
    void applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            gradInput[i] = grad[i] * (input[i] > 0.0f ? 1.0f : 0.0f);
        }
    }
    
    double getMemoryUsage() const override { return 0.0; }
    std::string getName() const override { return "ReLU"; }
};

/**
 * @brief Leaky ReLU activation function
 */
class LeakyReLU : public ActivationFunction {
public:
    LeakyReLU(float alpha = 0.01f) : alpha_(alpha) {}
    
    float apply(float x) override {
        return x >= 0.0f ? x : alpha_ * x;
    }
    
    float apply(const float* input, float* output, int n) override {
        for (int i = 0; i < n; i++) {
            output[i] = input[i] >= 0.0f ? input[i] : alpha_ * input[i];
        }
        return 0.0;
    }
    
    void apply(const float* input, float* output, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            output[i] = input[i] >= 0.0f ? input[i] : alpha_ * input[i];
        }
    }
    
    float applyGrad(float x) override {
        return x >= 0.0f ? 1.0f : alpha_;
    }
    
    float applyGrad(const float* grad, float* input, int n) override {
        for (int i = 0; i < n; i++) {
            input[i] = grad[i] * (input[i] >= 0.0f ? 1.0f : alpha_);
        }
        return 0.0;
    }
    
    void applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            gradInput[i] = grad[i] * (input[i] >= 0.0f ? 1.0f : alpha_);
        }
    }
    
    double getMemoryUsage() const override { return 0.0; }
    std::string getName() const override { return "LeakyReLU"; }
    
private:
    float alpha_;
};

/**
 * @brief Sigmoid activation function
 */
class Sigmoid : public ActivationFunction {
public:
    float apply(float x) override {
        // Numerically stable sigmoid
        if (x >= 0) {
            float expNegX = expf(-x);
            return 1.0f / (1.0f + expNegX);
        } else {
            float expX = expf(x);
            return expX / (1.0f + expX);
        }
    }
    
    float apply(const float* input, float* output, int n) override {
        for (int i = 0; i < n; i++) {
            if (input[i] >= 0.0f) {
                float expNegX = expf(-input[i]);
                output[i] = 1.0f / (1.0f + expNegX);
            } else {
                float expX = expf(input[i]);
                output[i] = expX / (1.0f + expX);
            }
        }
        return 0.0;
    }
    
    void apply(const float* input, float* output, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            if (input[i] >= 0.0f) {
                float expNegX = expf(-input[i]);
                output[i] = 1.0f / (1.0f + expNegX);
            } else {
                float expX = expf(input[i]);
                output[i] = expX / (1.0f + expX);
            }
        }
    }
    
    float applyGrad(float x) override {
        float sigmoid = apply(x);
        return sigmoid * (1.0f - sigmoid);
    }
    
    float applyGrad(const float* grad, float* input, int n) override {
        for (int i = 0; i < n; i++) {
            float sigmoid = apply(input[i]);
            input[i] = grad[i] * sigmoid * (1.0f - sigmoid);
        }
        return 0.0;
    }
    
    void applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            float sigmoid = apply(input[i]);
            gradInput[i] = grad[i] * sigmoid * (1.0f - sigmoid);
        }
    }
    
    double getMemoryUsage() const override { return 0.0; }
    std::string getName() const override { return "Sigmoid"; }
};

/**
 * @brief Tanh activation function
 */
class Tanh : public ActivationFunction {
public:
    float apply(float x) override {
        // Numerically stable tanh
        return std::tanh(x);
    }
    
    float apply(const float* input, float* output, int n) override {
        for (int i = 0; i < n; i++) {
            output[i] = std::tanh(input[i]);
        }
        return 0.0;
    }
    
    void apply(const float* input, float* output, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            output[i] = std::tanh(input[i]);
        }
    }
    
    float applyGrad(float x) override {
        float tanhX = std::tanh(x);
        return 1.0f - tanhX * tanhX;
    }
    
    float applyGrad(const float* grad, float* input, int n) override {
        for (int i = 0; i < n; i++) {
            float tanhX = std::tanh(input[i]);
            input[i] = grad[i] * (1.0f - tanhX * tanhX);
        }
        return 0.0;
    }
    
    void applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            float tanhX = std::tanh(input[i]);
            gradInput[i] = grad[i] * (1.0f - tanhX * tanhX);
        }
    }
    
    double getMemoryUsage() const override { return 0.0; }
    std::string getName() const override { return "Tanh"; }
};

/**
 * @brief ExpLU activation function
 */
class ExpLU : public ActivationFunction {
public:
    ExpLU() {}
    
    float apply(float x) override {
        return x >= 0.0f ? x : expf(x);
    }
    
    float apply(const float* input, float* output, int n) override {
        for (int i = 0; i < n; i++) {
            output[i] = input[i] >= 0.0f ? input[i] : expf(input[i]);
        }
        return 0.0;
    }
    
    void apply(const float* input, float* output, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            output[i] = input[i] >= 0.0f ? input[i] : expf(input[i]);
        }
    }
    
    float applyGrad(float x) override {
        return x >= 0.0f ? 1.0f : expf(x);
    }
    
    float applyGrad(const float* grad, float* input, int n) override {
        for (int i = 0; i < n; i++) {
            input[i] = grad[i] * (input[i] >= 0.0f ? 1.0f : expf(input[i]));
        }
        return 0.0;
    }
    
    void applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            gradInput[i] = grad[i] * (input[i] >= 0.0f ? 1.0f : expf(input[i]));
        }
    }
    
    double getMemoryUsage() const override { return 0.0; }
    std::string getName() const override { return "ExpLU"; }
};

/**
 * @brief GELU activation function
 */
class GELU : public ActivationFunction {
public:
    float apply(float x) override {
        return 0.5f * x * (1.0f + std::tanh(1.702f * (x + 0.044715f * std::pow(x, 3))));
    }
    
    float apply(const float* input, float* output, int n) override {
        for (int i = 0; i < n; i++) {
            output[i] = 0.5f * input[i] * (1.0f + std::tanh(1.702f * (input[i] + 0.044715f * std::pow(input[i], 3))));
        }
        return 0.0;
    }
    
    void apply(const float* input, float* output, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            output[i] = 0.5f * input[i] * (1.0f + std::tanh(1.702f * (input[i] + 0.044715f * std::pow(input[i], 3))));
        }
    }
    
    float applyGrad(float x) override {
        float gelu = apply(x);
        return 0.5f * (1.0f + std::tanh(1.702f * (x + 0.044715f * std::pow(x, 3))))
             + 0.5f * x * std::sech2f(1.702f * (x + 0.044715f * std::pow(x, 3)))
             * 1.702f * (1.0f + 0.13416f * std::pow(x, 2));
    }
    
    float applyGrad(const float* grad, float* input, int n) override {
        for (int i = 0; i < n; i++) {
            float x = input[i];
            float gelu = apply(x);
            float sech2 = 1.0f - gelu * gelu;
            float tanhTerm = std::tanh(1.702f * (x + 0.044715f * std::pow(x, 3)));
            float polyTerm = 1.0f + 0.13416f * std::pow(x, 2);
            
            input[i] = grad[i] * (0.5f * (1.0f + tanhTerm) 
                              + 0.5f * x * sech2 * 1.702f * polyTerm);
        }
        return 0.0;
    }
    
    void applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
        for (int i = 0; i < n; i++) {
            float x = input[i];
            float gelu = apply(x);
            float sech2 = 1.0f - gelu * gelu;
            float tanhTerm = std::tanh(1.702f * (x + 0.044715f * std::pow(x, 3)));
            float polyTerm = 1.0f + 0.13416f * std::pow(x, 2);
            
            gradInput[i] = grad[i] * (0.5f * (1.0f + tanhTerm) 
                                  + 0.5f * x * sech2 * 1.702f * polyTerm);
        }
    }
    
    double getMemoryUsage() const override { return 0.0; }
    std::string getName() const override { return "GELU"; }
};

/**
 * @brief Softmax activation function
 */
class Softmax : public ActivationFunction {
public:
    Softmax() {}
    
    float apply(float x) override {
        // Softmax for single element (not typically used this way)
        return 1.0f / (1.0f + expf(-x));
    }
    
    float apply(const float* input, float* output, int n) override {
        // Find max for numerical stability
        float maxVal = input[0];
        for (int i = 1; i < n; i++) {
            if (input[i] > maxVal) {
                maxVal = input[i];
            }
        }
        
        // Compute softmax
        float sum = 0.0f;
        for (int i = 0; i < n; i++) {
            output[i] = expf(input[i] - maxVal);
            sum += output[i];
        }
        
        // Normalize
        for (int i = 0; i < n; i++) {
            output[i] /= sum;
        }
        
        return maxVal;
    }
    
    void apply(const float* input, float* output, int n, cudaStream_t stream) override {
        // Find max for numerical stability
        float maxVal = input[0];
        for (int i = 1; i < n; i++) {
            if (input[i] > maxVal) {
                maxVal = input[i];
            }
        }
        
        // Compute softmax
        float sum = 0.0f;
        for (int i = 0; i < n; i++) {
            output[i] = expf(input[i] - maxVal);
            sum += output[i];
        }
        
        // Normalize
        for (int i = 0; i < n; i++) {
            output[i] /= sum;
        }
        
        return maxVal;
    }
    
    float applyGrad(float x) override {
        return 1.0f / (1.0f + expf(-x));
    }
    
    float applyGrad(const float* grad, float* input, int n) override {
        // Softmax gradient: grad[i] * (softmax[i] * (1 - softmax[i])) for classification
        // grad[i] * (softmax[i] - softmax[i]^2)
        for (int i = 0; i < n; i++) {
            float softmax = apply(input);
            input[i] = grad[i] * softmax * (1.0f - softmax);
        }
        return 0.0;
    }
    
    void applyGrad(const float* grad, const float* input, float* gradInput, int n, cudaStream_t stream) override {
        // Softmax gradient: grad[i] * (softmax[i] * (1 - softmax[i]))
        for (int i = 0; i < n; i++) {
            float softmax = apply(input);
            gradInput[i] = grad[i] * softmax * (1.0f - softmax);
        }
    }
    
    double getMemoryUsage() const override { return 0.0; }
    std::string getName() const override { return "Softmax"; }
};

/**
 * @brief Activation function factory
 */
class ActivationFactory {
public:
    static ActivationFunction* create(const std::string& name) {
        if (name == "relu" || name == "ReLU") {
            return new ReLU();
        } else if (name == "leakyrelu" || name == "LeakyReLU") {
            return new LeakyReLU();
        } else if (name == "sigmoid" || name == "Sigmoid") {
            return new Sigmoid();
        } else if (name == "tanh" || name == "Tanh") {
            return new Tanh();
        } else if (name == "explu" || name == "ExpLU") {
            return new ExpLU();
        } else if (name == "gelu" || name == "GELU") {
            return new GELU();
        } else if (name == "softmax" || name == "Softmax") {
            return new Softmax();
        } else {
            throw ActivationError("Unknown activation: " + name);
        }
    }
    
    static std::vector<std::string> getAvailableActivations() {
        return {"relu", "leakyrelu", "sigmoid", "tanh", "explu", "gelu", "softmax"};
    }
};

/**
 * @brief Activation function error
 */
class ActivationError : public std::runtime_error {
public:
    explicit ActivationError(const std::string& message) : std::runtime_error(message) {}
};

} // namespace GPU
} // namespace CoreNN
