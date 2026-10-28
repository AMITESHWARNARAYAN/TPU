# Google TPU v4 TensorCore ASIC (SkyWater SKY130A)

[![Hardware: SystemVerilog](https://img.shields.io/badge/HDL-SystemVerilog-blue.svg)](rtl/tpu_v4_exact/)
[![PDK: SkyWater 130nm](https://img.shields.io/badge/PDK-SkyWater%20SKY130A-brightgreen.svg)](https://github.com/google/skywater-pdk)
[![EDA: OpenLane 2](https://img.shields.io/badge/Flow-OpenLane%202.3.10-orange.svg)](https://github.com/The-OpenROAD-Project/OpenLane)
[![Verification: Passed](https://img.shields.io/badge/Verification-100%25%20Passed-success.svg)](tb/)
[![DRC: 0 Errors](https://img.shields.io/badge/DRC-0%20Errors-brightgreen.svg)](openlane/tpu_v4_exact/final/)
[![LVS: Clean](https://img.shields.io/badge/LVS-Clean%20(100%25)-brightgreen.svg)](openlane/tpu_v4_exact/final/)

A tape-out ready silicon implementation of the **Google TPU v4 TensorCore microarchitecture** targeted to the **SkyWater SKY130A 130nm** open-source process design kit using the OpenLane 2 physical design flow.

The microarchitecture faithful to Google's TPU v4 specification features a **Weight-Stationary (WS)** systolic array with double-buffered weights, hardware triangular skew/deskew registers, integrated Vector Processing Unit (VPU) supporting bias addition, ReLU activation, and INT8 re-quantization, dual-port Unified Buffer (VMEM), stationary Weight Buffer, and a matrix instruction sequencing controller.

---

## Layout Gallery

| Full Chip Layout ($940.76 \times 951.48\ \mu\text{m}$) | Signal Routing Channels (Met1..Met3) | Power Distribution Grid (Met4 & Met5) |
| :---: | :---: | :---: |
| ![Full Chip Layout](docs/images/tpu_v4_full_layout.png) | ![Signal Routing](docs/images/tpu_v4_routing.png) | ![Power Grid](docs/images/tpu_v4_power_grid.png) |

---

## Architectural Highlights

```mermaid
flowchart TD
    subgraph Host_Interface["Host / System Interface"]
        CMD["Instruction Controller (FSM)"]
        UB["Unified Buffer / VMEM (64x32-bit)"]
        WB["Weight Buffer (16x32-bit)"]
    end

    subgraph TensorCore_MXU["Matrix Multiply Unit (MXU)"]
        SKEW["Triangular Input Skew Buffers\n(Row i delayed by i cycles)"]
        GRID["4x4 Weight-Stationary PE Grid\n(Double-Buffered: Shadow + Active)"]
        DESKEW["Triangular Output De-skew Buffers\n(Col j delayed by N-1-j cycles)"]
    end

    subgraph VPU_Block["Vector Processing Unit (VPU)"]
        BIAS["Bias Accumulator (32-bit)"]
        ACT["Activation Engine (Pass / ReLU / Clipped-ReLU)"]
        QUANT["Re-quantization & Saturation (INT8)"]
    end

    WB -->|"Parallel Weight Stream"| GRID
    UB -->|"Activation Vectors"| SKEW
    SKEW -->|"Skewed Wavefront"| GRID
    GRID -->|"Accumulated Partial Sums"| DESKEW
    DESKEW -->|"Time-Aligned Output Vectors"| BIAS
    BIAS --> ACT --> QUANT
    QUANT -->|"Result Vectors (Writeback)"| UB
    CMD -.->|"Control Signals"| GRID
    CMD -.->|"Sequencing & Address Generation"| UB
    CMD -.->|"Weight Loading Sync"| WB
```

### 1. Weight-Stationary (WS) Systolic Dataflow
* Unlike Output-Stationary architectures, weights remain stationary in the PE grid while activations stream horizontally from left to right, and partial sums accumulate vertically downward.
* Column reduction produces $C_{i,j} = \sum_k A_{i,k} \cdot W_{k,j}$.

### 2. Double-Buffered Weight Registers
* Each PE integrates two 8-bit weight registers:
  * `weight_shadow`: Shifts new weights vertically in the background while matrix multiplication executes.
  * `weight_active`: Latches the active weight matrix in a single clock cycle upon `weight_swap`, enabling continuous compute with zero overhead.

### 3. Triangular Skew & De-skew Buffers
* **Input Skew**: Row $i$ is delayed by $i$ cycles ($0, 1, 2, 3$) to create the diagonal wavefront required for 2D systolic computation.
* **Output De-skew**: Column $j$ is delayed by $(N - 1 - j)$ cycles ($3, 2, 1, 0$) so that all 4 columns of the resulting row vector emerge simultaneously in the same clock cycle.

### 4. Vector Processing Unit (VPU)
* **Bias Addition**: Adds 32-bit per-column bias values to incoming partial sums.
* **Non-Linear Activations**: Programmable Pass-Through, standard ReLU, or Clipped ReLU ($[0, \text{clip\_val}]$).
* **Re-quantization**: Arithmetic right-shift scaling (`>>> shift_amount`) and symmetric saturation to signed 8-bit INT8 ($[-128, 127]$).

### 5. Memory Subsystem & Controller
* **Unified Buffer (VMEM)**: Dual-port $64 \times 32$-bit vector memory providing simultaneous host read/write and core streaming/writeback.
* **Weight Buffer**: $16 \times 32$-bit stationary weight store.
* **Matrix Instruction FSM**: Decodes and executes `LOAD_WEIGHTS`, `MATMUL`, `SET_BIAS`, and `SET_VPU_CONFIG`.

---

## Physical Design Signoff Summary

Physical design was completed using OpenLane 2 (flow: `Classic`) with the `sky130_fd_sc_hd` standard cell library.

| Signoff Metric | Value | Status |
| :--- | :--- | :---: |
| **Technology / Process** | SkyWater SKY130A (130nm) | Approved |
| **Standard Cell Library** | `sky130_fd_sc_hd` | Approved |
| **Die Dimensions** | $940.76\ \mu\text{m} \times 951.48\ \mu\text{m}$ | **$0.895\text{ mm}^2$** |
| **Core Dimensions** | $929.66\ \mu\text{m} \times 927.52\ \mu\text{m}$ | **$0.862\text{ mm}^2$** |
| **Standard Cell Count** | **40,759 cells** | Placed |
| **Sequential Elements** | **3,741 DFFs** ($85,483\ \mu\text{m}^2$) | Synthesized |
| **Combinational Cells** | **17,258 cells** ($172,971\ \mu\text{m}^2$) | Synthesized |
| **Fill / Tap Cells** | **74,844 cells** | Legalized |
| **Routed Wire Length** | **$954.81\text{ mm}$** ($954,808\ \mu\text{m}$) | Routed |
| **Routing Vias** | **187,045 vias** | Routed |
| **Magic DRC Violations** | **0 errors** (`COUNT: 0`) | **PASSED** ✅ |
| **KLayout DRC Violations** | **0 errors** | **PASSED** ✅ |
| **Netgen LVS Net / Pin Differences** | **0 differences** (100% matched) | **PASSED** ✅ |
| **GDS XOR Differences** | **0 differences** (Magic GDS $\equiv$ KLayout GDS) | **PASSED** ✅ |
| **Worst-case Setup Slack (WNS)** | **+3.938 ns** (Slowest corner: $100^\circ\text{C}, 1.60\text{V}$) | **MET** ✅ |
| **Typical Setup Slack (WNS)** | **+10.276 ns** (Typical corner: $25^\circ\text{C}, 1.80\text{V}$) | **MET** ✅ |
| **Worst-case Hold Slack (WNS)** | **+0.107 ns** (Fastest corner: $-40^\circ\text{C}, 1.95\text{V}$) | **MET** ✅ |
| **Total Power Consumption** | **$59.5\text{ mW}$** (Typical corner) | Evaluated |
| **Worst-case IR Drop** | **$1.77\text{ mV}$** ($0.10\%$ drop) | Evaluated |

---

## Repository Structure

```text
.
├── docs/
│   └── images/                     # Rendered chip layout PNGs
│       ├── tpu_v4_full_layout.png  # Full die view with routing
│       ├── tpu_v4_power_grid.png   # Met4 & Met5 power straps
│       └── tpu_v4_routing.png      # Met1..Met3 signal channels
├── openlane/
│   └── tpu_v4_exact/
│       ├── config.json             # OpenLane 2 configuration
│       ├── src/                    # Hardened SystemVerilog sources
│       └── final/                  # Tape-out deliverables
│           ├── gds/tpu_v4_core.gds # 63 MB final GDSII stream
│           ├── lef/tpu_v4_core.lef # Abstract LEF
│           ├── def/tpu_v4_core.def # Routed DEF layout
│           ├── spice/              # Extracted SPICE netlist
│           ├── sdc/                # Design constraints
│           ├── metrics.json        # Comprehensive physical metrics
│           └── metrics.csv         # Signoff metrics CSV
├── rtl/
│   └── tpu_v4_exact/               # SystemVerilog RTL modules
│       ├── tpu_v4_pe.sv            # Double-buffered Weight-Stationary PE
│       ├── tpu_v4_systolic_array.sv# 4x4 array with skew/deskew
│       ├── tpu_v4_vpu.sv           # Vector Processing Unit
│       ├── tpu_v4_unified_buffer.sv# Dual-port activation memory
│       ├── tpu_v4_weight_buffer.sv # Stationary weight buffer
│       └── tpu_v4_core.sv          # Top-level TensorCore integration
├── scripts/
│   ├── render_multi_views.py       # Headless KLayout layer renderer
│   ├── render_png.py               # Single-image layout renderer
│   └── run_openlane.sh             # Docker OpenLane execution wrapper
├── synth/
│   ├── tpu_v4_exact_synth.ys       # Yosys synthesis script
│   ├── tpu_v4_core_netlist.v       # Gate-level mapped netlist
│   ├── tpu_v4_pre_mapping_stat.txt # Pre-mapping stats
│   └── tpu_v4_post_mapping_stat.txt# Post-mapping cell breakdown
└── tb/
    └── tb_tpu_v4_exact.sv          # Self-checking matrix testbench
```

---

## Quickstart & Reproduction

### 1. Verification (Simulation)
Prerequisites: `iverilog` (v12+) and `vvp`.

```bash
# Compile and run matrix multiplication verification
iverilog -g2012 -s tb_tpu_v4_exact -o sim/tb_tpu_v4_exact.vvp \
  rtl/tpu_v4_exact/*.sv tb/tb_tpu_v4_exact.sv

vvp sim/tb_tpu_v4_exact.vvp
```

Expected output:
```text
================ Verifying Result Matrix C ================
Row 0: [ 5  8  4  7 ] (Expected: [5, 8, 4, 7])
Row 1: [ 6  3  3  4 ] (Expected: [6, 3, 3, 4])
Row 2: [ 5  8  8  3 ] (Expected: [5, 8, 8, 3])
Row 3: [ 4  3  3  6 ] (Expected: [4, 3, 3, 6])
===============================================================
 Matrix Verification Summary: 16 Passed, 0 Failed
===============================================================
ALL TPU v4 TESTS PASSED (100% MATCH)
```

### 2. Gate-Level Synthesis
Prerequisites: `yosys` (v0.40+) and PDK root at `$PDK_ROOT`.

```bash
yosys -s synth/tpu_v4_exact_synth.ys
```

### 3. Physical Design Flow (OpenLane 2 in Docker)
Prerequisites: Docker with `ghcr.io/efabless/openlane2:2.3.10` and SkyWater SKY130A PDK.

```bash
./scripts/run_openlane.sh
```

### 4. Interactive Layout Inspection
Open the final GDSII with KLayout using the official SkyWater layer properties:

```bash
klayout -l $PDK_ROOT/sky130A/libs.tech/klayout/tech/sky130A.lyp \
  openlane/tpu_v4_exact/final/gds/tpu_v4_core.gds
```

To isolate microarchitectural sub-blocks in KLayout:
* Press **`Ctrl + Shift + F`** $\rightarrow$ **Cells / Instances**.
* Enter search query:
  * `*u_mxu*` $\rightarrow$ Highlights the 4×4 Systolic Array.
  * `*u_unified_buffer*` $\rightarrow$ Highlights the Unified Vector Buffer.
  * `*u_vpu*` $\rightarrow$ Highlights the Vector Processing Unit.
  * `*u_weight_buffer*` $\rightarrow$ Highlights the Weight Buffer.

---

## License

This project is licensed under the Apache 2.0 License - see the LICENSE file for details.
