using System;
using System.Collections.Generic;

namespace CoreNN.GpuAbstraction
{
    public interface IBackend
    {
        BackendType BackendType { get; }
        bool IsAvailable { get; }
        void Initialize();
        void Dispose();
        Matrix Multiply(Matrix a, Matrix b);
        Matrix DotProduct(Matrix a, Matrix b);
        Matrix ApplyActivation(Matrix input, string activationType);
        Matrix CreateEmpty(int rows, int cols);
    }

    public class CpuBackend : IBackend
    {
        public BackendType BackendType => BackendType.CPU;
        public bool IsAvailable => true;

        public void Initialize() { }
        public void Dispose() { }

        public Matrix Multiply(Matrix a, Matrix b)
        {
            if (a.Cols != b.Rows)
                throw new ArgumentException($"Cannot multiply {a.Rows}x{a.Cols} by {b.Rows}x{b.Cols}");

            var result = new Matrix(a.Rows, b.Cols);
            for (int i = 0; i < a.Rows; i++)
                for (int j = 0; j < b.Cols; j++)
                    for (int k = 0; k < a.Cols; k++)
                        result[i, j] += a[i, k] * b[k, j];
            return result;
        }

        public Matrix DotProduct(Matrix a, Matrix b)
        {
            // For dot product, both matrices must have the same dimensions
            if (a.Rows != b.Rows || a.Cols != b.Cols)
                throw new ArgumentException($"Cannot compute dot product of {a.Rows}x{a.Cols} by {b.Rows}x{b.Cols}");

            var result = new Matrix(1, 1);
            float sum = 0;
            for (int i = 0; i < a.Rows; i++)
                for (int j = 0; j < a.Cols; j++)
                    sum += a[i, j] * b[i, j];
            result[0, 0] = sum;
            return result;
        }

        public Matrix ApplyActivation(Matrix input, string activationType)
        {
            var result = new Matrix(input.Rows, input.Cols);
            var type = activationType?.ToLowerInvariant();

            for (int i = 0; i < input.Rows; i++)
                for (int j = 0; j < input.Cols; j++)
                {
                    float v = input[i, j];
                    result[i, j] = type switch
                    {
                        "relu" or "relu6" => Math.Max(0f, v),
                        "sigmoid" => 1f / (1f + (float)Math.Exp(-v)),
                        "tanh" => (float)Math.Tanh(v),
                        "leaky_relu" => v > 0 ? v : v * 0.01f,
                        "gelu" => 0.5f * v * (1 + (float)Math.Tanh((float)Math.Sqrt(2 / (double)Math.PI) * (v + 0.044715f * v * v))),
                        _ => v
                    };
                }
            return result;
        }

        public Matrix CreateEmpty(int rows, int cols)
        {
            return new Matrix(rows, cols);
        }
    }
}
