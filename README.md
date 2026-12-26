# Resource-optimized complex multiplier for Zynq-7020

[![CI](https://github.com/Mahdi-Qanbari/vhdl-complex-multiplier/actions/workflows/test.yml/badge.svg)](https://github.com/Mahdi-Qanbari/vhdl-complex-multiplier/actions/workflows/test.yml)

**4 → 3 DSP48E1 per complex multiply, plus a corner-case overflow found by verification and fixed.**

Two fully pipelined VHDL-2008 complex multipliers for 8-bit signed inputs: the
textbook 4-multiplier design, and a 3-multiplier design shaped for the DSP48E1
slice. Both are verified by one self-checking [cocotb](https://www.cocotb.org/)
testbench under GHDL and implemented out-of-context in Vivado for the Zynq-7020
(`xc7z020clg400-1`) on the MYIR Z-turn board.

| | |
|---|---|
| **Problem** | A complex multiply normally costs 4 DSP slices. DSPs are often the resource that limits how many FFT butterflies, mixers or beamforming channels fit in a device. Also, a widely shared reference design ([fpgatek.com](https://fpgatek.com)) with 8-bit inputs and 16-bit outputs has an overflow that ordinary random testing will not find. |
| **Solution** | A 3-multiplier architecture whose every product maps onto one DSP48E1 (pre-adder → multiplier → post-adder), pipelined to the slice's internal registers. Output width set by bit-growth analysis to 2N + 1 = 17 bits. |
| **Verification** | A Python reference model at full precision, directed corner tests, a 1296-vector edge-value cross product, 20,000 random vectors with a cycle-accurate scoreboard, and a mutation check (7 injected bugs, all caught), all running in CI. |
| **Outcome** | Measured on `xc7z020clg400-1`: **4 → 3 DSP48E1 (−25 %) and 257 → 309 MHz (+20 %)**, 0 LUTs, one result per clock, for +2 cycles of latency. That fits 73 instead of 55 complex multipliers into the device's 220 DSPs. The 16-bit overflow at (−128, −128, −128, −128) is reproduced by a failing test and fixed at zero hardware cost. |

> **Status:** RTL, verification, CI and Vivado results are done (see [Results](#6-results)).
> Open items are in [TODO.md](TODO.md).

---

## 1. Requirements

| Item | Requirement |
|---|---|
| Function | (ar + j·ai)(br + j·bi) = pr + j·pi, signed two's complement |
| Input width | 8 bits per component (generic `G_IN_WIDTH`) |
| Output width | exact for **every** input (generic `G_OUT_WIDTH`, default 17) |
| Throughput | one new input per clock, no stalls |
| Latency | fixed and documented: 3 cycles (`cmul_4m`), 2 (`cmul_4m_nopipe`), 5 (`cmul_3m`) |
| Interface | `in_valid` / `out_valid` travel with the data; synchronous active-high `rst` clears the valid pipeline |
| Target | Xilinx Zynq-7020, speed grade −1, DSP48E1 slices |

## 2. Architecture

### 2.1 Arithmetic

| | `cmul_4m` (textbook) | `cmul_3m` (shared product) |
|---|---|---|
| shared term | — | `common = bi·(ar − ai)` |
| real | `ar·br − ai·bi` | `ar·(br − bi) + common` |
| imag | `ar·bi + ai·br` | `ai·(br + bi) + common` |
| multipliers | 4 | **3** |
| pre-adders | 0 | 3 (9-bit) |
| latency | 3 cycles | 5 cycles |

Expanding the 3-multiplier form gives the textbook one, e.g.
`ar·br − ar·bi + bi·ar − bi·ai = ar·br − ai·bi`.

A third variant, **`cmul_4m_nopipe`**, is the textbook design without the
product register: multiply and add happen in the same cycle (latency 2). It
shows what the extra pipeline stage in `cmul_4m` buys in Fmax.

### 2.2 Mapping onto the DSP48E1

The 3-multiplier form is chosen so that each product has the shape
`(D ± A) · B + C`, which is exactly the DSP48E1 datapath: 25-bit pre-adder,
25 × 18 multiplier, 48-bit post-adder. All the extra adders of the Gauss trick
therefore land inside the DSP slices instead of in fabric LUTs.

```
cmul_4m   stage 1        stage 2              stage 3
          inputs  -->    ar·br  ai·bi   -->   real = rr - ii
                         ar·bi  ai·br         imag = ri + ir

cmul_3m   stage 1   stage 2      stage 3        stage 4         stage 5
common:   inputs -> ar - ai  ->  ·bi         -> common (P) --+
real:     inputs -> delay    ->  br - bi     -> ·ar  (M)  --> + common -> real
imag:     inputs -> delay    ->  br + bi     -> ·ai  (M)  --> + common -> imag
            A/D reg   AD reg       M reg          P reg
```

### 2.3 Design decisions

- **Pipeline depth matches the slice registers** (A/D → AD → M → P). Every
  stage can be absorbed into the DSP48E1, so the critical path stays inside the
  hard block and fabric registers are not needed.
- **The common product is computed one stage early.** It leaves its DSP at
  stage 4, exactly when the real/imag products leave their M registers, so it
  meets them at the post-adder (C port) without an extra fabric delay line.
  The real/imag inputs get one extra input register to stay aligned.
- **Datapath registers have no reset**; only the valid pipeline is reset.
  DSP48E1 internal registers support only a synchronous reset. Not resetting
  the data lets the tools pack them freely, and `out_valid` guarantees that
  stale data is never presented.
- **Full precision internally.** All products and sums are 2N + 1 bits. Only
  the output port is narrowed ([rtl/cmul_pkg.vhd](rtl/cmul_pkg.vhd)), using
  two's-complement wrap. This is exactly what a narrower adder or register does
  in hardware, so the 16-bit configuration behaves like the reference design.

## 3. The problem found: overflow at one input out of 2³²

Bit-growth analysis for N-bit signed inputs:

- one product `x·y` needs 2N bits, with one exception: (−2^(N−1))² = +2^(2N−2)
  only just fits.
- **real** = `ar·br − ai·bi` has maximum magnitude 2^(2N−2) + 2^(N−1)(2^(N−1) − 1) < 2^(2N−1), so it **fits in 2N bits**.
- **imag** = `ar·bi + ai·br` reaches 2 · 2^(2N−2) = 2^(2N−1) when both products
  are at their positive maximum. That is **one above the 2N-bit maximum**.

For N = 8 with all four inputs at −128:

    imag = (−128)(−128) + (−128)(−128) = 16384 + 16384 = 32768   >   32767

so a 16-bit output wraps to **−32768**. This is the **only** failing input
(ar = bi = −128 and ai = br = −128 are both required), which makes it a
textbook corner case:

- a uniformly random test hits it with probability **2⁻³²** per vector. In this
  suite, **20,000 random vectors pass on the broken design**.
- a directed **edge-value cross product** (every combination of {−128, −127, −1,
  0, 1, 127} on all four inputs, 6⁴ = 1296 vectors) finds it immediately and
  reports exactly one mismatch.

Failing run, reproduced by `make bug` ([docs/overflow_failure.log](docs/overflow_failure.log)):

```
===== cmul_3m, OUT_WIDTH=16 =====
240.00ns ERROR    cocotb.cmul_3m    (-128, -128, -128, -128) -> imag: got -32768, expected 32768 (overflows signed 16-bit)
test_cmul.test_known_values  PASS
test_cmul.test_overflow_corner  FAIL
test_cmul.test_corner_cross_product  FAIL
test_cmul.test_random_stream  PASS
test_cmul.test_latency  PASS
test_cmul.test_reset_midstream  PASS
TESTS=6 PASS=4 FAIL=2 SKIP=0
```

Both architectures fail the same way: the overflow belongs to the
specification, not to one implementation.

## 4. The solution

Options considered:

| Option | Exact? | Hardware cost | Impact on the system |
|---|---|---|---|
| **Widen output to 2N + 1 = 17 bits** (chosen) | yes | none in the DSP (48-bit P register) | +1 bit on the downstream bus |
| Saturate to 16 bits | 1 LSB error at one point | comparator + mux in LUTs, may lengthen the output path | interface unchanged |
| Symmetric input range (forbid −128) | yes | none here | puts a constraint on every upstream block; must be enforced |
| Drop 1 LSB (scale by ½) | no, loses precision everywhere | none | common in FFT stage scaling, wrong default for a generic block |

Widening is the only option that is exact for every input at no DSP cost. It
leaves the precision trade-off to the system designer, who can still saturate
or scale later.

```diff
-    G_OUT_WIDTH : positive := 16
+    G_OUT_WIDTH : positive := 17  -- 2*G_IN_WIDTH + 1: holds every product, incl. -128 corner
```

After the fix, all 6 tests pass on all three designs. `make bug` stays in CI as a
regression guard: it requires the 16-bit configuration to **fail, and to fail
for the overflow reason**, so the test can never quietly stop detecting it.

## 5. Verification strategy

```mermaid
flowchart LR
    MODEL["Python reference<br/>exact integers"] --> SB["Scoreboard<br/>value + order + latency"]
    STIM["Stimulus<br/>directed / corners / random / reset"] --> DUT["DUT under GHDL<br/>cmul_4m or cmul_3m"]
    STIM --> MODEL
    DUT --> SB
    SB --> RES["pass / fail"]
    MUT["Mutation check<br/>7 injected bugs"] --> DUT
    CI["GitHub Actions"] --> STIM
    CI --> MUT
```

- **Reference model at full precision** ([tests/cmul_model.py](tests/cmul_model.py)).
  The DUT output is compared with the exact mathematical result and is *not*
  wrapped to the output width, so an overflow becomes a mismatch instead of a
  matching wrong answer.
- **Cycle-accurate scoreboard.** Every result is checked for value, order and
  exact latency. Missing or extra `out_valid` pulses are errors.
- **Width-agnostic tests.** The output width is read from the DUT port, so one
  test file covers both the 16-bit and the 17-bit configuration.

| Test | Purpose |
|---|---|
| `test_known_values` | Hand-checked products, e.g. (1+j)(1−j) = 2, j·j = −1 |
| `test_overflow_corner` | All inputs −128: imag must be +32768 |
| `test_corner_cross_product` | All 1296 combinations of edge values |
| `test_random_stream` | 20,000 random vectors, back-to-back and with random input gaps |
| `test_latency` | A single input comes out exactly once, after exactly 3 or 5 cycles |
| `test_reset_midstream` | Reset drops in-flight results; none leak out afterwards |

**Mutation check** ([tools/mutation_check.sh](tools/mutation_check.sh)) tests the
testbench. Each mutant must make at least one test fail. **Result: 7/7 caught.**

| Mutant | Injected bug |
|---|---|
| 4m-real-sign-swapped | `p_rr + p_ii` instead of `p_rr − p_ii` |
| 4m-wrong-cross-term | `ai·bi` instead of `ai·br` |
| 4m-reset-ignored | reset does not clear the valid pipeline |
| 3m-preadder-8-bit | `br + bi` added in 8 bits, so the carry is lost |
| 3m-common-not-delay-matched | shared product taken one stage too early |
| 3m-valid-pipe-short | `out_valid` one cycle early |
| 3m-fix-reverted-16-bit | output back to 16 bits |

**CI** ([.github/workflows/test.yml](.github/workflows/test.yml)) runs all three
designs, the expected-failure check and the mutation check on every push.

## 6. Results

Vivado 2022.1, out-of-context synthesis + place and route, Zynq-7020
`xc7z020clg400-1` (220 DSP48E1, 53,200 LUTs, 106,400 FFs), clock constrained to
2.5 ns. Raw data: [results/results.csv](results/results.csv), reports in
[syn/reports/](syn/reports/).

### 6.1 Final comparison (all designs in DSP48E1)

| Design | Out bits | DSP48E1 | LUT | FF | Latency (cycles) | Fmax (MHz) | Exact at −128 corner |
|---|---|---|---|---|---|---|---|
| 4-mult | 16 | 4 | 0 | 3 | 3 | 256.6 | ✗ |
| 4-mult | 17 | 4 | 0 | 3 | 3 | 256.6 | ✓ |
| 4-mult, no product reg | 17 | 4 | 2 | 2 | 2 | 175.7 | ✓ |
| 3-mult | 16 | 3 | 0 | 37 | 5 | 314.3 | ✗ |
| **3-mult (final)** | **17** | **3** | **0** | **37** | **5** | **308.7** | **✓** |

**Headline: 4-mult vs 3-mult, both at 17 bits**

| Metric | 4-mult | 3-mult | Change |
|---|---|---|---|
| DSP48E1 | 4 | 3 | **−25 %** |
| Complex multipliers per Zynq-7020 (220 DSPs) | 55 | 73 | **+33 %** |
| Fmax | 256.6 MHz | 308.7 MHz | **+20 %** |
| LUT | 0 | 0 | — |
| FF | 3 | 37 | +34 (0.03 % of the device) |
| Latency | 3 cycles | 5 cycles | +2 cycles |
| Throughput | 1 / clock | 1 / clock | — |

The 3-multiplier design saves a DSP **and** runs faster. It pays with two
cycles of latency and 34 flip-flops, which go to the valid pipeline and to
input-alignment registers that do not fit into the slices' own input
registers. For a streaming datapath such as an FFT or a mixer, that is almost
always the right trade.

**The overflow fix is free.** 16 → 17 output bits costs 0 DSPs, 0 LUTs and 0 FFs
in both architectures. The DSP48E1 P register is 48 bits wide, so the extra bit
already exists inside the slice.

### 6.2 What limits each design (from `critical_paths.rpt`)

| Design | Critical path | Why it is slow | Next step |
|---|---|---|---|
| 4-mult | product register of one slice → its post-adder → `PCOUT` → `PCIN` → post-adder of the next slice → P register, 2.41 ns inside the DSPs | Vivado chains the two products through the dedicated cascade, but the first slice has no P register, so the signal passes through **two** post-adders in one clock | add a P register to the first slice (latency 4) |
| 4-mult, no product reg | input register → multiplier → post-adder → cascade → post-adder → P, 4.21 ns | multiply and two additions in one cycle. Without the M register, the DSP48E1 also has a minimum period of 3.884 ns (257 MHz) | this is why `cmul_4m` has a product register (+46 % Fmax) |
| 3-mult | shared product: P register → **1.02 ns of fabric routing** (fanout to two slices) → C port → post-adder → P | the C port has no input register here, so the route and the post-adder share one cycle | register the C port (CREG), latency 6 |

None of the DSP designs is limited by the DSP48E1 itself. With M and P
registers in use, the pulse-width check allows 2.154 ns (≈ 464 MHz). Both
"next steps" are therefore expected to raise Fmax further. That is unmeasured,
see [Limitations](#10-limitations-and-next-steps).

### 6.3 Earlier finding: Vivado's default inference (run 1)

Raw data: [results/run1_default_inference_vivado2022.1.csv](results/run1_default_inference_vivado2022.1.csv)

| Design | Out bits | DSP48E1 | LUT | FF | Latency (cycles) | Fmax (MHz) |
|---|---|---|---|---|---|---|
| 4-mult (no `use_dsp`) | 17 | **0** | 325 | 142 | 3 | 186.2 |
| 3-mult | 17 | 3 | 0 | 37 | 5 | 308.7 |

Without guidance, Vivado built the 4-multiplier design's four 8 × 8 multipliers
in fabric: 325 LUTs at 186 MHz. The 3-multiplier structure (pre-adder →
multiply → post-adder) matches the DSP48E1 pattern so closely that Vivado
mapped it to DSPs without any hint. For the final comparison, the
4-multiplier designs carry `use_dsp = "yes"` on their products and sums. The
3-multiplier results are identical in both runs.

### 6.4 Method

Fmax = min(1000 / (T − WNS), 1000 / (T − WPWS)) MHz from the routed timing
summary, with T = 2.5 ns. The over-tight constraint makes the slack show the
real limit, and the minimum-period (pulse-width) term covers the DSP48E1 and
clock-buffer limits. Out-of-context mode keeps I/O placement out of the
numbers. Results come from one place-and-route run per configuration, so
differences of a few MHz are within normal tool variation.

## 7. Engineering takeaways

- **Do the width analysis before the RTL.** The "N×N → 2N" rule of thumb holds for a
  real multiply, but a *sum* of two products needs 2N + 1 bits. The worst case
  is the most negative value, where two's complement is asymmetric.
- **Random testing does not replace corner testing.** One failing vector in
  4.3 billion is effectively invisible to random stimulus. Edge values and
  their combinations must be tested on purpose.
- **Compare against exact maths, not a bit-true copy of the RTL.** A model
  that wraps the same way as the hardware would have passed the bug.
- **Verify the verifier.** Mutation testing shows the suite detects real
  classes of bugs: datapath, alignment, control and the overflow itself.
- **Fit the algorithm to the silicon.** The Gauss trick only saves area
  because its extra adders fit into the DSP48E1 pre- and post-adders.
- **Pipeline the cascade, not just the multiplier.** The 4-multiplier design
  was limited by two post-adders chained in one cycle, the 3-multiplier design
  by an unregistered fabric route into the C port. Neither was limited by the
  multiplier itself.
- **Check what the tool actually built.** Run 1 showed 0 DSPs for the
  4-multiplier design: Vivado had moved the small multipliers into LUTs. A
  comparison is only valid once the utilization report confirms the intended
  mapping.

## 8. Reproduce

Requirements: GHDL (VHDL-2008) and `pip install -r requirements.txt` (cocotb 2.x).

```sh
make all-duts                 # all tests, all three designs
make DUT=cmul_4m              # all tests, 4-multiplier design
make DUT=cmul_3m              # all tests, 3-multiplier design
make DUT=cmul_3m OUT_WIDTH=16 # reference-design configuration: fails on the -128 corner
make bug                      # asserts the 16-bit failure and its cause; writes docs/overflow_failure.log
./tools/mutation_check.sh     # 7 injected bugs, all must be caught
```

Implementation needs only Vivado. No board, bitstream or JTAG is involved:

```sh
vivado -mode batch -source syn/run_vivado.tcl   # 5 configurations, xc7z020clg400-1
python syn/collect_results.py                   # results/results.csv + Markdown table
```

## 9. Repository layout

```
rtl/cmul_pkg.vhd          two's-complement wrap helper
rtl/cmul_4m.vhd           4-multiplier design (latency 3)
rtl/cmul_4m_nopipe.vhd    4-multiplier design, no product register (latency 2)
rtl/cmul_3m.vhd           3-multiplier design (latency 5)
tests/cmul_model.py       exact Python reference model
tests/test_cmul.py        cocotb tests and scoreboard
tools/mutation_check.sh   injected-bug check
syn/run_vivado.tcl        out-of-context synthesis + implementation
syn/cmul_ooc.xdc          2.5 ns clock constraint
syn/collect_results.py    Vivado reports -> results/results.csv + table
docs/overflow_failure.log evidence of the 16-bit failure
results/                  Vivado result tables (CSV) per run
TODO.md                   project status by stage
```

## 10. Limitations and next steps

- Both DSP designs are setup-limited well below the DSP48E1 limit (≈ 464 MHz).
  Not yet tried: a P register in the first 4-multiplier slice (latency 4) and
  CREG in the 3-multiplier design (latency 6). Both should raise Fmax. A fair
  final comparison would pipeline both to their best.
- Each configuration was placed and routed once, with no seed or strategy sweep.
- Simulated with `G_IN_WIDTH = 8` only. The bit-growth argument is general, but
  other widths are not yet in the test matrix.
- No on-board test. A next step would be an AXI4-Stream wrapper driven by the
  Zynq PS, comparing results with software on the ARM cores.
- Rounding/saturation output options (for systems that must keep a 16-bit bus)
  are not implemented.

## Related

- [vhdl-axis-fifo-cocotb](https://github.com/Mahdi-Qanbari/vhdl-axis-fifo-cocotb):
  AXI4-Stream FIFO with the same cocotb verification approach (reference
  model, scoreboard, mutation check, CI).

## License

MIT, see [LICENSE](LICENSE).
