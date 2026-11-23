using System;

namespace CoreNN.GpuAbstraction
{
    public class Matrix
    {
        public int Rows { get; }
        public int Cols { get; }
        public float[] Data { get; }

        public Matrix(int rows, int cols)
        {
            Rows = rows;
            Cols = cols;
            Data = new float[rows * cols];
        }

        public Matrix(float[] data, int rows, int cols)
        {
            Rows = rows;
            Cols = cols;
            Data = data;
        }

        public float this[int row, int col] 
        { 
            get => Data[row * Cols + col];
            set => Data[row * Cols + col] = value;
        }
        
        public Matrix Transpose()
        {
            var result = new Matrix(Cols, Rows);
            for (int i = 0; i < Rows; i++)
                for (int j = 0; j < Cols; j++)
                    result[j, i] = this[i, j];
            return result;
        }
        
        public Matrix Multiply(Matrix other)
        {
            if (Cols != other.Rows)
                throw new ArgumentException($"Cannot multiply {Rows}x{Cols} by {other.Rows}x{other.Cols}");
            
            var result = new Matrix(Rows, other.Cols);
            for (int i = 0; i < Rows; i++)
                for (int j = 0; j < other.Cols; j++)
                    for (int k = 0; k < Cols; k++)
                        result[i, j] += this[i, k] * other[k, j];
            return result;
        }
        
        public Matrix DotProduct(Matrix other)
        {
            if (Cols != other.Rows)
                throw new ArgumentException($"Cannot compute dot product of {Rows}x{Cols} by {other.Rows}x{other.Cols}");
            
            var result = new Matrix(1, 1);
            float sum = 0;
            for (int i = 0; i < Cols; i++)
                sum += this[0, i] * other[0, i];
            result[0, 0] = sum;
            return result;
        }
        
        public Matrix ApplyActivation(string type)
        {
            var result = new Matrix(Rows, Cols);
            var activationType = type.ToLowerInvariant();

            for (int i = 0; i < Rows; i++)
                for (int j = 0; j < Cols; j++)
                {
                    float v = this[i, j];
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
        
        public float[] ToArray() => Data;
    }
}
