using System;
using CoreNN.GpuAbstraction;

namespace CoreNN.GpuTests
{
    public class CpuBackendTests
    {
        private CpuBackend _backend;

        public CpuBackendTests()
        {
            _backend = new CpuBackend();
        }

        public void RunAllTests()
        {
            Console.WriteLine("Starting CPU Backend Tests...\n");

            int passed = 0, failed = 0;

            try
            {
                TestMatrixMultiplication(); passed++; Console.WriteLine("✓ TestMatrixMultiplication PASSED");
            }
            catch (Exception ex) { failed++; Console.WriteLine($"✗ TestMatrixMultiplication FAILED: {ex.Message}"); }

            try
            {
                TestDotProduct(); passed++; Console.WriteLine("✓ TestDotProduct PASSED");
            }
            catch (Exception ex) { failed++; Console.WriteLine($"✗ TestDotProduct FAILED: {ex.Message}"); }

            try
            {
                TestActivationFunctions(); passed++; Console.WriteLine("✓ TestActivationFunctions PASSED");
            }
            catch (Exception ex) { failed++; Console.WriteLine($"✗ TestActivationFunctions FAILED: {ex.Message}"); }

            try
            {
                TestEmptyMatrix(); passed++; Console.WriteLine("✓ TestEmptyMatrix PASSED");
            }
            catch (Exception ex) { failed++; Console.WriteLine($"✗ TestEmptyMatrix FAILED: {ex.Message}"); }

            try
            {
                TestSingleElementMatrix(); passed++; Console.WriteLine("✓ TestSingleElementMatrix PASSED");
            }
            catch (Exception ex) { failed++; Console.WriteLine($"✗ TestSingleElementMatrix FAILED: {ex.Message}"); }

            try
            {
                TestMemoryEfficiency(); passed++; Console.WriteLine("✓ TestMemoryEfficiency PASSED");
            }
            catch (Exception ex) { failed++; Console.WriteLine($"✗ TestMemoryEfficiency FAILED: {ex.Message}"); }

            Console.WriteLine($"\n=== Results: {passed} passed, {failed} failed ===");
            Environment.Exit(failed > 0 ? 1 : 0);
        }

        public void TestMatrixMultiplication()
        {
            var A = new Matrix(3, 4);
            var B = new Matrix(4, 2);
            var C = _backend.Multiply(A, B);

            if (C.Rows != 3 || C.Cols != 2)
                throw new Exception("Matrix multiplication dimensions incorrect");
        }

        public void TestDotProduct()
        {
            // Two column vectors: [1,2,3,4,5]^T and [2,3,4,5,6]^T
            // Dot product = 1*2 + 2*3 + 3*4 + 4*5 + 5*6 = 70
            var A = new Matrix(new float[] { 1, 2, 3, 4, 5 }, 5, 1);
            var B = new Matrix(new float[] { 2, 3, 4, 5, 6 }, 5, 1);
            var result = _backend.DotProduct(A, B);

            float expected = 70f;
            if (Math.Abs(result[0, 0] - expected) > 1e-6)
                throw new Exception($"Dot product incorrect: {result[0, 0]} vs {expected}");
        }

        public void TestActivationFunctions()
        {
            var input = new Matrix(new float[] { -1f, 0f, 1f }, 3, 1);

            // ReLU
            var relu = _backend.ApplyActivation(input, "relu");
            if (Math.Abs(relu[0, 0]) > 1e-6 || Math.Abs(relu[1, 0] - 0f) > 1e-6 || Math.Abs(relu[2, 0] - 1f) > 1e-6)
                throw new Exception("ReLU activation incorrect");

            // Sigmoid
            var sigmoid = _backend.ApplyActivation(input, "sigmoid");
            float expectedSigmoid0 = 1f / (1f + (float)Math.Exp(1f));
            float expectedSigmoid1 = 0.5f;
            if (Math.Abs(sigmoid[0, 0] - expectedSigmoid0) > 1e-6)
                throw new Exception($"Sigmoid activation incorrect at index 0");
        }

        public void TestEmptyMatrix()
        {
            var matrix = _backend.CreateEmpty(0, 0);
            if (matrix.Rows != 0 || matrix.Cols != 0)
                throw new Exception("Empty matrix dimensions incorrect");
        }

        public void TestSingleElementMatrix()
        {
            var matrix = _backend.CreateEmpty(1, 1);
            matrix.Data[0] = 42f;
            if (matrix.Data[0] != 42f)
                throw new Exception("Single element matrix incorrect");
        }

        public void TestMemoryEfficiency()
        {
            var matrix = _backend.CreateEmpty(1000, 1000);
            if (matrix.Data.Length != 1000000)
                throw new Exception("Memory allocation incorrect");
        }
    }
}
