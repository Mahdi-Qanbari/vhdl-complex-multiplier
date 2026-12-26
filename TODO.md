# To-do list by project stage

Target: MYIR Z-turn board, Zynq-7020 `xc7z020clg400-1` (synthesis only, no board needed).

## Stage 1: Setup (this PC)
- [x] 1. Folder structure `rtl/ tests/ tools/ syn/ results/ docs/`
- [x] 2. `Makefile`: `DUT`, `IN_WIDTH`, `OUT_WIDTH`; targets `make`, `make all-duts`, `make bug`

## Stage 2: RTL
- [x] 3. `rtl/cmul_4m.vhd`: 4 multipliers, latency 3
- [x] 4. `rtl/cmul_3m.vhd`: 3 multipliers + pre-adders, latency 5
- [x] 4a. `rtl/cmul_pkg.vhd`: two's-complement `wrap()` for the output port
- [x] 4b. GHDL `--synth` check: both designs synthesize

## Stage 3: Testbench and showing the bug
- [x] 5. `tests/cmul_model.py`: exact Python reference with overflow message
- [x] 6. `tests/test_cmul.py`: 6 tests (known values, −128 corner, 1296 corners, 20k random, latency, reset)
- [x] 7. 16-bit run fails on (−128, −128, −128, −128): imag −32768 vs 32768; log in `docs/overflow_failure.log`
- [x] 8. Commit `fb65635`: designs at 16-bit blog spec, corner tests fail

## Stage 4: Fix and hardening
- [x] 9. Default `G_OUT_WIDTH` = 17 (2N+1): 6/6 tests pass on all three designs
- [x] 10. `make bug`: asserts that 16 bits fails, and fails for the overflow reason
- [x] 11. `tools/mutation_check.sh`: 7/7 injected bugs caught
- [x] 12. Commit `7a16d55`: fix, output widened to 2N+1 = 17 bits, plus mutation check

## Stage 5: Vivado results (other PC, no board)
- [x] 13. `syn/run_vivado.tcl` (default part `xc7z020clg400-1`) + `syn/cmul_ooc.xdc` (2.5 ns)
- [x] 14. `syn/collect_results.py`
- [x] 15. Run 1 (Vivado 2022.1): `results/run1_default_inference_vivado2022.1.csv`
- [x] 16. DSP check. 3-mult = 3 DSP ✓; 4-mult = **0 DSP** (Vivado used LUTs), so `use_dsp = "yes"` was added to `cmul_4m` and `cmul_4m_nopipe`
- [x] 16a. Run 1 table and analysis in `README.md`
- [x] 16b. Run 2 (5 configs): `results/results.csv` + `syn/reports/`; the CSV regenerates identically from the reports; host and paths scrubbed (commit `afd436a`)
- [x] 16c. 4-mult = 4 DSP ✓, 3-mult = 3 DSP ✓; 3-mult is also faster (309 vs 257 MHz); README §6 written
- [x] 16d. Critical paths: 3-mult = shared product P → fabric → C port (confirmed); 4-mult = two post-adders chained through PCOUT→PCIN in one cycle
- [ ] 16e. *(optional)* pipeline both to their best: P reg in the first 4-mult slice (latency 4), CREG in 3-mult (latency 6); rerun Vivado

## Stage 6: Docs and CI
- [x] 17. `README.md`: aim, maths, pipelines, flow, bug story, fix, verification, how to run
- [ ] 18. *(optional)* Link to this repo from the vhdl-axis-fifo-cocotb README
- [x] 19. CI in `.github/workflows/test.yml`: 3 designs, `make bug`, mutation check, results regeneration
- [x] 19a. Moved into its own repo `vhdl-complex-multiplier` (history kept), with `.gitignore`, LICENSE, requirements
- [x] 20. Pushed to github.com/Mahdi-Qanbari/vhdl-complex-multiplier (public); CI passes (4/4 jobs)

## Stage 7: CV
- [ ] 21. CV line (now backed by measurements): "Reduced DSP use from 4 to 3 per complex multiplier (−25 %) while raising Fmax from 257 to 309 MHz on a Zynq-7020, and fixed a corner-case overflow found by a self-checking testbench."
