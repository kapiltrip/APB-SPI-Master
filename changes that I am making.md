# Changes that I am making

[Five APB fixes](#five-apb-failures-and-their-fixes) · [Simulation results](#simulation-results) · [APB timing](#apb-testbench-timing) · [14 December](#14-december-2026)

## 15 December 2026

### Five APB failures and their fixes

**One accepted write to `SPI_DR` requests one transfer.** The [old logic](https://github.com/kapiltrip/APB-SPI-Master/blob/706a62ed92c4382069c5cae7b1e5da89eb507209/rtl/spi_apb_interface.v#L100-L138) tried to detect a request with `(SPI_DR == PWDATA_i) && (SPI_DR != data_miso_i)`. The first three failures below came from that comparison.

| Test | Before | Fix and verified result |
| --- | --- | --- |
| Send `0x00` with `data_miso_i = 0x00` | No start. The test `0x00 != 0x00` failed. | A write sets `tx_pending` for every byte value. The shifter loaded `0x00` once. |
| Send and receive `0xFF` | Two starts. The echo matched the held `PWDATA_i` after `data_miso_i` returned to zero. | Reception updates `SPI_DR` without setting `tx_pending`. One start, one `0xFF` readback. |
| Change `PWDATA_i` after the write | No start. The saved byte no longer matched the live bus. | The write saves the byte in `data_mosi_o`. After the bus changed from `0xCF` to `0x42`, the interface still requested `0xCF` once. |
| Write to `SPI_SR` (address 3) | An unintended transfer started. The `default` branch copied `PWDATA_i` into `SPI_DR`. | Only address 5 can set `tx_pending`. Writes to 3, 4, 6 and 7 produced zero starts. |
| Write to `SPI_BR` while busy | The baud register changed because `wr_enb` stayed high despite `PSLVERR_o`. | An error blocks `wr_enb`. With `tip_i = 1`, a write of `0x27` left `SPI_BR` at `0x77`. |

#### How the shifter gets exactly one request

1. **Accept the write.** At a rising `PCLK` edge, [spi_apb_interface.v](rtl/spi_apb_interface.v#L104-L111) requires `PSEL_i`, `PENABLE_i`, `PREADY_o` and `PWRITE_i` high with `PSLVERR_o` low. Address `3'b101` selects the transmit byte.
2. **Hold the byte.** The [pending flip-flop](waveform-discussion/apb-interface.md#why-does-an-echo-produce-only-one-start) stays set until the master can start. A second write to address 5 while the byte is waiting returns `PSLVERR_o` and preserves the first byte.
3. **Start once.** A start requires master mode (`mstr_o = 1`) and an idle transmitter (`tip_i = 0`). Run allows either value of `SPISWAI`. [Wait requires `SPISWAI = 0`](waveform-discussion/apb-interface.md#when-can-a-pending-byte-leave-in-wait-mode). On the edge when the shifter and slave-select controller sample `send_data_o = 1`, [the interface clears `tx_pending`](rtl/spi_apb_interface.v#L139-L149). The transmit slot is now empty (`SPTEF = 1`) even while the serial frame is in progress.

### Simulation results

- ModelSim verified exactly one start and matching readback for each of the 256 possible echoes. Stop, Wait with `SPISWAI = 1`, a busy transmitter and disabled master mode each blocked a start.
- Connected all four blocks in a temporary testbench with MOSI wired to MISO. With `SPI_CR_1=0x50`, `SPI_CR_2=0x02` and `SPI_BR=0x02`, ModelSim and Icarus Verilog each measured 256 starts, 256 slave-select intervals, 4,096 SCLK edges and 256 receive pulses. All 256 mode 0 bytes matched on MOSI and APB readback.

**Still open.** Receiving `0x00` gives the correct readback, but [`SPIF` stays low](rtl/spi_apb_interface.v#L237-L249) because the flag still tests the byte value.

### APB testbench timing

- [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v#L73-L156) — Added `apb_access` and `apb_idle`. ModelSim confirmed [four writes at 55, 85, 115 and 155 ps](waveform-discussion/apb-interface.md#when-does-the-master-complete-a-transfer). The master captured `0xFF` in `read_data` at 195 ps and released the bus at 200 ps.
- A second run held the slave in `SETUP` for three extra cycles on the first write and two on the read. All five accesses still completed. The read returned `0xFF` at 245 ps. The delays were temporary ModelSim overrides.

## 14 December 2026

- Moved the [SPI improvement plan](SPI%20Improvement%20Plan.md) and five initial findings into this repository.
- [spi_apb_slave_tb.v](https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v) — **Tested separately.** The original bench completed 0 of 5 transfers. In ModelSim, holding `PSEL` and `PENABLE` through the rising `PCLK` edge with `PREADY=1` completed all five. The read returned `0xFF` at 195 ps.
