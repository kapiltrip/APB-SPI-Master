# Baud generator waveforms

[Waveform index](README.md) · [spi_baud_generator.v](../rtl/spi_baud_generator.v) · [spi_baud_generator_tb.v](../tb/spi_baud_generator_tb.v) · [Revision](#revision)

The clock divider does two jobs. It sets the spacing between SCLK edges and tells the shifter when to act. Start with the last few cycles in Wait mode, then compare the send and receive pulses on both polarities.

## Questions

| Question | Where to look |
| --- | --- |
| [Why does SCLK stop in Wait mode?](#why-does-sclk-stop-in-wait-mode) | 1384 and 1385 ps |
| [Why send one PCLK early?](#why-send-one-pclk-early) | Counts 2 and 3, both strobe pairs |
| [How do the flags reach the shifter?](#how-do-the-flags-reach-the-shifter) | Mode table and frame count |

## Why does SCLK stop in Wait mode?

![ModelSim baud generator at 1384 ps with Wait selected, spiswai_i just high, full divisor 8 and half period 4](images/baud-generator/baud-wait-1384ps.png)

Read the rows above and below the yellow line at **1384 ps**. `ss_i` remains low, `spi_mode_i` remains `01` and `spiswai_i` changes to 1. On the **1385 ps** rising edge, the [clock generator](../rtl/spi_baud_generator.v#L27-L53) clears `count_s` and drives `sclk_o` back to `pre_sclk_s`, the idle level set by `cpol_i`. Here that level is zero. This is why the last high interval lasts only 10 ps.

**Where do 8 and 4 come from?** The [bench settings](../tb/spi_baud_generator_tb.v#L61-L90) are `sppr_i = 0` and `spr_i = 2`. The full divisor $D$ and half-period count $H$ are measured in `PCLK` periods.

$$
D = (0+1) \times 2^{2+1} = 8, \qquad H = D/2 = 4
$$

The counter holds 0, 1, 2 and 3, then resets on the toggle. Each normal half-period lasts **40 ps**. Check the falling edges at 1255 and 1335 ps, or the rising edges at 1295 and 1375 ps. Both pairs are **80 ps** apart. `BaudRateDivisor_o` exports **4**, the value of `half_period_s`. The internal name makes it clear which quantity the counter uses.

| SPI operating mode | `spiswai_i` | With the slave selected |
| --- | --- | --- |
| `00` Run | Either | Clock can run. |
| `01` Wait | 0 | Clock can still run. |
| `01` Wait | 1 | Return SCLK to its idle level and clear the count. |
| `10` Stop | Either | Return SCLK to its idle level and clear the count. |

The **operating mode** controls whether the clock can run. **CPOL and CPHA** determine the clock polarity and which edge the serial logic uses. The two settings answer different questions.

## Why send one PCLK early?

![ModelSim falling-edge path at 135 ps with the sclk0 send strobe dropping and the receive strobe rising](images/baud-generator/modelsim-falling-edge.jpg)

Start at the **135 ps** cursor in the first part of the run. The old SCLK level is high. With `cpol_i = 0` and `cpha_i = 1`, the selected edge is falling. `mosi_send_sclk0_o` was already high from 125 ps. At 135 ps SCLK falls, that send pulse ends and `miso_receive_sclk0_o` rises. The unsuffixed pair stays low in this interval.

The bench changes `cpha_i` to zero at 724 ps. The following close-up shows how the same spacing works on a rising edge.

![ModelSim data plot with the MOSI send flag rising at 1365 ps and the MISO receive flag rising at 1375 ps](images/baud-generator/baud-strobes.png)

The [send logic](../rtl/spi_baud_generator.v#L86-L113) tests `half_period_s - 2`. The [receive logic](../rtl/spi_baud_generator.v#L56-L83) and SCLK toggle test `half_period_s - 1'b1`. With a half-period of four, the old counts are **2** and **3**. Watch the count immediately to the left of each marker.

| Rising PCLK | Old count | Generator result | What a selected, PCLK-driven shifter would see at this edge |
| --- | --- | --- | --- |
| 1365 ps | 2 | Send rises, count becomes 3. | The old send flag is still 0. |
| 1375 ps | 3 | SCLK rises, send falls, receive rises. | The old send flag is 1, so MOSI can update. |
| 1385 ps | 0 | The clock returns to idle and receive falls. | The old receive flag is 1. Capture also depends on the shifter's select and mode inputs. |

**Why check SCLK before it changes?** Low before a toggle means the next edge will rise. High means it will fall. The bench exercises both paths.

| `CPOL, CPHA` | Selected edge | Strobe pair | Example send → receive |
| --- | --- | --- | --- |
| `0, 1` | Falling | `mosi_send_sclk0_o`, `miso_receive_sclk0_o` | 125 → 135 ps, earlier in the same run |
| `0, 0` | Rising | `mosi_send_sclk_o`, `miso_receive_sclk_o` | 1365 → 1375 ps in the plot |

**Would just meeting setup time work?** A receiving flip-flop needs its input stable across its setup and hold window. This generator registers the flag on `PCLK`, so the preceding rising edge is the natural place to assert it. The one-cycle lead applies to the **internal send flag**. The external MOSI pin can change on the same edge as SCLK in this RTL. Pin timing still needs a separate check against the slave's requirements.

**Can the subtraction use a plain `2`?** Yes. The checked-in expression uses an unsized decimal `2`. A width-matched `12'd2` also denotes two here. `1'b1` denotes one and would move the send comparison to the receive count.

## How do the flags reach the shifter?

Follow the [shifter input connections](../tb/spi_shifter_tb.v#L32-L49) from the bench into the DUT. Each flag is a one-cycle enable for a block clocked by `PCLK`. The shifter selects a pair according to `cpol_i` and `cpha_i`.

| CPOL | CPHA | SCLK at rest | Sample edge | Pair used by the shifter |
| --- | --- | --- | --- | --- |
| 0 | 0 | Low | First, rising | `sclk` |
| 0 | 1 | Low | Second, falling | `sclk0` |
| 1 | 0 | High | First, falling | `sclk0` |
| 1 | 1 | High | Second, rising | `sclk` |

The two cases with equal polarity and phase use the rising pair. The other two use the falling pair. This table describes the selection logic. The baud bench exercises the first two rows. The shifter bench also uses the third row.

**Why divide by two, then multiply by 16 elsewhere?** The generator needs the interval between toggles. The [slave-select controller](slave-select.md#why-compare-with-63-for-64-cycles) needs a complete eight-bit frame. Both blocks can share the half-period count. A Verilog output wire can be read inside its own module, so `BaudRateDivisor_o` could supply the same value. Using `half_period_s` makes the calculation easier to follow.

## Revision

<details>
<summary>What would a full divisor of 16 do to the count and pulse spacing?</summary>

The half-period becomes eight PCLK periods. The send condition tests six and the receive condition tests seven. The interval between those flags stays one PCLK, while the interval between successive SCLK toggles doubles to 80 ps.

</details>

<details>
<summary>Why is sclk_o still high at the 1384 ps cursor?</summary>

The Wait qualifier has changed, but the clock output is registered. It returns to the CPOL level on the 1385 ps rising edge.

</details>

[Source notes](README.md#evidence-and-references) · Maven Silicon, 2 December, slides 19, 31 and 32. Clock strobes and ModelSim demonstration on 4 December at 41:06 and 1:12:42.

[Back to questions](#questions) · [Waveform index](README.md) · [Previous · APB interface](apb-interface.md) · [Next · Shifter](shifter.md)
