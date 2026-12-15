# Changes that I am making

[spi_apb_interface.v](#spi_apb_interfacev) · [spi_apb_slave_tb.v](#spi_apb_slave_tbv) · [spi_baud_generator.v](#spi_baud_generatorv) · **[Resume at TODO](#todo)**

## 15 December 2026

### [spi_apb_interface.v](rtl/spi_apb_interface.v#L110-L200)

1. **`apb_done` marks the end of an APB access.**

   The FSM could stay in `ENABLE` after the master dropped `PENABLE_i`. I added `apb_done` to check that `PSEL_i`, `PENABLE_i` and `PREADY_o` are all high on the same rising `PCLK` edge.

2. **`wr_enb` and `rd_enb` require a successful access.**

   Both enables require `apb_done && !PSLVERR_o`. A high `PWRITE_i` selects a write and a low value selects a read. This keeps a rejected write from changing `SPI_BR`.

3. **`dr_selected` identifies a data register access.**

   The old default case let a write to `SPI_SR` start a transfer. I added `dr_selected = (PADDR_i == 3'b101)` so only a write to address 5 can queue a byte.

4. **`data_mosi_o` holds the outgoing byte and `SPI_DR` holds the received byte.**

   If I write `0xCF` and then change `PWDATA_i` to `0x42`, the shifter still gets `0xCF`. A receive pulse can update `SPI_DR` independently.

5. **`tx_pending` remembers that a byte is waiting.**

   An accepted data write sets this flip-flop. The APB interface clears it when the shifter loads the byte. Now `0x00` sends once and an echoed `0xFF` cannot start another transfer.

6. **`PSLVERR_o` protects the pending byte.**

   The interface already reported an error while SPI was busy. I extended that check to reject a second write to address 5 while the first byte is still waiting.

7. **`tx_mode_ok` and `send_data_o` control when SPI starts.**

   `tx_mode_ok` allows Run unconditionally and Wait only when `SPISWAI = 0`. With a byte pending and the SPI master idle, `send_data_o` starts the shifter and slave-select controller on the same edge.

8. **`sptef` tells me when the transmit buffer is empty.**

   I use `sptef = !tx_pending` because zero is a valid byte. Once the shifter takes it, `sptef` can be high while `tip_i` is still high.

### [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v#L77-L179)

1. **`apb_access` waits for `PREADY`.**

   The old testbench dropped `PENABLE` too early. This task holds it through the rising `PCLK` edge that samples `PREADY = 1`.

2. **`read_data` saves the byte before `apb_idle` releases the bus.**

   The [master captured `0xFF` at 195 ps](waveform-discussion/apb-interface.md#when-does-the-master-complete-a-transfer). At 200 ps, `apb_idle` lowered `PENABLE` and `PSEL`. The saved byte remained available after `PRDATA` returned to zero.

### [spi_baud_generator.v](rtl/spi_baud_generator.v#L22-L46)

1. **`half_period_s` gives the number of `PCLK` cycles between SCLK toggles.**

   I defined `half_period_s = BaudRateDivisor / 2` so the counter and strobes share one value. For a divisor of 8, SCLK toggles every 4 `PCLK` cycles.

[Earlier code in comments](https://github.com/kapiltrip/APB-SPI-Master/commit/5579dff9801d2e8793b13870bf47026371de93f9) · [Five APB fixes and test results](https://github.com/kapiltrip/APB-SPI-Master/blob/5579dff9801d2e8793b13870bf47026371de93f9/changes%20that%20I%20am%20making.md#five-apb-failures-and-their-fixes) · [Waveforms by block](waveform-discussion/README.md)

## TODO

**Resume here** — Send `0x96` MSB first in Mode 0. Compare `mosi_send_sclk_o` in [spi_baud_generator.v](rtl/spi_baud_generator.v#L85-L113) with `mosi_o` in [spi_shifter.v](rtl/spi_shifter.v#L69-L85).

1. **[spi_baud_generator.v](rtl/spi_baud_generator.v#L101-L110) — Fix the missing send pulse at `SPI_BR = 0x00`.**

   `half_period_s` is 1, so `half_period_s - 2` underflows. The counter never matches and readback was `0x00`. Generate the strobes from the upcoming SCLK edge so they work even at this divider.

2. **[spi_baud_generator.v](rtl/spi_baud_generator.v#L85-L113) — Prevent the extra shift at `SPI_BR = 0x01`.**

   The send count is `2 - 2 = 0`, which also matches while `ss_i = 1`. The shifter advanced nine times and rotated `0x96` to `0x2D`. Gate the strobes with slave selection and operating mode.

3. **[spi_baud_generator.v](rtl/spi_baud_generator.v#L101-L110) and [spi_shifter.v](rtl/spi_shifter.v#L78-L85) — Keep MOSI stable before sampling at `SPI_BR = 0x02`.**

   The send flag rises at count 2. The shifter sees it at count 3, just as SCLK rises. MOSI changed on six of eight sampling edges. All 256 loopback bytes passed because the [registered receive flag](rtl/spi_baud_generator.v#L71-L80) delays [MISO sampling](rtl/spi_shifter.v#L127-L132) by one `PCLK`.

4. **[spi_shifter.v](rtl/spi_shifter.v#L44-L90) — Check the first bit and the full frame.**

   Preload MOSI for `CPHA = 0` and launch on edge 1 for `CPHA = 1`. Change and sample data on opposite edges. Retest all three dividers for 16 SCLK edges, eight stable samples and one receive pulse.

5. **[spi_apb_interface.v](rtl/spi_apb_interface.v#L288-L302) — Set `SPIF` when a byte arrives, including `0x00`.**

   The current `SPI_DR != 0` test misses a received `0x00` and leaves the flag high after reading a nonzero byte. Use the receive pulse to set the flag and define which read clears it.
