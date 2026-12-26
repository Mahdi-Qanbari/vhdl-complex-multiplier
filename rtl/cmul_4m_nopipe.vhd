-- Complex multiplier, textbook form with 4 real multipliers, NOT pipelined
-- between the multipliers and the adders.
--   (ar + j*ai) * (br + j*bi) = (ar*br - ai*bi) + j*(ar*bi + ai*br)
--
-- Timing (latency 2, one new input every cycle):
--   stage 1  input registers
--   stage 2  multiply AND add/subtract in one clock cycle, then output registers
-- The multiply-then-add path has no register in the middle, so it is the
-- critical path. cmul_4m splits it with a product register (latency 3).
-- The sums are kept at full precision (2N+1 bits); only the output port is
-- wrapped to G_OUT_WIDTH bits.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.cmul_pkg.all;

entity cmul_4m_nopipe is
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

architecture rtl of cmul_4m_nopipe is
  constant C_LATENCY : positive := 2;
  constant C_FULL_W  : positive := 2 * G_IN_WIDTH + 1;

  signal ar1, ai1, br1, bi1 : signed(G_IN_WIDTH - 1 downto 0);
  signal re2, im2           : signed(C_FULL_W - 1 downto 0);
  signal valid_pipe         : std_logic_vector(1 to C_LATENCY);

  -- Force DSP48E1 use (Vivado's default puts 8x8 multipliers in LUTs).
  attribute use_dsp : string;
  attribute use_dsp of re2, im2 : signal is "yes";
begin
  process (clk)
  begin
    if rising_edge(clk) then
      -- stage 1
      ar1 <= ar;
      ai1 <= ai;
      br1 <= br;
      bi1 <= bi;
      -- stage 2: multiply and add/subtract together (no product register)
      re2 <= resize(ar1 * br1, C_FULL_W) - resize(ai1 * bi1, C_FULL_W);
      im2 <= resize(ar1 * bi1, C_FULL_W) + resize(ai1 * br1, C_FULL_W);

      valid_pipe <= in_valid & valid_pipe(1 to C_LATENCY - 1);
      if rst = '1' then
        valid_pipe <= (others => '0');
      end if;
    end if;
  end process;

  out_valid <= valid_pipe(C_LATENCY);
  pr        <= wrap(re2, G_OUT_WIDTH);
  pi        <= wrap(im2, G_OUT_WIDTH);
end architecture;