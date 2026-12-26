-- Shared helper for the complex multipliers.
library ieee;
use ieee.numeric_std.all;

package cmul_pkg is
  -- Two's-complement wrap to `width` bits, which is what a narrower adder or
  -- register does in hardware: drop the high bits when narrowing, sign-extend
  -- when widening. (numeric_std.resize keeps the sign bit instead, so a value
  -- that overflowed would not wrap the way the hardware does.)
  function wrap(value : signed; width : positive) return signed;
end package;

package body cmul_pkg is
  function wrap(value : signed; width : positive) return signed is
    variable v : signed(value'length - 1 downto 0) := value;
  begin
    if width <= v'length then
      return v(width - 1 downto 0);
    else
      return resize(v, width);
    end if;
  end function;
end package body;
