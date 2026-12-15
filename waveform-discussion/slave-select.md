# Slave select waveforms

[Waveform index](README.md) · [spi_slave_select.v](../rtl/spi_slave_select.v) · [spi_slave_select_tb.v](../tb/spi_slave_select_tb.v) · [Revision](#revision)

An interrupted transfer and a completed byte both end with `ss_o = 1`. Follow the counter and the receive pulse to tell them apart. A third experiment changes just `spiswai_i` to show when Wait permits the frame to finish.

## Questions

| Question | Where to look |
| --- | --- |
| [Why does Stop drive SS high?](#why-does-stop-drive-ss-high) | 345 ps, interrupted count |
| [Why compare with 63 for 64 cycles?](#why-compare-with-63-for-64-cycles) | 655–685 ps, uninterrupted count |
| [What happens if the same frame enters Wait?](#what-happens-if-the-same-frame-enters-wait) | Wait with SPISWAI low and high |

## Why does Stop drive SS high?

![ModelSim Stop-mode capture with spi_mode changing to 10, ss rising, tip dropping and count_s returning to 65535](images/slave-select/slave-select-stop.png)

**Low selects the slave. High releases it.** The selected slave can send and receive during the same frame. `ss_o` chooses the slave, `send_data_i` starts the controller's count and `tip_o = ~ss_o` reports a transfer in progress. The readout `St1` on the `ss` row means a strong logic one.

| Time | `spi_mode` | `count_s` | `ss` | `tip` | What happened |
| --- | --- | --- | --- | --- | --- |
| 35 ps | `00` | 0 | 0 | 1 | The start request selects the slave. |
| 55 ps | `00` | 1 | 0 | 1 | First visible increment in this bench. |
| 335 ps | `00` | 29 | 0 | 1 | The frame is still in progress. |
| 345 ps | `10` | 65535 | 1 | 0 | Stop interrupts the frame. Neither receive flag rises. |

The [controller](../rtl/spi_slave_select.v#L18-L58) permits counting in master mode during Run, or during Wait with `spiswai_i = 0`. Stop fails that condition even with `mstr_i = 1`. The controller releases the slave and parks the counter at `16'hFFFF`. This value is outside the counting range. Resetting to zero would put it inside the active range before a start request.

**Why does zero last two periods in this screenshot?** The bench asserts `send_data` at 30 ps and clears it on the 45 ps rising edge. The start branch wins again at 45 ps in this run, so the count remains zero until 55 ps. Clearing an input on the edge that samples it creates a race. The uninterrupted run below avoids that ambiguity.

**What if I change only the mode to `01`?** [The start task](../tb/spi_slave_select_tb.v#L40-L67) already set `spiswai = 0`. It retains that value until another assignment, so Wait would allow the count to continue. Setting `spiswai = 1` would instead release the slave. A never-initialized `X` would make this Wait condition unknown, and the Verilog `if` would take the fallback branch.

**Why does the APB capture show `ss = 0` and `tip = 0` together?** The APB bench drives those signals independently. It lowers `ss` and leaves `tip` at zero at [150 ps in the original run](https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v#L149-L208) and [170 ps in the corrected run](../tb/spi_apb_slave_tb.v#L145-L192). The inverse relationship is implemented inside the separate slave-select block.

## Why compare with 63 for 64 cycles?

![ModelSim uninterrupted slave selection showing ss_o low across the frame and receive_data_o high at 675 ps](images/slave-select/modelsim-full-frame.jpg)

This is a **separate, uninterrupted run**. The start pulse spans one rising edge at 25 ps and the controller stays in Run. The [frame counter](../rtl/spi_slave_select.v#L14-L44) receives the **half-period** value 4. Eight bits require two half-periods each.

$$
8 \times 2 \times 4 = 64 \text{ PCLK periods}
$$

![Timing plot with count 63 at 655 ps, rcv_s at 665 ps and receive_data_o at 675 ps](images/slave-select/slave-select-complete.png)

**If counting starts at zero, why not test 62?** Think of the space between the rising edges. Loading zero at E0 starts the first period. The counter stays at zero from E0 to E1. Entering 63 starts the 64th period. Leaving 63 finishes it.

| Edge | Time | `count_s` before → after | `ss_o` | `rcv_s` | `receive_data_o` |
| --- | --- | --- | --- | --- | --- |
| E0 | 25 ps | 65535 → 0 | 0 | 0 | 0 |
| E1 | 35 ps | 0 → 1 | 0 | 0 | 0 |
| E63 | 655 ps | 62 → 63 | 0 | 0 | 0 |
| E64 | 665 ps | 63 → 64 | 0 | 1 | 0 |
| E65 | 675 ps | 64 → 65535 | 1 | 0 | 1 |
| E66 | 685 ps | 65535 → 65535 | 1 | 0 | 0 |

**Why does the comparison still see 63 after the increment?** Both right-hand sides use the values sampled at E64. The nonblocking update to `count_s` is still pending when the `if` runs.

```verilog
count_s <= count_s + 1'b1;
if(count_s==(target_s-1'b1))
    rcv_s <= 1'b1;
```

- Comparing with **62** would assert `rcv_s` at 655 ps, one period early.
- Comparing with **63** asserts it at 665 ps. The new count and `rcv_s` appear together.
- Comparing with **64** inside the same branch would never succeed. The outer guard admits counts only through 63.

**Where does the extra clock go?** The [receive register](../rtl/spi_slave_select.v#L64-L70) samples the old `rcv_s`. It sees zero at E64 and one at E65. At E65 the controller also releases the slave. The count takes **640 ps**, while `ss_o` stays low for **650 ps**. The output pulse lasts from **675 to 685 ps**.

That pulse is the intended handoff between blocks. It opens the shifter's parallel output mux so the APB interface can copy the assembled byte on an eligible edge. The controller infers completion from elapsed clocks. It has no input that checks the contents of `temp_reg_s`.

<details>
<summary>Reproduce the uninterrupted trace in ModelSim</summary>

[Compile the project](../README.md#run-a-simulation) and end any loaded simulation with `quit -sim`. Load the controller directly in the same work library. These forces keep Stop out of the run and let the start pulse cover only the 25 ps rising edge.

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

## What happens if the same frame enters Wait?

![Two ModelSim runs switching to Wait at 340 ps, with only SPISWAI changed between the runs](images/slave-select/wait-comparison.png)

For a controlled comparison, both runs use the **same start pulse** as the uninterrupted example. Both enter Wait at **340 ps**, midway between rising edges. Only `spiswai_i` differs between them.

| At 345 ps | `spiswai_i = 0` | `spiswai_i = 1` |
| --- | --- | --- |
| Counter | 31 → 32 | 31 → 65535 |
| `ss_o` and `tip_o` | 0 and 1 | 1 and 0 |
| Later result | `rcv_s` rises at 665 ps, then `receive_data_o` at 675 ps. | Both flags stay low. |

This isolates the effect of the Wait qualifier. The count just before 345 ps differs from the original Stop screenshot because the controlled start was accepted once at 25 ps. In the original bench it was still sampled high at 45 ps.

To repeat the comparison, use the uninterrupted commands above. Replace the mode force with `force -freeze spi_mode_i 00 0ps, 01 340ps`. Keep `spiswai_i` at zero in one run and set it to one in the other.

## Revision

<details>
<summary>If SS rises, how can I tell whether a full byte finished?</summary>

Compare the counter and the two receive flags. [Stop](#why-does-stop-drive-ss-high) interrupts the count at 29 with no pulse. [Normal completion](#why-compare-with-63-for-64-cycles) reaches 64, asserts `rcv_s`, then raises `receive_data_o` as SS rises.

</details>

<details>
<summary>What happens if send_data_i stays high for three rising edges?</summary>

The start branch has priority on each edge. Each one reloads zero and keeps the slave selected. Counting advances on the first eligible rising edge after the request falls.

</details>

[Source notes](README.md#evidence-and-references) · Maven Silicon, 11 December, frame count at 14:36, normal completion at 55:07 and Stop at 58:58. The paired Wait runs are additional local experiments.

[Back to questions](#questions) · [Waveform index](README.md) · [Previous · Shifter](shifter.md)
