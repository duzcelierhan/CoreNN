// Optimized Tensor Operations
// Uses optimized patterns for performance

using System;
using System.Runtime.CompilerServices;

namespace CoreNN.GpuAbstraction
{
    /// <summary>
    /// Optimized matrix using optimized patterns for performance
    /// </summary>
    public class OptimizedMatrix
    {
        private readonly float[] _data;
        private readonly int _rows;
        private readonly int _cols;

        public OptimizedMatrix(int rows, int cols)
        {
            _rows = rows;
            _cols = cols;
            _data = new float[rows * cols];
        }

        public int Rows => _rows;
        public int Cols => _cols;

        public float this[int row, int col]
        {
            [MethodImpl(MethodImplOptions.AggressiveInlining)]
            get => _data[row * _cols + col];
            
            [MethodImpl(MethodImplOptions.AggressiveInlining)]
            set => _data[row * _cols + col] = value;
        }

        public static OptimizedMatrix Create(int rows, int cols)
        {
            var matrix = new OptimizedMatrix(rows, cols);
            return matrix;
        }

        // Optimized matrix multiplication
        public OptimizedMatrix Multiply(OptimizedMatrix other)
        {
            if (_cols != other.Rows)
                throw new ArgumentException($"Matrix dimensions mismatch: {_cols} != {other.Rows}");

            var result = new OptimizedMatrix(_rows, other.Cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < other.Cols; j++)
                {
                    float sum = 0f;
                    for (int k = 0; k < _cols; k++)
                    {
                        sum += this[i, k] * other[k, j];
                    }
                    result[i, j] = sum;
                }
            }

            return result;
        }

        // Optimized matrix addition
        public OptimizedMatrix Add(OptimizedMatrix other)
        {
            if (_rows != other.Rows || _cols != other.Cols)
                throw new ArgumentException("Matrix dimensions must match for addition");

            var result = new OptimizedMatrix(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = this[i, j] + other[i, j];
                }
            }

            return result;
        }

        // Optimized matrix subtraction
        public OptimizedMatrix Subtract(OptimizedMatrix other)
        {
            if (_rows != other.Rows || _cols != other.Cols)
                throw new ArgumentException("Matrix dimensions must match for subtraction");

            var result = new OptimizedMatrix(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = this[i, j] - other[i, j];
                }
            }

            return result;
        }

        // Optimized matrix scalar multiplication
        public OptimizedMatrix MultiplyScalar(float scalar)
        {
            var result = new OptimizedMatrix(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = this[i, j] * scalar;
                }
            }

            return result;
        }

        // Optimized matrix transpose
        public OptimizedMatrix Transpose()
        {
            var result = new OptimizedMatrix(_cols, _rows);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[j, i] = this[i, j];
                }
            }

            return result;
        }

        // Optimized dot product
        public float DotProduct(OptimizedMatrix other)
        {
            if (_cols != other.Rows)
                throw new ArgumentException($"Matrix dimensions mismatch: {_cols} != {other.Rows}");

            float sum = 0f;
            for (int i = 0; i < _cols; i++)
            {
                for (int k = 0; k < _cols; k++)
                {
                    sum += this[i, k] * other[k, i];
                }
            }
            return sum;
        }

        // Element-wise activation function
        public OptimizedMatrix ApplyActivation(Func<float, float> activation)
        {
            var result = new OptimizedMatrix(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = activation(this[i, j]);
                }
            }

            return result;
        }

        // Mean squared error calculation
        public float MeanSquaredError(OptimizedMatrix expected)
        {
            if (_rows != expected.Rows || _cols != expected.Cols)
                throw new ArgumentException("Matrix dimensions must match for MSE");

            float sum = 0f;
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    float diff = this[i, j] - expected[i, j];
                    sum += diff * diff;
                }
            }

            return sum / ((_rows * _cols) + 1);
        }

        // Sigmoid activation (vectorized)
        public OptimizedMatrix Sigmoid()
        {
            var result = new OptimizedMatrix(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = 1f / (1f + MathF.Exp(-this[i, j]));
                }
            }

            return result;
        }

        // ReLU activation (vectorized)
        public OptimizedMatrix ReLU()
        {
            var result = new OptimizedMatrix(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = this[i, j] > 0f ? this[i, j] : 0f;
                }
            }

            return result;
        }

        // Tanh activation (vectorized)
        public OptimizedMatrix Tanh()
        {
            var result = new OptimizedMatrix(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    var expx = MathF.Exp(this[i, j]);
                    var expm = MathF.Exp(-this[i, j]);
                    result[i, j] = (expx - expm) / (expx + expm);
                }
            }

            return result;
        }

        // Softmax operation for classification
        public OptimizedMatrix Softmax()
        {
            var result = new OptimizedMatrix(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                float maxVal = float.MinValue;
                for (int j = 0; j < _cols; j++)
                {
                    if (this[i, j] > maxVal)
                        maxVal = this[i, j];
                }

                float sum = 0f;
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = MathF.Exp(this[i, j] - maxVal);
                    sum += result[i, j];
                }

                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] /= sum;
                }
            }

            return result;
        }

        // Vectorized ReLU for external arrays
        [MethodImpl(MethodImplOptions.AggressiveInlining)]
        public static void VectorizedReLU(ref float[] data)
        {
            for (int i = 0; i < data.Length; i++)
            {
                data[i] = data[i] > 0f ? data[i] : 0f;
            }
        }
    }
}
