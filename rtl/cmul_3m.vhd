-- Complex multiplier with 3 real multipliers (one product is shared).
--   common = bi * (ar - ai)
--   real   = ar * (br - bi) + common  = ar*br - ai*bi
--   imag   = ai * (br + bi) + common  = ar*bi + ai*br
--
-- Each product has a pre-adder in front and (for real/imag) a post-adder
-- behind it, so it maps onto one DSP48E1 each: D +/- A -> AD reg -> * B ->
-- M reg -> + C -> P reg.
--
-- Pipeline (latency 5, one new input every cycle):
--             common DSP            real / imag DSPs
--   stage 1   input regs            input regs
--   stage 2   pre-add ar - ai       second input reg (delay match)
--   stage 3   multiply  (M)         pre-add br -/+ bi
--   stage 4   P reg -> common       multiply  (M)
--   stage 5   -                     post-add + common (P)
-- The common term leaves its DSP one cycle before the real/imag products are
-- ready, so it meets them at the post-adder.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.cmul_pkg.all;

entity cmul_3m is
  generic (
    G_IN_WIDTH  : positive := 8;
    G_OUT_WIDTH : positive := 17  -- 2*G_IN_WIDTH + 1: holds every product, incl. -128 corner
  );
  port (
    clk       : in  std_logic;
    rst       : in  std_logic;  -- synchronous, active high; clears out_valid
    in_valid  : in  std_logic;
    ar, ai    : in  signed(G_IN_WIDTH - 1 downto 0);
    br, bi    : in  signed(G_IN_WIDTH - 1 downto 0);
    out_valid : out std_logic;
    pr, pi    : out signed(G_OUT_WIDTH - 1 downto 0)
  );
end entity;

architecture rtl of cmul_3m is
  constant C_LATENCY : positive := 5;
  constant C_ADD_W   : positive := G_IN_WIDTH + 1;      -- pre-adder output
  constant C_FULL_W  : positive := 2 * G_IN_WIDTH + 1;  -- products and sums

  subtype t_in   is signed(G_IN_WIDTH - 1 downto 0);
  subtype t_add  is signed(C_ADD_W - 1 downto 0);
  subtype t_full is signed(C_FULL_W - 1 downto 0);

  -- common DSP
  signal c_ar1, c_ai1, c_bi1, c_bi2 : t_in;
  signal c_add2                     : t_add;
  signal c_mult3, common4           : t_full;
  -- real and imag DSPs
  signal ar1, ar2, ar3, ai1, ai2, ai3 : t_in;
  signal br1, br2, bi1, bi2           : t_in;
  signal add_r3, add_i3               : t_add;
  signal mult_r4, mult_i4             : t_full;
  signal re5, im5                     : t_full;

  signal valid_pipe : std_logic_vector(1 to C_LATENCY);
begin
  process (clk)
  begin
    if rising_edge(clk) then
      ---------------------------------------------------------------- common
      c_ar1   <= ar;
      c_ai1   <= ai;
      c_bi1   <= bi;
      c_add2  <= resize(c_ar1, C_ADD_W) - resize(c_ai1, C_ADD_W);
      c_bi2   <= c_bi1;
      c_mult3 <= resize(c_add2 * c_bi2, C_FULL_W);
      common4 <= c_mult3;

      ------------------------------------------------------- real and imag
      ar1 <= ar;   ar2 <= ar1;   ar3 <= ar2;
      ai1 <= ai;   ai2 <= ai1;   ai3 <= ai2;
      br1 <= br;   br2 <= br1;
      bi1 <= bi;   bi2 <= bi1;

      add_r3 <= resize(br2, C_ADD_W) - resize(bi2, C_ADD_W);
      add_i3 <= resize(br2, C_ADD_W) + resize(bi2, C_ADD_W);

      mult_r4 <= resize(add_r3 * ar3, C_FULL_W);
      mult_i4 <= resize(add_i3 * ai3, C_FULL_W);

      re5 <= mult_r4 + common4;
      im5 <= mult_i4 + common4;

      valid_pipe <= in_valid & valid_pipe(1 to C_LATENCY - 1);
      if rst = '1' then
        valid_pipe <= (others => '0');
      end if;
    end if;
  end process;

  out_valid <= valid_pipe(C_LATENCY);
  pr        <= wrap(re5, G_OUT_WIDTH);
  pi        <= wrap(im5, G_OUT_WIDTH);
end architecture;
