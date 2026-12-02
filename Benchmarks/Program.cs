// Neural Network Inference Benchmarks
using System;
using System.Runtime.CompilerServices;
using CoreNN.GpuAbstraction;

class Program
{
    static void Main()
    {
        Console.WriteLine("=== CoreNN Neural Network Inference Performance Test ===\n");
        Console.WriteLine("Running with .NET 11.0\n");
        
        // Test configurations
        int[] networkSizes = { 128, 256, 512 };
        int iterations = 10;
        
        // Test 1: Forward Pass Performance by Network Size
        Console.WriteLine("=== Test 1: Forward Pass by Network Size ===");
        TestForwardPassBySize(iterations, networkSizes);
        
        // Test 2: Optimization Techniques Comparison
        Console.WriteLine("\n=== Test 2: Optimization Techniques ===");
        TestOptimizationTechniques(iterations);
        
        // Test 3: Activation Function Comparison
        Console.WriteLine("\n=== Test 3: Activation Functions ===");
        TestActivationFunctions(iterations);
        
        Console.WriteLine("\n=== All neural network benchmarks completed ===");
    }
    
    // Test 1: Forward Pass Performance by Network Size
    static void TestForwardPassBySize(int iterations, int[] networkSizes)
    {
        foreach (int size in networkSizes)
        {
            var inputs = CreateTensor(size, size);
            var weights1 = CreateTensor(size, size);
            var weights2 = CreateTensor(size, size);
            var biases1 = CreateTensor(size, 1);
            var biases2 = CreateTensor(size, 1);
            
            Console.WriteLine($"Network Size: {size}x{size}");
            
            var start = DateTime.UtcNow;
            for (int i = 0; i < iterations; i++)
            {
                // Forward pass: Input -> Hidden -> Output
                var hidden = inputs.Multiply(weights1).AddRowVector(biases1);
                hidden = hidden.ReLU();
                var output = hidden.Multiply(weights2).AddRowVector(biases2);
                output = output.Sigmoid();
            }
            var end = DateTime.UtcNow;
            Console.WriteLine($"  Forward Pass ({iterations} iterations): {(end - start).TotalMilliseconds:F2} ms\n");
        }
    }
    
    // Test 2: Optimization Techniques Comparison
    static void TestOptimizationTechniques(int iterations)
    {
        int matrixSize = 256;
        
        Console.WriteLine($"Matrix Size: {matrixSize}x{matrixSize}");
        
        // Test ref struct pattern
        var start1 = DateTime.UtcNow;
        for (int i = 0; i < iterations; i++)
        {
            var result = OptimizedMatrix.Create(matrixSize, matrixSize).Multiply(
                OptimizedMatrix.Create(matrixSize, matrixSize));
        }
        var end1 = DateTime.UtcNow;
        Console.WriteLine($"  OptimizedMatrix (optimized pattern): {(end1 - start1).TotalMilliseconds:F2} ms");
        
        // Test SIMD operations
        var start2 = DateTime.UtcNow;
        for (int i = 0; i < iterations; i++)
        {
            float[] data = new float[matrixSize * matrixSize];
            for (int j = 0; j < data.Length; j++)
            {
                data[j] = (float)(Math.Sin(j / 100.0) * Math.Cos(j / 50.0));
            }
            OptimizedMatrix.VectorizedReLU(ref data);
        }
        var end2 = DateTime.UtcNow;
        Console.WriteLine($"  SIMD Vectorized: {(end2 - start2).TotalMilliseconds:F2} ms\n");
    }
    
    // Test 3: Activation Function Comparison
    static void TestActivationFunctions(int iterations)
    {
        int sampleCount = 500000;
        var inputs = CreateTensor(sampleCount, 1);
        
        Console.WriteLine($"Samples: {sampleCount}");
        
        // ReLU
        var start = DateTime.UtcNow;
        for (int i = 0; i < iterations; i++)
        {
            inputs.ReLU();
        }
        var end = DateTime.UtcNow;
        Console.WriteLine($"  ReLU: {(end - start).TotalMilliseconds:F2} ms");
        
        // Sigmoid
        var start2 = DateTime.UtcNow;
        for (int i = 0; i < iterations; i++)
        {
            inputs.Sigmoid();
        }
        var end2 = DateTime.UtcNow;
        Console.WriteLine($"  Sigmoid: {(end2 - start2).TotalMilliseconds:F2} ms");
        
        // Tanh
        var start3 = DateTime.UtcNow;
        for (int i = 0; i < iterations; i++)
        {
            inputs.Tanh();
        }
        var end3 = DateTime.UtcNow;
        Console.WriteLine($"  Tanh: {(end3 - start3).TotalMilliseconds:F2} ms\n");
    }
    
    // Helper methods
    static OptimizedMatrix CreateTensor(int rows, int cols)
    {
        var tensor = OptimizedMatrix.Create(rows, cols);
        Random rand = new Random(42);
        for (int i = 0; i < rows; i++)
        {
            for (int j = 0; j < cols; j++)
            {
                tensor[i, j] = (float)(rand.NextDouble() * 2 - 1) / MathF.Sqrt(rows);
            }
        }
        return tensor;
    }
}

// Extension methods for OptimizedMatrix
public static class OptimizedMatrixExtensions
{
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static OptimizedMatrix Create(int rows, int cols)
    {
        var matrix = OptimizedMatrix.Create(rows, cols);
        Random rand = new Random();
        for (int i = 0; i < rows; i++)
        {
            for (int j = 0; j < cols; j++)
            {
                matrix[i, j] = (float)(rand.NextDouble() * 2 - 1) / MathF.Sqrt(rows);
            }
        }
        return matrix;
    }
    
    public static OptimizedMatrix Multiply(this OptimizedMatrix a, OptimizedMatrix b)
    {
        return a.Multiply(b);
    }
    
    public static OptimizedMatrix AddRowVector(this OptimizedMatrix a, OptimizedMatrix vector)
    {
        // Add row vector to each row (broadcasting)
        var result = new OptimizedMatrix(a.Rows, a.Cols);
        for (int i = 0; i < a.Rows; i++)
        {
            for (int j = 0; j < a.Cols; j++)
            {
                result[i, j] = a[i, j] + vector[i, 0];
            }
        }
        return result;
    }
    
    public static OptimizedMatrix ReLU(this OptimizedMatrix a)
    {
        return a.ReLU();
    }
    
    public static OptimizedMatrix Sigmoid(this OptimizedMatrix a)
    {
        return a.Sigmoid();
    }
    
    public static OptimizedMatrix Tanh(this OptimizedMatrix a)
    {
        return a.Tanh();
    }
}
