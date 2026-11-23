using CoreNN.GpuTests;

class Program
{
    static void Main(string[] args)
    {
        var tests = new CpuBackendTests();
        tests.RunAllTests();
    }
}
