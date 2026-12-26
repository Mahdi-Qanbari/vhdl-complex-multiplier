# Out-of-context timing constraint for the complex multipliers.
# 2.5 ns (400 MHz) is deliberately tight: the routed slack then tells us the
# real maximum frequency, Fmax = 1000 / (2.5 - WNS) MHz.
# Inputs go straight into registers and outputs come straight from registers,
# so the I/O paths are left unconstrained and Fmax is set by the internal paths.
create_clock -name clk -period 2.500 [get_ports clk]
