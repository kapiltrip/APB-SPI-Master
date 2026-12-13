# Shifter waveforms

[Waveform index](README.md) · [spi_shifter.v](../rtl/spi_shifter.v) · [spi_shifter_tb.v](../tb/spi_shifter_tb.v) · [Revision](#revision)

The transmit path loads a parallel byte and selects one bit at a time. The receive path writes one bit at a time and then exposes a parallel byte. Track the two indexes separately to see why a flat data line can still carry eight samples.

## Questions

| Question | Where to look |
| --- | --- |
| [How does C3 go out LSB first?](#how-does-c3-go-out-lsb-first) | 65–715 ps, rising SCLK |
| [How does 33 prove the bit order?](#how-does-33-prove-the-bit-order) | 735–1385 ps, falling SCLK |
| [What changes when MISO carries mixed bits?](#what-changes-when-miso-carries-mixed-bits) | Mixed MISO replay |

## How does C3 go out LSB first?

![ModelSim shifter with C3 loaded, the increasing indexes and FF at the 695 ps cursor](images/shifter/modelsim-lsb-first.jpg)

The [shifter bench](../tb/spi_shifter_tb.v#L55-L127) generates its own clock and strobes. Its times start independently of the baud-generator run. In [Sample_posedge](../tb/spi_shifter_tb.v#L151-L173), `lsbfe = 1`, `cpol = 0` and `cpha = 0`. The transmit register loads `C3` at 65 ps and keeps that byte while the bit index moves.

![Timing plot of C3 loaded at 65 ps, rising-edge strobes and the receive register filling from bit 0 to bit 7](images/shifter/shifter-lsb-first.png)

1. At **115 ps**, the bench raises `mosi_send_sclk_o`. At **125 ps**, [the transmit logic](../rtl/spi_shifter.v#L69-L87) reads the old index 0 and drives bit 0, a one. The displayed `count_s` then advances to 1.
2. At **125 ps**, `miso_receive_sclk_o` rises. At **135 ps**, [the receive logic](../rtl/spi_shifter.v#L118-L136) writes the high MISO value into bit 0 of `temp_reg_s`.
3. The next transmit bit is also one. MOSI stays high at **205 ps** even though the index advances. Count the strobes to count bits. Counting transitions on the data pin would miss repeated bits.

| Bit index used | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| MOSI update (ps) | 125 | 205 | 285 | 365 | 445 | 525 | 605 | 685 |
| MOSI bit | 1 | 1 | 0 | 0 | 0 | 0 | 1 | 1 |
| MISO capture (ps) | 135 | 215 | 295 | 375 | 455 | 535 | 615 | 695 |
| `temp_reg_s` after capture | `01` | `03` | `07` | `0F` | `1F` | `3F` | `7F` | `FF` |

The eighth capture coincides with `receive_data` rising at **695 ps** in this run. [The output mux](../rtl/spi_shifter.v#L32-L41) exposes `FF` until **715 ps**. Closing the mux drives the output to zero while the stored byte stays intact.

## How does 33 prove the bit order?

![ModelSim shifter with 33 loaded, the decreasing indexes and FF at the 1365 ps cursor](images/shifter/modelsim-msb-first.jpg)

**Reverse the bits of `C3`.** You still get `11000011`. That first byte alone could hide reversed ordering. The second byte, `33`, would produce `11001100` LSB first and `00110011` MSB first. The first two transmitted zeros settle the question here.

[Sample_negedge](../tb/spi_shifter_tb.v#L175-L199) loads `33` at **735 ps** in this run. By **745 ps** the settings are `lsbfe = 0`, `cpol = 1` and `cpha = 0`. The shifter uses the `sclk0` pair, [count1_s for transmit](../rtl/spi_shifter.v#L50-L68) and [count3_s for receive](../rtl/spi_shifter.v#L99-L117).

![Timing plot of 33 sent MSB first, count1_s and count3_s decrementing and FF exposed at 1365 ps](images/shifter/shifter-msb-first.png)

| Bit index used | 7 | 6 | 5 | 4 | 3 | 2 | 1 | 0 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| MOSI update (ps) | 795 | 875 | 955 | 1035 | 1115 | 1195 | 1275 | 1355 |
| MOSI bit | 0 | 0 | 1 | 1 | 0 | 0 | 1 | 1 |
| MISO capture (ps) | 805 | 885 | 965 | 1045 | 1125 | 1205 | 1285 | 1365 |

**Why is `temp_reg_s` flat at `FF`?** It already contains eight ones from the first transfer. [The bench keeps MISO high](../tb/spi_shifter_tb.v#L201-L209), so each write replaces a one with a one. Follow `count3_s` down to zero and back to seven to see the eight captures. The parallel output shows `FF` from **1365 to 1385 ps**. A mixed MISO pattern would make the receive bit order visible in the byte itself.

## What changes when MISO carries mixed bits?

![Two parts of a ModelSim run aligned to the first receive edge showing the same input becoming 69 or 96](images/shifter/mixed-miso.png)

In a separate run, ModelSim drove **1, 0, 0, 1, 0, 1, 1, 0** on MISO in that order for each byte. The plot lines up the first receive events at zero to compare the two directions. The actual events were at 135 and 805 ps.

| Capture number | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| MISO sample | 1 | 0 | 0 | 1 | 0 | 1 | 1 | 0 |
| LSB-first destination | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
| First `temp_reg_s` | `01` | `01` | `01` | `09` | `09` | `29` | `69` | `69` |
| MSB-first destination | 7 | 6 | 5 | 4 | 3 | 2 | 1 | 0 |
| Second `temp_reg_s` | `E9` | `A9` | `89` | `99` | `91` | `95` | `97` | `96` |

The first serial one goes to bit 0 in the first frame and bit 7 in the second. Reading the finished register from bit 7 down to bit 0 gives **`01101001` (`69`) at 695 ps** and **`10010110` (`96`) at 1365 ps**.

**Why does the second row of results start at `E9`?** The first frame left `69` in `temp_reg_s`. The next sample replaces only bit 7, changing `01101001` to `11101001`. The remaining seven bits still belong to the previous frame until their own strobes arrive. This is why the final `receive_data` window matters.

<details>
<summary>Replay the mixed-bit input in ModelSim</summary>

Load [the shifter bench](../README.md#run-a-simulation) at time zero. Use this temporary force before `run -all`. Each group starts 35 ps before the first corresponding sample. Consecutive equal bits share a level.

```tcl
force -freeze sim:/spi_shifter_tb/miso 1 100ps, 0 180ps, 1 340ps, 0 420ps, 1 500ps, 0 660ps, 1 770ps, 0 850ps, 1 1010ps, 0 1090ps, 1 1170ps, 0 1330ps
run -all
wave zoom full
```

</details>

**Simulation detail.** The bench changes `ss` and `receive_data` on rising `PCLK` edges that the DUT also uses. The final capture can depend on event ordering. The values above are those observed in ModelSim 2020.1.

## Revision

<details>
<summary>Can a flat MOSI or temp_reg_s trace still mean bits are moving?</summary>

Yes. Consecutive equal bits give the same pin or register value. Check the [strobe and index rows](#how-does-33-prove-the-bit-order) for each update.

</details>

<details>
<summary>Why do the transmit and receive counters reach zero at different times?</summary>

The send enable precedes the receive enable by one PCLK. In the first transfer, the transmit index wraps at 685 ps and the receive index at 695 ps. Each index advances only when its own enable is sampled.

</details>

[Source notes](README.md#evidence-and-references) · Maven Silicon, 7 December, rising and falling shifter demonstrations at 1:22:35 and 1:24:09. The mixed-bit replay is an additional local experiment.

[Back to questions](#questions) · [Waveform index](README.md) · [Previous · Baud generator](baud-generator.md) · [Next · Slave select](slave-select.md)
