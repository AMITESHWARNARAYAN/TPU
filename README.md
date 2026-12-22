# TPU v4-Inspired TensorCore ASIC (SystemVerilog, Sky130A & ASAP7)

A parameterized INT8 weight-stationary systolic-array accelerator inspired by the Google TPU v4 TensorCore, implemented in SystemVerilog, verified with Icarus Verilog and a Python/NumPy reference model, and run through OpenLane 2 (SkyWater 130nm) plus Yosys/OpenROAD synthesis and STA on ASAP7 (7nm FinFET).

![CI](https://github.com/AMITESHWARNARAYAN/TPU/actions/workflows/ci.yml/badge.svg)

## Architecture

The core (`rtl/tpu_v4_exact/`) implements a parameterized `N x N` (default `4 x 4`) matrix-multiply pipeline:

- **Processing Element (`tpu_v4_pe.sv`)**: INT8 signed MAC with 32-bit partial-sum accumulation and double-buffered shadow/active weight registers so new weights can shift in without stalling compute.
- **Systolic Array (`tpu_v4_systolic_array.sv`)**: `N x N` weight-stationary grid with triangular input skew registers (`row i` delayed by `i` cycles) and output de-skew registers (`col j` delayed by `N - 1 - j` cycles) so each output row emerges aligned in `2N - 1` cycles.
- **Unified Buffer & Weight Buffer (`tpu_v4_unified_buffer.sv`, `tpu_v4_weight_buffer.sv`)**: 64-entry dual-port vector buffer for activations/results and a 16-entry weight buffer.
- **Vector Processing Unit (`tpu_v4_vpu.sv`)**: per-column 32-bit bias addition, pass/ReLU/clipped-ReLU activation, right-shift scaling, and INT8 saturation.
- **Top-Level Controller (`tpu_v4_core.sv`)**: FSM driven by four micro-instructions:

| Opcode | Instruction | Purpose |
| :---: | :--- | :--- |
| `0x1` | `LOAD_WEIGHTS` | Streams weights from WB into PE shadow registers, then swaps into active |
| `0x2` | `MATMUL` | Streams activations from UB through the systolic array and writes results back |
| `0x3` | `SET_BIAS` | Loads per-column 32-bit bias registers in the VPU |
| `0x4` | `SET_VPU_CONFIG` | Sets activation mode, shift amount, and clip threshold |

## SkyWater 130nm Layout (OpenLane 2)

| Full Layout (940.76 x 951.48 um) | Signal Routing (met1-met3) | Power Grid (met4-met5) |
| :---: | :---: | :---: |
| ![Full Layout](docs/images/tpu_v4_full_layout.png) | ![Signal Routing](docs/images/tpu_v4_routing.png) | ![Power Grid](docs/images/tpu_v4_power_grid.png) |

## Sky130A Implementation Summary

Hardened with OpenLane 2.3.10 (`Classic` flow, `sky130_fd_sc_hd`, 25 ns / 40 MHz target). Final artifacts are under `openlane/tpu_v4_exact/final/` (`run_tpu_v4_clean`).

| Metric | Result |
| :--- | :--- |
| Die area | 940.76 x 951.48 um (0.895 mm^2) |
| Core area | 929.66 x 927.52 um (0.862 mm^2) |
| Standard cells | 56,599 (3,741 DFF, 17,258 combinational, 16,262 antenna diodes) |
| Fill / tap cells | 60,190 fill + 12,348 tap |
| Routed wirelength / vias | 980.57 mm (980,570 um) / 211,764 vias |
| GDSII size | 70.4 MiB (73,805,920 bytes) |
| Detailed route / Magic / KLayout DRC | 0 / 0 / 0 |
| Netgen LVS / GDS XOR | 0 errors / 0 differences |
| Power grid violations / worst IR drop | 0 / 1.75 mV (0.10%) |
| Setup slack (worst, `max_ss_100C_1v60`) | +3.943 ns (0 violations across all 9 corners) |
| Setup slack (typical, `nom_tt_025C_1v80`) | +10.105 ns (~14.89 ns critical delay, Fmax ~67.1 MHz) |
| Hold slack (worst, `min_ff_n40C_1v95`) | +0.106 ns (0 violations across all 9 corners) |
| Total power (typical @ 40 MHz) | 60.5 mW |
| Antenna violations | 2 nets / 2 pins on `met1` (reduced from 38 / 44) |

### Antenna Repair Notes

The initial run (`GRT_ANTENNA_MARGIN=20`, no heuristic diodes) finished with 38 violating nets (44 pins). Sweeping OpenROAD's `RepairAntennas` margin alone gave 9 violations at margin 50 (1,318 diodes) and 11 at margin 80 (7,037 diodes, where added congestion hurt `met1`/`met2`). Enabling heuristic diode insertion (`threshold=90`), cell padding (`1`), `GRT_ANTENNA_MARGIN=30`, `GRT_ANTENNA_ITERS=20`, and post-GRT repair brought it down to 2 marginal `met1` nets (`net493` P/R 1.40, `sum_out[7]` P/R 1.08) while improving worst-case SS setup slack slightly (+3.938 ns to +3.943 ns) and IR drop (1.77 mV to 1.75 mV). Clearing the final 2 nets would need a custom layer-jump ECO.

## ASAP7 7nm Synthesis & STA Scaling

The same RTL was synthesized with Yosys against ASAP7 7.5T (`TT`, 0.70 V, 25 C) for 4x4, 16x16, and 32x32 arrays and timed in OpenROAD with ideal-clock constraints (1000 ps / 1.0 GHz). This is pre-PnR synthesis + wire-load/RC STA, not a routed 7nm GDS.

| Metric | 4x4 | 16x16 | 32x32 |
| :--- | :---: | :---: | :---: |
| MAC PEs | 16 | 256 | 1,024 |
| Total stdcells (Yosys) | 25,026 | 284,393 | 1,187,169 |
| Cell area | 2,899.7 um^2 | 32,823.7 um^2 | 132,979.4 um^2 |
| Reg-to-reg slack @ 1.0 GHz | +8 ps (MET) | +35 ps (MET) | +10 ps on PE block (MET)* |
| Power @ 1.0 GHz | 27.3 mW | 485 mW | 0.714 mW/PE (~0.73 W PEs only)* |
| Peak throughput | 32 GOPS | 512 GOPS | 2.048 TOPS |
| Wavefront latency (`2N - 1`) | 7 cycles | 31 cycles | 63 cycles |

*\*For 32x32, timing and power were measured on the synthesized `tpu_v4_pe` module extracted from the 32x32 netlist (`synth/asap7_32x32/sta_asap7_pe_1ghz_output.log`), since flat full-chip STA on the unbuffered 1.18M-cell netlist hits massive unbuffered fanout (`rst_n` driving ~79.5k loads and unbuffered Unified Buffer muxing) and exceeds 6 GB RAM during pre-placement buffer repair. Full-chip 32x32 closure requires hierarchical PnR with reset/buffer trees.*

## Running Locally

### Simulation & Golden Model

```bash
python3 scripts/tpu_model.py

mkdir -p sim
iverilog -g2012 -s tb_tpu_v4_exact -o sim/tb_tpu_v4_exact.vvp \
  rtl/tpu_v4_exact/*.sv tb/tb_tpu_v4_exact.sv
vvp sim/tb_tpu_v4_exact.vvp
```

The self-checking testbench loads a 4x4 weight matrix and activation matrix, executes `LOAD_WEIGHTS` and `MATMUL`, and checks all 16 outputs written back to the Unified Buffer (`16 Passed, 0 Failed`).

### OpenLane 2 (Sky130A)

Requires Docker and `sky130A` installed under `~/.volare`:

```bash
./run_openlane.sh
```

### Re-rendering Layout Images (KLayout)

```bash
klayout -b -r scripts/render_multi_views.py
```

## Repo Structure

```text
.
├── .github/workflows/ci.yml        # Runs Python model + iverilog testbench on push/PR
├── docs/images/                    # Rendered Sky130A GDSII layout views
├── openlane/tpu_v4_exact/          # OpenLane 2 config, RTL snapshot, final/ outputs
├── rtl/tpu_v4_exact/               # Parameterized SystemVerilog core
├── scripts/                        # Python reference model, OpenLane runner, KLayout renderer
├── synth/
│   ├── asap7/                      # 4x4 ASAP7 netlist, STA scripts, reports
│   ├── asap7_16x16/                # 16x16 ASAP7 netlist, STA script, log
│   └── asap7_32x32/                # 32x32 hierarchical netlist & PE-block 1 GHz STA
└── tb/tb_tpu_v4_exact.sv           # Self-checking testbench
```

## License

Apache 2.0 — see [LICENSE](LICENSE).