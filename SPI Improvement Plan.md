# APB SPI master improvement plan

One successful write to `SPI_DR` should start **one full-duplex transfer**. After eight SCLK periods, an APB read must return the received byte, even when both bytes are `0x00`.

[Project](README.md) · [Change log](changes%20that%20I%20am%20making.md) · [Waveforms](waveform-discussion/README.md)

[Integration](#v1-integration) · [Correctness](#v2-correctness) · [Verification](#v3-verification) · [FIFOs](#v4-fifo-transfers) · [Configuration](#v5-configurable-features) · [FPGA](#v6-optimization-and-fpga)

## What to fix first

| File | Observed at [c04f56a][baseline] | Change |
|---|---|---|
| [spi_apb_slave_tb.v][apb-tasks] | The bench dropped `PENABLE` early on all five accesses. | **Done.** The bench holds `PENABLE` through the rising `PCLK` edge that samples `PREADY=1`. |
| [spi_apb_interface.v][tx-start] | `0x00` never started. An `0xFF` echo started twice with `PWDATA_i` held constant. | Pulse `send_data_o` once per accepted write to address 5. |
| [spi_apb_interface.v][write-decode] | Writing `SPI_SR` started SPI. A busy write changed `SPI_BR` despite `PSLVERR_o`. | Gate register writes on success and remove the default write to `SPI_DR`. |
| [spi_baud_generator.v][baud-strobes] | With `sppr_i=spr_i=0`, 16 SCLK edges produced no MOSI launch strobes. | Replace `half_period_s - 2` with edge enables that work at one PCLK per half-period. |
| [spi_shifter_tb.v][shifter-tasks] | In mode 0, `ss` rose at 695 ps. SCLK returned low at 705 ps. | Wait for the final trailing edge before releasing `ss`. |

ModelSim captured the APB and shifter timing. Icarus Verilog reproduced the register and divider failures. The table links to the original source lines. Unlinked files are planned additions.

## V1. Integration

- [x] [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v#L73-L156) — `initialize`, `write` and `read` hold the request through all wait cycles. [ModelSim confirmed four writes and one read](waveform-discussion/apb-interface.md#when-does-the-master-complete-a-transfer) on rising `PCLK` edges with `PSEL && PENABLE && PREADY`.
- [ ] `spi_top.v` — In `SPI_Top`, route `send_data_o` to the shifter and select controller. Feed `BaudRateDivisor_o` to the frame counter and `receive_data_o` to the shifter and APB.
- [ ] `spi_top_tb.sv` — Set `SPI_CR_1=0x50`, `SPI_BR=0x02`. Write `0x96` to address 5. Verify eight mode 0 clocks, MSB first, and read back the slave’s `0x69` reply.

## V2. Correctness

### APB registers

- [ ] [spi_apb_interface.v][access] — Gate `wr_enb` and `rd_enb` on successful completion. Block writes to `SPI_SR` (3) and reserved addresses 4, 6 and 7.
- [ ] [spi_apb_interface.v][tx-start] — Replace `SPI_DR == PWDATA_i` with `tx_pending`. Set it on an accepted write to address 5 and clear it on shifter load.
- [ ] [spi_apb_interface.v][status] — Set `SPIF` only on receive, including `0x00`. Derive `SPTEF` from TX buffer availability.
- [ ] [spi_apb_interface.v][rx-collision] — If `receive_data_i` arrives during a read, keep `SPIF` set for the new byte. Flag any overrun.
- [ ] [spi_apb_slave_tb.v][apb-checks] — Check `SPI_SR` reset (`0x20`), `SPI_CR_2` and `SPI_BR` masks (`0x1B`, `0x77`) and unchanged configuration on `PSLVERR`.

### Clock, shifter and slave select

- [ ] [spi_baud_generator.v][baud-strobes] — Replace `half_period_s - 2` with edge enables valid at `SPI_BR=0x00`. Disable strobes when `ss_i=1`.
- [ ] [spi_shifter.v][shift-edges] — Preload MOSI for `CPHA=0`. Launch on edge 1 for `CPHA=1`. Shift on the edge opposite MISO sampling.
- [ ] [spi_shifter.v][indexes] — Reset bit indexes on each start. Replace always-true tests such as `count_s <= 3'd7` with explicit last-bit checks.
- [ ] [spi_slave_select.v][completion] — Release `ss_o` after edge 16 returns SCLK to its idle level. Pulse `receive_data_o` once. Suppress completion on early Stop.

## V3. Verification

- [ ] [spi_shifter_tb.v][shifter-tasks] — Finish the trailing edge in `Sample_posedge` and `Sample_negedge` before raising `ss`. Test `0x96` in both bit orders.
- [ ] [spi_baud_generator_tb.v][divider-tests] — Test half-periods of 1, 2, 4 and 1,024 PCLK cycles. Verify strobe spacing and idle levels.
- [ ] [spi_slave_select_tb.v][stop-tests] — Send a byte, abort after three bits of the next, then restart. Expect a completion pulse only for the two intact bytes.
- [ ] `spi_slave_model.sv` — Drive MISO and sample MOSI from `SS` and SCLK using the selected mode and bit order. Compare both bytes in `spi_top_tb.sv`.
- [ ] `spi_top_tb.sv` — Run a 6,144-case sweep with `SPI_BR=0x02`. Cover 256 bytes, four modes, two bit orders and three replies (echo, inverted, zero). Hold `PWDATA` for echoes.
- [ ] `spi_checks.sv` — Assert stable APB wait cycles and one start per accepted byte even if `PWDATA` changes afterward. Count 16 SCLK edges, eight samples and one completion.
- [ ] `run_spi.do` — Run all benches with randomized resets, dividers, aborts and consecutive accesses. Log seed, coverage, pass/fail counts, timeouts and the first mismatched bit with its waveform.

## V4. FIFO transfers

- [ ] `fifo16x8_m2.v` — Use separate 16-byte TX and RX FIFOs. Prefetch TX one PCLK before loading the shifter because `data_out` is registered.
- [ ] `fifo16x8_m2_a_tb.v` — Check pointer wrap and simultaneous reads and writes at full and empty.
- [ ] [spi_slave_select.v][burst] — Hold `ss_o` low for the programmed byte count. Report TX underrun and RX overflow.
- [ ] `spi_top_tb.sv` — Send `0x00` through `0x0F`. Expect `0xFF` down to `0xF0`, 128 SCLK periods, one selection and one burst interrupt.

## V5. Configurable features

- [ ] `register_map.md` — Map addresses 4, 6 and 7 before widening `PADDR_i`. Document reset values, permissions and side effects.
- [ ] [spi_slave_select.v][select-ports] — Decode four active-low selects, expandable to eight. Assert exactly one during a transfer and none at idle.
- [ ] [spi_slave_select.v][select-timing] — Program setup, hold and idle delays in PCLK cycles. Measure them when switching slaves.
- [ ] [spi_shifter.v][word-size] — Separate APB byte packing from serial bit order. Test 8-, 16- and 32-bit words in both orders using `0x96`, `0x1234` and `0x12345678`.
- [ ] [spi_apb_interface.v][interrupts] — Add masks and clear rules for completion, FIFO thresholds, overrun, underrun and `MODF`. Check simultaneous events under `SPIE` and `SPTIE`.
- [ ] `spi_top.v` — Add MOSI-to-MISO loopback. Repeat with an independent slave to verify external timing.

## V6. Optimization and FPGA

- [ ] `spi_top.sdc` — Constrain PCLK and board I/O. Check setup and hold slack after fitting.
- [ ] `spi_top_tb.sv` — At `SPI_BR=0x02`, 16 bytes take 1,024 PCLK cycles on the wire. Measure total cycles, inter-byte gaps and CPU service events.
- [ ] `results.md` — Benchmark FIFO buffering and a shared bit index separately on the same FPGA. Keep constraints and traffic fixed. Record logic, registers, memory bits and worst slack.
- [ ] `results.md` — Compare simulated and captured `SS`, SCLK, MOSI and MISO. Include the burst trace, architecture, register map, test totals and one documented fix.

## References

- [APB timing and register writes](waveform-discussion/apb-interface.md) and [shifter timing](waveform-discussion/shifter.md) show the original simulations.
- [Arm AMBA APB Protocol Specification, IHI 0024D](https://documentation-service.arm.com/static/60d5b505677cf7536a55c245#page=20), chapter 3, covers read and write transfers with wait states.
- [Maven Silicon SPI master sessions](waveform-discussion/README.md#evidence-and-references), December 2026. See slides 20 and 31–32 on 2 December for status and phase, slide 34 on 7 December for wiring, slides 62 and 74 on 9 December for APB writes and the data register, and the 11 December examples of completion and Stop mode.

[Back to the plan](#apb-spi-master-improvement-plan) · [Change log](changes%20that%20I%20am%20making.md)

[baseline]: https://github.com/kapiltrip/APB-SPI-Master/tree/c04f56ad29c922b2bb13329ea8713c4ae6ea7910
[write-decode]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_apb_interface.v#L102-L127
[apb-tasks]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v#L72-L195
[access]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_apb_interface.v#L102-L127
[tx-start]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_apb_interface.v#L120-L137
[status]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_apb_interface.v#L227-L246
[rx-collision]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_apb_interface.v#L113-L137
[apb-checks]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v#L197-L211
[baud-strobes]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_baud_generator.v#L34-L99
[shift-edges]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_shifter.v#L32-L85
[indexes]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_shifter.v#L44-L134
[completion]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_slave_select.v#L18-L69
[shifter-tasks]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_shifter_tb.v#L151-L209
[divider-tests]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_baud_generator_tb.v#L61-L89
[stop-tests]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_slave_select_tb.v#L40-L67
[burst]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_slave_select.v#L32-L56
[select-ports]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_slave_select.v#L1-L19
[select-timing]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_slave_select.v#L23-L58
[word-size]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_shifter.v#L24-L41
[interrupts]: https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/rtl/spi_apb_interface.v#L179-L185
