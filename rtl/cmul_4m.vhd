-- Complex multiplier, textbook form with 4 real multipliers.
--   (ar + j*ai) * (br + j*bi) = (ar*br - ai*bi) + j*(ar*bi + ai*br)
--
-- Pipeline (latency 3, one new input every cycle):
--   stage 1  input registers                 (DSP48E1 AREG/BREG)
--   stage 2  four products                   (DSP48E1 MREG)
--   stage 3  real = p_rr - p_ii, imag = p_ri + p_ir  (DSP48E1 PREG)
-- The sums are kept at full precision (2N+1 bits); only the output port is
-- wrapped to G_OUT_WIDTH bits.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.cmul_pkg.all;

entity cmul_4m is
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

architecture rtl of cmul_4m is
  constant C_LATENCY : positive := 3;
  constant C_PROD_W  : positive := 2 * G_IN_WIDTH;
  constant C_FULL_W  : positive := 2 * G_IN_WIDTH + 1;

  signal ar1, ai1, br1, bi1      : signed(G_IN_WIDTH - 1 downto 0);
  signal p_rr, p_ii, p_ri, p_ir  : signed(C_PROD_W - 1 downto 0);
  signal re3, im3                : signed(C_FULL_W - 1 downto 0);
  signal valid_pipe              : std_logic_vector(1 to C_LATENCY);

  -- Vivado's default inference builds 8x8 multipliers in LUTs (measured:
  -- 0 DSP, 325 LUTs, 186 MHz). Force the products and the add/sub into DSP48E1
  -- slices so the 4-mult vs 3-mult comparison is DSP against DSP.
  attribute use_dsp : string;
  attribute use_dsp of p_rr, p_ii, p_ri, p_ir, re3, im3 : signal is "yes";
begin
  process (clk)
  begin
    if rising_edge(clk) then
      -- stage 1
      ar1 <= ar;
      ai1 <= ai;
      br1 <= br;
      bi1 <= bi;
      -- stage 2
      p_rr <= ar1 * br1;
      p_ii <= ai1 * bi1;
      p_ri <= ar1 * bi1;
      p_ir <= ai1 * br1;
      -- stage 3
      re3 <= resize(p_rr, C_FULL_W) - resize(p_ii, C_FULL_W);
      im3 <= resize(p_ri, C_FULL_W) + resize(p_ir, C_FULL_W);

      valid_pipe <= in_valid & valid_pipe(1 to C_LATENCY - 1);
      if rst = '1' then
        valid_pipe <= (others => '0');
      end if;
    end if;
  end process;

  out_valid <= valid_pipe(C_LATENCY);
  pr        <= wrap(re3, G_OUT_WIDTH);
  pi        <= wrap(im3, G_OUT_WIDTH);
end architecture;
