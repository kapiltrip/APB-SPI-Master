# SPI slave-select timing Q&A

[APB SPI Master](../../README.md) · [Counting from zero](#why-compare-with-63) · [Baud divisor](#where-does-64-come-from) · [ModelSim trace](#what-does-the-waveform-show)

I was counting from zero, so I was already getting 64 values from 0 to 63. What I had to work out was **when the 64th cycle actually finishes**.

## Why compare with 63?

**If I start at zero, shouldn’t I check 62?**

Look at the gap between two rising edges. Call the edge that accepts `send_data_i` E0. From E0 to E1, `count_s` stays at zero. That gap is the **first** clock cycle. Only when I reach E1 has one full cycle passed.

```text
PCLK edge       E0       E1       E2          E62      E63      E64
                 |--------|--------|    ...    |--------|--------|
count_s held         0        1                   62       63
period running      1st      2nd                 63rd     64th
```

**So when `count_s` is 63, I’m still in the 64th cycle?**

Exactly. During the transfer, `count_s` tells me how many full `PCLK` periods have elapsed. Entering 63 starts the 64th cycle. Leaving 63 finishes it.

- If I check 62, `rcv_s` goes high at E63, one cycle early.
- If I check 63, `rcv_s` goes high at E64, right as the counter reaches 64.
- If I check 64, the inner condition can never succeed. Once `count_s` reaches 64, the outer `if (count_s <= (target_s-1))` skips the counting branch.

**When I write `count_s <= 16'h0`, am I already one clock late?**

No. At E0, `send_data_i` is high, so the controller takes the start branch. `ss_o` goes low and `count_s` becomes zero on that same edge. The `else if` has to wait because only one branch runs per edge. With `send_data_i` back low, the first increment happens at E1.

**But I wrote the increment first. Why does the very next line still see 63?**

Here’s the [counting branch in spi_slave_select.v](../../rtl/spi_slave_select.v#L34-L50).

```verilog
count_s <= count_s + 1'b1;
if (count_s == (target_s - 1'b1))
    rcv_s <= 1'b1;
```

At E64 the simulator evaluates the increment and comparison in the **active region**. It calculates the next count as 64, but the comparison still reads 63. That makes the condition true. In the **nonblocking assignment (NBA) region**, `count_s` becomes 64 and `rcv_s` becomes 1 together.

That was the distinction I was missing. The simulator uses two regions of the **same time step**. The next rising edge is a whole clock period away.

## Where does 64 come from?

**Why divide by two in the baud generator and then multiply by 16 here?**

The [baud generator](../../rtl/spi_baud_generator.v#L22-L41) divides the full divisor by two because it toggles `sclk_o` once per half-period. Its internal `half_period_s` drives both the comparison and `BaudRateDivisor_o`. The [slave-select controller](../../rtl/spi_slave_select.v#L14-L19) receives that half-period count as `BaudRateDivisor_i`.

Each bit takes two SCLK half-periods, so one byte needs $8 \times 2 = 16$ half-periods. That explains the `5'd16` in `target_s = BaudRateDivisor_i * 5'd16`. With four PCLK periods per half-period, I get

$$
16 \times 4 = 64 \text{ PCLK periods}.
$$

**Could I use `BaudRateDivisor_o` directly inside the baud generator?**

Yes. The output is a wire I can read inside this module. I kept `half_period_s` because its name tells me what the counter is measuring. For a half-period of four clocks, the comparison checks 3 and the output passes 4 to the next block.

**Why reset the counter to `16'hffff` if counting starts at zero?**

Zero is already inside the counting range. Resetting to zero would let an enabled controller select the slave without a start pulse. The [reset branch](../../rtl/spi_slave_select.v#L23-L38) puts the counter above the valid range, leaves `ss_o` high and clears `rcv_s`. A start pulse loads zero.

## What does the waveform show?

This ModelSim 2020.1 run of [spi_slave_select.v](../../rtl/spi_slave_select.v) uses a 10 ps PCLK period. The master stays in run mode, and `send_data_i` is high for just one rising edge. Read the last three columns **after** the updates at each edge.

| Edge | Time (ps) | `count_s` before → after | `ss_o` | `rcv_s` | `receive_data_o` |
| --- | ---: | --- | ---: | ---: | ---: |
| E0 | 25 | `16'hffff` → 0 | 0 | 0 | 0 |
| E1 | 35 | 0 → 1 | 0 | 0 | 0 |
| E63 | 655 | 62 → 63 | 0 | 0 | 0 |
| E64 | 665 | 63 → 64 | 0 | 1 | 0 |
| E65 | 675 | 64 → `16'hffff` | 1 | 0 | 1 |
| E66 | 685 | `16'hffff` → `16'hffff` | 1 | 0 | 0 |

**So where do I actually wait one clock?**

The [separate receive register](../../rtl/spi_slave_select.v#L62-L70) samples the old value of `rcv_s` at each rising edge. It sees 0 at E64 and 1 at E65. At E65 the controller also releases the slave. That gives **64 periods to complete the count and 65 periods with `ss_o` low**.

The [checked-in testbench](../../tb/spi_slave_select_tb.v#L40-L67) exercises a different case. It enters stop mode at 345 ps, interrupting the transfer before the receive pulse.

<details>
<summary>Reproduce the uninterrupted transfer in ModelSim</summary>

After [compiling the project](../../README.md#run-a-simulation), load the controller directly and drive its inputs from the Transcript. The start pulse spans just one rising edge.

```tcl
vsim -t 1ps -voptargs=+acc work.spi_slave_select
add wave sim:/spi_slave_select/*
force -freeze PCLK 0 0ps, 1 5ps -repeat 10ps
force -freeze PRESET_n 0 0ps, 1 10ps
force -freeze mstr_i 1
force -freeze spi_mode_i 00
force -freeze spiswai_i 0
force -freeze BaudRateDivisor_i 12'h004
force -freeze send_data_i 0 0ps, 1 20ps, 0 30ps
run 700ps
wave zoom full
```

</details>
