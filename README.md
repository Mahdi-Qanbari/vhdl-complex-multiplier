# Resource-optimized complex multiplier for Zynq-7020

[![CI](https://github.com/Mahdi-Qanbari/vhdl-complex-multiplier/actions/workflows/test.yml/badge.svg)](https://github.com/Mahdi-Qanbari/vhdl-complex-multiplier/actions/workflows/test.yml)

Pipelined VHDL-2008 complex multipliers for 8-bit signed inputs, verified with
[cocotb](https://www.cocotb.org/) + GHDL and implemented in Vivado for the
Zynq-7020 (`xc7z020clg400-1`, MYIR Z-turn board).

**Result: 4 → 3 DSP48E1 per complex multiply (−25 %) and 257 → 309 MHz (+20 %).
Along the way, the testbench found a corner-case overflow in the common
16-bit-output design, which is fixed at zero hardware cost.**

| | 4-mult (textbook) | **3-mult (this design)** |
|---|---|---|
| DSP48E1 | 4 | **3** |
| LUT / FF | 0 / 3 | 0 / 37 |
| Fmax | 256.6 MHz | **308.7 MHz** |
| Latency | 3 cycles | 5 cycles |
| Throughput | 1 / clock | 1 / clock |
| Complex multipliers per device (220 DSPs) | 55 | **73** |

## Architecture

For (ar + j·ai)(br + j·bi), the 3-multiplier form shares one product:

```
common = bi·(ar − ai)
real   = ar·(br − bi) + common     = ar·br − ai·bi
imag   = ai·(br + bi) + common     = ar·bi + ai·br
```

Each product has the shape `(D ± A) · B + C`, which is exactly the DSP48E1
datapath (pre-adder → multiplier → post-adder). The extra adders therefore
sit inside the DSP slices, not in LUTs. The pipeline follows the slice registers:

```
            stage 1   stage 2     stage 3      stage 4        stage 5
common:     inputs -> ar - ai  -> ·bi        -> common (P) --+
real:       inputs -> delay    -> br - bi    -> ·ar (M)   --> + common -> real
imag:       inputs -> delay    -> br + bi    -> ·ai (M)   --> + common -> imag
```

The shared product is computed one stage early, so it meets the other two
products at the post-adder with no extra delay line. Only the valid pipeline
is reset; the data registers are not, so the tool can pack them into the DSP slices.

Three designs, same interface (`in_valid`/`out_valid`, synchronous `rst`):
`cmul_4m` (textbook, latency 3), `cmul_4m_nopipe` (no product register,
latency 2) and `cmul_3m` (latency 5).

## The bug: one overflowing input out of 2³²

With 8-bit inputs and a 16-bit output, all inputs at −128 give

    imag = (−128)(−128) + (−128)(−128) = 32768   >   32767 (16-bit max)

so the output wraps to **−32768**. It is the only failing input. The sum of
two N×N products needs **2N + 1** bits, not 2N.

- **20,000 random vectors pass** on the broken design (hit probability 2⁻³²).
- A directed **edge-value cross product** ({−128, −127, −1, 0, 1, 127} on all
  four inputs, 1296 vectors) finds it immediately:

```
(-128, -128, -128, -128) -> imag: got -32768, expected 32768 (overflows signed 16-bit)
TESTS=6 PASS=4 FAIL=2
```

**Fix:** widen the output to 17 bits. It costs 0 DSPs, 0 LUTs and 0 FFs, because
the DSP48E1 accumulator is 48 bits wide. It is the only fix that is exact for
every input. Saturation adds logic and is off by one LSB, and forbidding −128
pushes a constraint onto every upstream block.

```diff
-    G_OUT_WIDTH : positive := 16
+    G_OUT_WIDTH : positive := 17  -- 2*G_IN_WIDTH + 1
```

## Verification

- **Exact Python reference model**, not wrapped to the output width, so an
  overflow shows up as a mismatch.
- **Cycle-accurate scoreboard:** value, order and exact latency of every result.
- **6 tests:** known values, the −128 corner, the 1296-vector cross product,
  20,000 random vectors (back to back and with gaps), latency, reset mid-stream.
- **Mutation check:** 7 injected bugs (sign swap, wrong cross term, 8-bit
  pre-adder, misaligned shared product, short valid pipeline, ignored reset,
  fix reverted). All are caught.
- **CI** runs all of this on every push. `make bug` makes sure the 16-bit
  configuration keeps failing, and for the right reason.

## Results

Vivado 2022.1, out-of-context place and route, 2.5 ns constraint.
Data: [results/results.csv](results/results.csv), reports: [syn/reports/](syn/reports/).

| Design | Out bits | DSP | LUT | FF | Latency | Fmax (MHz) | Exact at −128 |
|---|---|---|---|---|---|---|---|
| 4-mult | 16 | 4 | 0 | 3 | 3 | 256.6 | ✗ |
| 4-mult | 17 | 4 | 0 | 3 | 3 | 256.6 | ✓ |
| 4-mult, no product reg | 17 | 4 | 2 | 2 | 2 | 175.7 | ✓ |
| 3-mult | 16 | 3 | 0 | 37 | 5 | 314.3 | ✗ |
| **3-mult** | **17** | **3** | **0** | **37** | **5** | **308.7** | **✓** |

What limits the speed (from the critical-path reports):

- **3-mult:** the shared product travels from one DSP slice to the other two through
  1.02 ns of fabric routing. Registering the C port (CREG) should help, at +1 cycle of latency.
- **4-mult:** two post-adders are chained in one cycle through the DSP cascade.
  A P register in the first slice should help, at +1 cycle of latency.
- **No product register:** multiply and two additions in one cycle. This is why
  `cmul_4m` has a product register (+46 % Fmax).

Note: with default settings, Vivado built the 4-multiplier design in LUTs
(0 DSP, 325 LUT, 186 MHz, see
[run 1](results/run1_default_inference_vivado2022.1.csv)). The 4-multiplier
designs therefore use `use_dsp = "yes"` for a fair comparison.

## Takeaways

- A sum of two N×N products needs 2N + 1 bits. The worst case is the most
  negative value.
- Random testing does not replace corner testing.
- Compare against exact maths, not a bit-true copy of the RTL.
- Check the utilization report: the tool may not build what you intended.

## Run it

Needs GHDL and `pip install -r requirements.txt` (cocotb 2.x).

```sh
make all-duts                  # all tests, all three designs
make DUT=cmul_3m OUT_WIDTH=16  # 16-bit configuration: fails on the -128 corner
make bug                       # checks that failure; writes docs/overflow_failure.log
./tools/mutation_check.sh      # 7 injected bugs, all must be caught
```

Vivado (no board needed):

```sh
vivado -mode batch -source syn/run_vivado.tcl
python syn/collect_results.py
```

## Files

```
rtl/        cmul_4m.vhd, cmul_4m_nopipe.vhd, cmul_3m.vhd, cmul_pkg.vhd
tests/      cocotb tests + Python reference model
tools/      mutation check
syn/        Vivado script, constraint, report parser, reports
results/    result tables (CSV)
docs/       log of the 16-bit failure
```

## Limitations

- Not yet pipelined to the DSP48E1 limit (≈ 464 MHz). Each configuration was
  placed and routed once.
- Tested with 8-bit inputs only. No on-board test.

## Related

[vhdl-axis-fifo-cocotb](https://github.com/Mahdi-Qanbari/vhdl-axis-fifo-cocotb):
AXI4-Stream FIFO with the same verification approach.

## License

MIT, see [LICENSE](LICENSE).
