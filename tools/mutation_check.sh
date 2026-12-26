#!/usr/bin/env bash
# Mutation check: inject known bugs into the RTL and require the tests to FAIL.
# A surviving mutant means the testbench has a blind spot.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# name | design | sed expression applied to rtl/<design>.vhd
mutants=(
  "4m-real-sign-swapped|cmul_4m|s/re3 <= resize(p_rr, C_FULL_W) - resize(p_ii, C_FULL_W);/re3 <= resize(p_rr, C_FULL_W) + resize(p_ii, C_FULL_W);/"
  "4m-wrong-cross-term|cmul_4m|s/p_ir <= ai1 \* br1;/p_ir <= ai1 * bi1;/"
  "4m-reset-ignored|cmul_4m|s/valid_pipe <= (others => '0');/null;/"
  "3m-preadder-8-bit|cmul_3m|s/add_i3 <= resize(br2, C_ADD_W) + resize(bi2, C_ADD_W);/add_i3 <= resize(br2 + bi2, C_ADD_W);/"
  "3m-common-not-delay-matched|cmul_3m|s/re5 <= mult_r4 + common4;/re5 <= mult_r4 + c_mult3;/"
  "3m-valid-pipe-short|cmul_3m|s/constant C_LATENCY : positive := 5;/constant C_LATENCY : positive := 4;/"
  "3m-fix-reverted-16-bit|cmul_3m|s/G_OUT_WIDTH : positive := 17/G_OUT_WIDTH : positive := 16/"
)

survivors=0
for entry in "${mutants[@]}"; do
  IFS='|' read -r name dut expr <<<"$entry"
  dir="$work/$name"
  mkdir -p "$dir"
  cp -r "$root/rtl" "$root/tests" "$root/Makefile" "$dir/"
  sed -i "$expr" "$dir/rtl/$dut.vhd"
  if cmp -s "$root/rtl/$dut.vhd" "$dir/rtl/$dut.vhd"; then
    echo "ERROR    $name: mutation did not change the RTL (stale pattern)"
    survivors=$((survivors + 1))
    continue
  fi
  if make -C "$dir" DUT="$dut" >"$dir/log.txt" 2>&1; then
    echo "SURVIVED $name  <-- tests did not detect this bug"
    survivors=$((survivors + 1))
  else
    echo "killed   $name  ($(grep -o 'FAIL=[0-9]*' "$dir/log.txt" | tail -1) of 6 tests)"
  fi
done

echo "survivors: $survivors / ${#mutants[@]}"
[ "$survivors" -eq 0 ]
