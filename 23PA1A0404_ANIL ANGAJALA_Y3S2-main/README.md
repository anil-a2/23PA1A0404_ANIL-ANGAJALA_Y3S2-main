![Static Timing Analysis](https://img.shields.io/badge/Static_Timing_Analysis-Synopsys_PrimeTime-blue?style=for-the-badge&logo=synopsys)
![Logic Synthesis](https://img.shields.io/badge/Logic_Synthesis-Design_Compiler-orange?style=for-the-badge&logo=synopsys)
![Verilog](https://img.shields.io/badge/Hardware_Description-Verilog_IEEE_1364-success?style=for-the-badge)

# 📌 Experiment 5 — Talking to the SoC: AXI-Lite Slave Register File

## 📖 Project Overview

This repository contains the complete RTL design, verification, synthesis, and Static Timing Analysis (STA) for a standard **AXI4-Lite Slave Peripheral**. The module exposes a memory-mapped space consisting of four 32-bit internal registers. 

This project explores the fundamental tradeoffs of micro-architectural pipelining to achieve timing closure. It implements two distinct architectural variants:
* **Baseline Architecture:** Features a standard 2-cycle execution path where read transactions evaluate an unbuffered combinational 4:1 multiplexer tree directly into the output register.
* **Pipelined Architecture (Structural Cut):** Introduces a dedicated hardware pipeline stage (`pipe_awaddr`, `pipe_wdata`, `rdata_pipe_reg`). By executing a "Structural Register Cut", the asynchronous AXI bus arrivals are decoupled from the core combinational decode matrix, trading a single cycle of latency for significantly optimized timing performance.

Both designs are systematically synthesized and analyzed under standard **10.0 ns (100 MHz)** and aggressive **8.0 ns (125 MHz)** clock constraints using the Synopsys SAED 32nm educational technology library.

---

## ⚙️ Functional Specifications & Interface

The peripheral implements a strict subset of the AXI4-Lite protocol. To maintain micro-architectural simplicity and strict compliance, the design adheres to single-beat non-burst transfers and enforces zero transaction reordering.

### Address Memory Map Configuration
* **`REG0` (Offset `0x00`):** Control Register (Read/Write)
* **`REG1` (Offset `0x04`):** Configuration Register (Read/Write)
* **`REG2` (Offset `0x08`):** Status Register (Read/Write)
* **`REG3` (Offset `0x0C`):** Debug/Status Register (Read/Write)

*Note: Access to unmapped address spaces (e.g., `0x10`) safely returns `32'h00000000` while maintaining a compliant `OKAY (2'b00)` AXI response.*

---

## 🖼️ Architectural Visuals & Verification Evidence

*(Note: The following images are generated directly from the Design Compiler schematic viewer and EDA logic simulator).*

### 1. Structural RTL Schematics
**Baseline Architecture Schematic:**
><img width="1920" height="1080" alt="image" src="https://github.com/user-attachments/assets/fe9eb9dd-7ba6-49d2-a0de-fe40d887f226" />


**Pipelined Architecture Schematic (Notice the explicit register boundary cut):**
> ![Pipelined Schematic](Sim/Schematics/Schematic_pipe.png)

### 2. Functional Verification Waveforms
The testbench validates continuous read/write handshakes, overwrite persistence, and unmapped address safety bounds.

**Pipelined Read Transaction (Showing the 3-cycle ARVALID → RVALID latency):**
> ![Pipelined Waveform](Sim/Waveforms/wave_pipe.png)

### 3. Scoreboard Simulation Console Logs
> ![Terminal Output](Sim/Terminal_Outputs/terminal_pipe.png)

---

## 📊 Master Performance Comparison Matrix

Data directly extracted from Synopsys Design Compiler Area and Timing (QoR) reports using the `saed32rvt_ss0p95v125c` library.

| ALU Version | Clock Period | WNS Setup Slack | Meets Timing? | Total Area (µm²) | Comb. Area | Seq. Area |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Baseline** | 10.0 ns | **+7.42 ns** | ✅ Yes | 2144.721 | 796.741 | 1347.979 |
| **Pipelined** | 10.0 ns | **+7.53 ns** | ✅ Yes | 2193.262 | 755.824 | 1437.438 |
| **Baseline** | 8.0 ns | **+6.42 ns** | ✅ Yes | 2144.721 | 796.741 | 1347.979 |
| **Pipelined** | 8.0 ns | **+6.53 ns** | ✅ Yes | 2193.262 | 755.824 | 1437.438 |

---

## 📝 Analysis & Engineering Discussion

### 1. Timing Performance & Slack Interpretations
The introduction of the structural register cut successfully improved the critical path execution speed. At 100 MHz (10.0 ns), the Setup Worst Negative Slack (WNS) mathematically improved by **110 picoseconds** (from `+7.42 ns` to `+7.53 ns`). 

When scaling the clock constraint down to 8.0 ns, both designs dynamically adapted. Because external I/O delays scaled down concurrently, the slack margin safely adjusted by exactly 1.0 ns, proving the robustness of the structural logic boundaries.

### 2. Physical Area Trade-Off Evaluation
When evaluating total cell area metrics, the physical overhead of the pipeline cut is remarkably low:
* The **Sequential Area** increased from `1347.97` to `1437.43` µm² to account for the newly inserted 32-bit D-Flip-Flops (`pipe_awaddr_reg`, etc.).
* However, the **Combinational Area** actually *decreased* from `796.74` to `755.82` µm². By decoupling the massive read-multiplexer from the external port constraints, Design Compiler was able to optimize and cluster the combinational logic far more efficiently.
* **Net Result:** The total chip footprint increased by a mere **2.26%** (`2193.26` vs `2144.72`), an incredibly cheap trade-off for enhanced high-frequency stability.

### 3. Critical Path Bottleneck Shift
* **Baseline Critical Path (Delay: 2.53 ns):** The original design was bounded by a heavy read-path combinational chain. It originated at the `rst_n` pin, passed through 6 consecutive logic gates (`NAND2` → `AND2` → `AND3` → `NBUFF` → `AO222` → `AO221`), and finally terminated at the `s_axi_rdata_reg` setup pin.
* **Pipelined Critical Path (Delay: 1.42 ns):** The register cut successfully destroyed the old read-path bottleneck. The new critical path is vastly shorter. It originates at the `s_axi_wvalid` input port and terminates instantly at the newly inserted `pipe_awaddr_reg[2]` boundary register.

### 4. Protocol Impact & Architectural Takeaways
Shifting to the pipelined variant introduces an invariant **1-cycle latency penalty** for read transactions (ARVALID to RVALID). 

However, because the AXI4-Lite protocol relies on decoupled, elastic `VALID`/`READY` handshaking mechanisms, the system bus absorbs this extra cycle completely transparently. The master initiator simply waits an extra clock tick for `RVALID` to go HIGH. This experiment demonstrates a core tenet of SoC design: leveraging protocol elasticity to seamlessly trade minor latency penalties for major physical timing margin (STA) improvements.
