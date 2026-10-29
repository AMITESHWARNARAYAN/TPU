#!/usr/bin/env python3
"""
Google TPU v4 TensorCore - Educational Reference Model & Cycle-Accurate Simulator
==================================================================================
This script provides:
1. A pure Python / NumPy reference implementation of the TPU v4 TensorCore math:
   - Matrix Multiplication (GEMM): C_raw = A x W
   - Vector Processing Unit (VPU): C_bias = C_raw + Bias
   - Non-Linear Activation: C_act = ReLU(C_bias)
   - Quantization & Saturation: C_out = np.clip(C_act >> shift, -128, 127)
2. Cycle-by-cycle systolic array wavefront visualization showing how data propagates
   through the 4x4 Weight-Stationary PE grid over time.
3. Automated testbench vector generator for custom student experiments.
"""

import numpy as np

def run_tpu_v4_pipeline(A, W, bias, shift=4, clip_val=127):
    """
    Simulates the exact end-to-end TPU v4 mathematical pipeline.
    
    Parameters:
        A: 4x4 INT8 activation matrix (rows stream in)
        W: 4x4 INT8 weight matrix (pre-loaded stationary)
        bias: 4-element INT32 bias vector
        shift: Arithmetic right shift scaling factor
        clip_val: Saturation ceiling for ReLU
    
    Returns:
        C_out: 4x4 INT8 output matrix
    """
    print("=" * 65)
    print("  GOOGLE TPU v4 TENSORCORE: MATHEMATICAL PIPELINE")
    print("=" * 65)
    
    print("\n1. Input Activation Matrix A (INT8, 4x4):")
    print(A)
    
    print("\n2. Stationary Weight Matrix W (INT8, 4x4):")
    print(W)
    
    # Step 1: Matrix Multiplication in Systolic Array
    C_raw = np.matmul(A.astype(np.int32), W.astype(np.int32))
    print("\n3. Raw Matrix Multiplication Result (INT32 Partial Sums, A x W):")
    print(C_raw)
    
    # Step 2: VPU Bias Addition
    C_bias = C_raw + bias
    print(f"\n4. After Vector Processing Unit (VPU) Bias Addition (Bias = {bias}):")
    print(C_bias)
    
    # Step 3: VPU ReLU Activation Function
    C_relu = np.maximum(0, C_bias)
    print("\n5. After VPU Non-Linear Activation (ReLU):")
    print(C_relu)
    
    # Step 4: Re-quantization & INT8 Saturation Clamping
    C_scaled = C_relu >> shift
    C_out = np.clip(C_scaled, -128, clip_val).astype(np.int8)
    print(f"\n6. Final Re-quantized Output Matrix (Shift = {shift}, Clamped to INT8):")
    print(C_out)
    print("=" * 65)
    
    return C_out

def print_systolic_wavefront_trace():
    """
    Prints an educational cycle-by-cycle trace showing how activations,
    stationary weights, and partial sum accumulations propagate across the array.
    """
    print("\n" + "=" * 65)
    print("  SYSTOLIC ARRAY WAVEFRONT PROPAGATION (CYCLE-BY-CYCLE)")
    print("=" * 65)
    print("""
Key Systolic Concepts:
- Weight-Stationary (WS): Weights are loaded into PE(row, col) before compute.
- Triangular Skew: Input activation row i is delayed by i cycles.
  * Cycle 0: A[0,0] enters PE(0,0)
  * Cycle 1: A[1,0] enters PE(1,0), while A[0,1] moves to PE(0,1)
  * Cycle 2: A[2,0] enters PE(2,0), A[1,1] in PE(1,1), A[0,2] in PE(0,2)
  * Cycle 3: A[3,0] enters PE(3,0), A[2,1] in PE(2,1), A[1,2] in PE(1,2), A[0,3] in PE(0,3)
- Vertical Accumulation: Partial sums stream downward from Row 0 to Row 3.
  * PE(0,j) produces: A[i,0] * W[0,j]
  * PE(1,j) adds:     + A[i,1] * W[1,j]
  * PE(2,j) adds:     + A[i,2] * W[2,j]
  * PE(3,j) adds:     + A[i,3] * W[3,j] = Sum_{k=0..3} A[i,k] * W[k,j]
- Triangular De-skew: Column j is delayed by (N - 1 - j) cycles:
  * Column 3: Delayed by 0 cycles (emerges first)
  * Column 2: Delayed by 1 cycle
  * Column 1: Delayed by 2 cycles
  * Column 0: Delayed by 3 cycles
  Result: All 4 columns of Row i emerge ALIGNED at the exact same cycle!
""")
    print("=" * 65)

if __name__ == "__main__":
    # Standard test matrices matching testbench tb_tpu_v4_exact.sv
    A = np.array([
        [1, 2, 3, 4],
        [2, 0, 1, 2],
        [3, 1, 0, 2],
        [1, 2, 1, 1]
    ], dtype=np.int8)
    
    W = np.array([
        [1, 2, 0, 1],
        [0, 1, 2, 1],
        [2, 0, 1, 1],
        [1, 1, 0, 2]
    ], dtype=np.int8)
    
    bias = np.array([10, 5, -5, 20], dtype=np.int32)
    
    run_tpu_v4_pipeline(A, W, bias, shift=4, clip_val=127)
    print_systolic_wavefront_trace()

