"""Exact reference model for the complex multiplier.

Python integers never overflow, so the model gives the mathematically correct
product. The DUT output is compared with it at full precision: if the DUT's
output port is too narrow, the wrapped value shows up as a mismatch instead of
being masked away.
"""


def cmul(ar, ai, br, bi):
    """(ar + j*ai) * (br + j*bi) -> (real, imag)."""
    return ar * br - ai * bi, ar * bi + ai * br


def fits_signed(value, width):
    return -(1 << (width - 1)) <= value < (1 << (width - 1))


def describe_mismatch(name, got, expected, width):
    text = f"{name}: got {got}, expected {expected}"
    if not fits_signed(expected, width):
        text += f" (overflows signed {width}-bit)"
    return text
