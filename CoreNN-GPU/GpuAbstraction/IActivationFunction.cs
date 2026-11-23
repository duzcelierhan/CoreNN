using System;

namespace CoreNN.GpuAbstraction
{
    public interface IActivationFunction
    {
        float Apply(float input);
        float Derivative(float input);
    }

    public interface IActivationFactory
    {
        IActivationFunction Create(string name);
    }
}
