cmake_minimum_required(VERSION 3.15)
project(CoreNNGPU LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CUDA_STANDARD 17)
set(CMAKE_CUDA_STANDARD_REQUIRED ON)
set(CMAKE_CUDA_ARCHITECTURES 89)  # RTX 5070 (compute 8.9)

# Find CUDA
find_package(CUDA REQUIRED)

# Include directories
include_directories(
    ${CMAKE_SOURCE_DIR}/include
    ${CUDAToolkit_INCLUDE_DIRS}
)

# CUDA device manager
add_library(cudadevice SHARED
    src/device_manager.cu
    src/device_manager.cuh
)
target_link_libraries(cudadevice ${CUDAToolkit_LIBRARIES})

# CUDA memory management
add_library(cudamemory SHARED
    src/memory_manager.cu
    src/memory_manager.cuh
    src/memory_pool.cu
    src/memory_pool.cuh
)
target_link_libraries(cudamemory ${CUDAToolkit_LIBRARIES})

# CUDA matrix operations
add_library(cudamatrix SHARED
    src/matrix_ops.cu
    src/matrix_ops.cuh
)
target_link_libraries(cudamatrix ${CUDAToolkit_LIBRARIES})

# CUDA activation functions
add_library(cudaactivations SHARED
    src/activation.cu
    src/activation.cuh
)
target_link_libraries(cudaactivations ${CUDAToolkit_LIBRARIES})

# CUDA profiler
add_library(cudaprofiler SHARED
    src/profiler.cu
    src/profiler.cuh
)
target_link_libraries(cudaprofiler ${CUDAToolkit_LIBRARIES})

# CUDA vector operations
add_library(cudavectors SHARED
    src/vector_ops.cu
    src/vector_ops.cuh
)
target_link_libraries(cudavectors ${CUDAToolkit_LIBRARIES})

# Tests
enable_testing()

add_executable(test_device
    tests/test_device.cu
)
target_link_libraries(test_device cudadevice cudamemory cudamatrix cudaprofiler)

add_executable(test_memory
    tests/test_memory.cu
)
target_link_libraries(test_memory cudamemory cudadevice)

add_executable(test_matrix
    tests/test_matrix.cu
)
target_link_libraries(test_matrix cudamatrix cudadevice cudamemory)

add_executable(test_activations
    tests/test_activations.cu
)
target_link_libraries(test_activations cudaactivations cudamemory cudadevice)

add_executable(test_vectors
    tests/test_vectors.cu
)
target_link_libraries(test_vectors cudavectors cudamemory cudadevice)

add_executable(test_performance
    tests/test_performance.cu
)
target_link_libraries(test_performance 
    cudamatrix cudamemory cudadevice 
    cudaactivations cudavectors
    cudaprofiler
)

# Install rules
install(TARGETS cudadevice cudamemory cudamatrix cudaactivations cudaprofiler cudavectors
    LIBRARY DESTINATION lib
    ARCHIVE DESTINATION lib
    RUNTIME DESTINATION bin
)

install(DIRECTORY include/ DESTINATION include)
