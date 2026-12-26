"""Self-checking cocotb tests for cmul_4m, cmul_4m_nopipe and cmul_3m.

Inputs are driven on the falling clock edge and outputs are sampled on the
falling edge, half a cycle after the rising edge that registered them. A
scoreboard queue holds the expected results in order, so every test also
checks ordering, throughput (one result per cycle) and a fixed latency.
"""
import itertools
import os
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge

from cmul_model import cmul, describe_mismatch

DUT_NAME = os.environ.get("DUT", "cmul_3m")
LATENCY = {"cmul_4m": 3, "cmul_4m_nopipe": 2, "cmul_3m": 5}[DUT_NAME]
MAX_REPORTED = 10  # mismatches printed in full before summarising


class Harness:
    def __init__(self, dut):
        self.dut = dut
        self.in_width = len(dut.ar)
        self.out_width = len(dut.pr)
        self.lo = -(1 << (self.in_width - 1))
        self.hi = (1 << (self.in_width - 1)) - 1
        self.cycle_no = 0
        self.expected = []  # (cycle driven, inputs, (real, imag))
        self.errors = []
        self.checked = 0

    async def start(self):
        dut = self.dut
        dut.rst.value = 1
        self.drive(None)
        cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
        for _ in range(3):
            await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)
        dut.rst.value = 0

    def drive(self, vector):
        mask = (1 << self.in_width) - 1
        valid = vector is not None
        ar, ai, br, bi = vector if valid else (0, 0, 0, 0)
        self.dut.in_valid.value = int(valid)
        self.dut.ar.value = ar & mask
        self.dut.ai.value = ai & mask
        self.dut.br.value = br & mask
        self.dut.bi.value = bi & mask
        if valid:
            self.expected.append((self.cycle_no, vector, cmul(*vector)))

    def check_output(self):
        dut = self.dut
        if not int(dut.out_valid.value):
            if self.expected and self.cycle_no - self.expected[0][0] > LATENCY:
                self.fail(f"result for {self.expected[0][1]} missing after {LATENCY} cycles")
                self.expected.pop(0)
            return
        if not self.expected:
            self.fail("out_valid high with no input in flight")
            return
        driven_at, vector, (re, im) = self.expected.pop(0)
        self.checked += 1
        latency = self.cycle_no - driven_at
        if latency != LATENCY:
            self.fail(f"{vector}: latency {latency}, expected {LATENCY}")
        got_re, got_im = dut.pr.value.to_signed(), dut.pi.value.to_signed()
        if got_re != re:
            self.fail(f"{vector} -> " + describe_mismatch("real", got_re, re, self.out_width))
        if got_im != im:
            self.fail(f"{vector} -> " + describe_mismatch("imag", got_im, im, self.out_width))

    def fail(self, message):
        self.errors.append(message)
        if len(self.errors) <= MAX_REPORTED:
            self.dut._log.error(message)

    async def cycle(self, vector=None):
        """One clock: check this cycle's output, then drive the next input."""
        await FallingEdge(self.dut.clk)
        self.cycle_no += 1
        self.check_output()
        self.drive(vector)

    async def run(self, vectors, gap_probability=0.0):
        for vector in vectors:
            while random.random() < gap_probability:
                await self.cycle(None)
            await self.cycle(vector)
        await self.flush()

    async def flush(self):
        for _ in range(LATENCY + 2):
            await self.cycle(None)

    def report(self):
        self.dut._log.info(
            f"{DUT_NAME} in={self.in_width} out={self.out_width}: "
            f"{self.checked} results checked, {len(self.errors)} errors"
        )
        assert not self.errors, (
            f"{len(self.errors)} error(s); first: {self.errors[0]}"
        )
        assert not self.expected, f"{len(self.expected)} results never came out"


async def setup(dut):
    harness = Harness(dut)
    await harness.start()
    return harness


@cocotb.test()
async def test_known_values(dut):
    """Hand-checked products."""
    h = await setup(dut)
    cases = [
        (1, 1, 1, -1),     # (1+j)(1-j) = 2
        (0, 1, 0, 1),      # j*j = -1
        (3, 4, 3, -4),     # |3+4j|^2 = 25
        (2, -3, -5, 7),    # 11 + 29j
        (h.hi, h.hi, h.hi, h.hi),  # 0 + j*2*127^2
        (h.lo, 0, h.lo, 0),        # (-128)^2 = 16384
    ]
    await h.run(cases)
    h.report()


@cocotb.test()
async def test_overflow_corner(dut):
    """All four inputs at the most negative value: imag = 2 * 128^2 = 32768."""
    h = await setup(dut)
    await h.run([(h.lo, h.lo, h.lo, h.lo)])
    h.report()


@cocotb.test()
async def test_corner_cross_product(dut):
    """Every combination of the edge values on all four inputs."""
    h = await setup(dut)
    corners = sorted({h.lo, h.lo + 1, -1, 0, 1, h.hi})
    vectors = list(itertools.product(corners, repeat=4))
    await h.run(vectors)
    h.report()


@cocotb.test()
async def test_random_stream(dut):
    """Random full-range inputs, back to back and with random input gaps."""
    h = await setup(dut)

    def rand():
        return random.randint(h.lo, h.hi)

    vectors = [(rand(), rand(), rand(), rand()) for _ in range(20000)]
    await h.run(vectors[:10000])                       # one per cycle
    await h.run(vectors[10000:], gap_probability=0.3)  # with bubbles
    h.report()


@cocotb.test()
async def test_latency(dut):
    """A single input comes out exactly LATENCY cycles later, and only once."""
    h = await setup(dut)
    await h.cycle((5, -3, 7, 2))
    seen = []
    for n in range(1, LATENCY + 4):
        await FallingEdge(dut.clk)
        if int(dut.out_valid.value):
            seen.append(n)
        dut.in_valid.value = 0
    assert seen == [LATENCY], f"out_valid high in cycles {seen}, expected [{LATENCY}]"


@cocotb.test()
async def test_reset_midstream(dut):
    """Reset while data is in flight: those results are dropped, none leak out."""
    h = await setup(dut)
    for _ in range(LATENCY - 1):
        await h.cycle((random.randint(h.lo, h.hi), 1, 2, 3))
    await FallingEdge(dut.clk)
    dut.rst.value = 1
    dut.in_valid.value = 0
    h.expected.clear()  # everything in flight is discarded by the reset
    await FallingEdge(dut.clk)
    dut.rst.value = 0
    h.cycle_no += 2
    for _ in range(LATENCY + 2):  # nothing may come out after the reset
        await h.cycle(None)
    await h.run([(7, -8, 9, -10), (h.lo, h.hi, h.hi, h.lo)])
    h.report()
