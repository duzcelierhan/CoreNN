// High-Performance Tensor Operations
// Optimized matrix and tensor operations for neural networks

using System;
using System.Runtime.CompilerServices;

namespace CoreNN.GpuAbstraction
{
    /// <summary>
    /// Optimized 2D tensor for neural network operations
    /// </summary>
    public class HighPerformanceTensor
    {
        private readonly float[] _data;
        private readonly int _rows;
        private readonly int _cols;

        public HighPerformanceTensor(int rows, int cols)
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

        // Tensor multiplication
        public HighPerformanceTensor Multiply(HighPerformanceTensor other)
        {
            if (_cols != other.Rows)
                throw new ArgumentException($"Matrix dimensions mismatch: {_cols} != {other.Rows}");

            var result = new HighPerformanceTensor(_rows, other.Cols);
            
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

        // Tensor dot product
        public float DotProduct(HighPerformanceTensor other)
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

        // Tensor addition
        public HighPerformanceTensor Add(HighPerformanceTensor other)
        {
            if (_rows != other.Rows || _cols != other.Cols)
                throw new ArgumentException("Tensor dimensions must match for addition");

            var result = new HighPerformanceTensor(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = this[i, j] + other[i, j];
                }
            }

            return result;
        }

        // Tensor subtraction
        public HighPerformanceTensor Subtract(HighPerformanceTensor other)
        {
            if (_rows != other.Rows || _cols != other.Cols)
                throw new ArgumentException("Tensor dimensions must match for subtraction");

            var result = new HighPerformanceTensor(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = this[i, j] - other[i, j];
                }
            }

            return result;
        }

        // Tensor scalar multiplication
        public HighPerformanceTensor MultiplyScalar(float scalar)
        {
            var result = new HighPerformanceTensor(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = this[i, j] * scalar;
                }
            }

            return result;
        }

        // Element-wise activation function
        public HighPerformanceTensor ApplyActivation(Func<float, float> activation)
        {
            var result = new HighPerformanceTensor(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[i, j] = activation(this[i, j]);
                }
            }

            return result;
        }

        // Transpose operation
        public HighPerformanceTensor Transpose()
        {
            var result = new HighPerformanceTensor(_cols, _rows);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    result[j, i] = this[i, j];
                }
            }

            return result;
        }

        // Mean squared error calculation
        public float MeanSquaredError(HighPerformanceTensor expected)
        {
            if (_rows != expected.Rows || _cols != expected.Cols)
                throw new ArgumentException("Tensor dimensions must match for MSE");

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

        // Softmax operation for classification
        public HighPerformanceTensor Softmax()
        {
            var result = new HighPerformanceTensor(_rows, _cols);
            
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

        // Sigmoid activation (vectorized)
        public HighPerformanceTensor Sigmoid()
        {
            var result = new HighPerformanceTensor(_rows, _cols);
            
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
        public HighPerformanceTensor ReLU()
        {
            var result = new HighPerformanceTensor(_rows, _cols);
            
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
        public HighPerformanceTensor Tanh()
        {
            var result = new HighPerformanceTensor(_rows, _cols);
            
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
    }

    /// <summary>
    /// Batch tensor for batch operations
    /// </summary>
    public class BatchTensor
    {
        private readonly float[][][] _data;
        private readonly int _batchSize;
        private readonly int _rows;
        private readonly int _cols;

        public BatchTensor(int batchSize, int rows, int cols)
        {
            _batchSize = batchSize;
            _rows = rows;
            _cols = cols;
            _data = new float[batchSize][][];
            for (int b = 0; b < batchSize; b++)
            {
                _data[b] = new float[rows][];
                for (int i = 0; i < rows; i++)
                {
                    _data[b][i] = new float[cols];
                }
            }
        }

        public int BatchSize => _batchSize;
        public int Rows => _rows;
        public int Cols => _cols;

        public float this[int batch, int row, int col]
        {
            [MethodImpl(MethodImplOptions.AggressiveInlining)]
            get => _data[batch][row][col];
            
            [MethodImpl(MethodImplOptions.AggressiveInlining)]
            set => _data[batch][row][col] = value;
        }

        // Convert to 2D tensor
        public HighPerformanceTensor To2D(int batchIndex)
        {
            var tensor2D = new HighPerformanceTensor(_rows, _cols);
            
            for (int i = 0; i < _rows; i++)
            {
                for (int j = 0; j < _cols; j++)
                {
                    tensor2D[i, j] = this[batchIndex, i, j];
                }
            }

            return tensor2D;
        }
    }
}
