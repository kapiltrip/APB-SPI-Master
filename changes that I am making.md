# Changes that I am making

[APB interface](#spi_apb_interfacev) · [APB testbench](#spi_apb_slave_tbv) · [Baud generator](#spi_baud_generatorv) · **[Resume at TODO](#todo)**

## 15 December 2026

### [spi_apb_interface.v](rtl/spi_apb_interface.v#L110-L200)

| Signal | Definition | Problem solved |
| --- | --- | --- |
| `apb_done` | `PSEL_i && PENABLE_i && PREADY_o` | Ignores incomplete APB accesses. |
| `wr_enb`, `rd_enb` | `apb_done && !PSLVERR_o` with direction from `PWRITE_i` | Rejected writes leave `SPI_BR` unchanged. |
| `dr_selected` | `PADDR_i == 3'b101` selects `SPI_DR`. | Writing `SPI_SR` cannot start SPI. |
| `data_mosi_o`, `SPI_DR` | Separate transmit and receive registers | Later changes to `PWDATA_i` cannot alter the saved byte. |
| `tx_pending` | Flip-flop set on data write, cleared on shifter load | `0x00` sends once. An echoed `0xFF` cannot restart SPI. |
| `PSLVERR_o` | Error while busy or on a second pending data write | Prevents overwriting the waiting byte. |
| `tx_mode_ok` | Run, or Wait with `SPISWAI = 0` | Blocks starts while the SPI clock is disabled. |
| `send_data_o` | `tx_pending && mstr_o && !tip_i && tx_mode_ok` | Starts the shifter and slave select together. |
| `sptef` | `!tx_pending` indicates an empty transmit buffer. | A queued zero counts as valid data. |

### [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v#L77-L179)

- `apb_access` holds `PENABLE` through the rising `PCLK` edge that samples `PREADY = 1`.
- `apb_idle` lowers `PENABLE` and `PSEL` to release the bus after the last access.
- `read_data` saves `PRDATA` before the read mux returns to zero.

### [spi_baud_generator.v](rtl/spi_baud_generator.v#L22-L46)

`half_period_s = BaudRateDivisor / 2` gives the `PCLK` cycles between SCLK toggles. The counter and strobes reuse this value.

[Earlier code in comments](https://github.com/kapiltrip/APB-SPI-Master/commit/5579dff9801d2e8793b13870bf47026371de93f9) · [Five APB fixes and test results](https://github.com/kapiltrip/APB-SPI-Master/blob/5579dff9801d2e8793b13870bf47026371de93f9/changes%20that%20I%20am%20making.md#five-apb-failures-and-their-fixes) · [Waveforms by block](waveform-discussion/README.md)

## TODO

**Resume here** — Send `0x96` MSB first in Mode 0. Compare `mosi_send_sclk_o` in [spi_baud_generator.v](rtl/spi_baud_generator.v#L85-L113) with `mosi_o` in [spi_shifter.v](rtl/spi_shifter.v#L69-L85).

| `SPI_BR` | `half_period_s` | Why the send test `count_s == half_period_s - 2` fails |
| --- | --- | --- |
| `0x00` | 1 | `1 - 2` underflows. No send pulse. Readback was `0x00`. |
| `0x01` | 2 | `2 - 2 = 0` matches the idle count with `ss_i = 1`. Nine shifts rotated `0x96` to `0x2D`. |
| `0x02` | 4 | The flag rises at count 2. The shifter acts at count 3 as SCLK rises. MOSI changed on six of eight sampling edges. |

All 256 loopback bytes passed at `0x02` because the [registered receive flag](rtl/spi_baud_generator.v#L71-L80) delays [MISO sampling](rtl/spi_shifter.v#L127-L132) by one `PCLK`, giving MOSI time to settle.

- [ ] Gate strobes with slave select and mode. Derive them from SCLK edges, including at `half_period_s = 1`.
- [ ] Preload MOSI for `CPHA = 0`. Launch on edge 1 for `CPHA = 1`. Change and sample data on opposite edges.
- [ ] Retest all three settings for 16 SCLK edges, eight stable samples and one receive pulse.
- [ ] [spi_apb_interface.v](rtl/spi_apb_interface.v#L288-L302) — Set `SPIF` on reception, including `0x00`. Define when a read clears it.
