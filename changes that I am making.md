# Changes that I am making

## 15 December 2026

- [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v#L73-L156) — Added `apb_access` and `apb_idle`. ModelSim confirmed [four writes at 55, 85, 115 and 155 ps](waveform-discussion/apb-interface.md#when-does-the-master-complete-a-transfer). The master captured `0xFF` in `read_data` at 195 ps and released the bus at 200 ps.
- A second run held the slave in `SETUP` for three extra cycles on the first write and two on the read. All five accesses still completed. The read returned `0xFF` at 245 ps. The delays were temporary ModelSim overrides.

## 14 December 2026

- Moved the [SPI improvement plan](SPI%20Improvement%20Plan.md) and five initial findings into this repository.
- [spi_apb_slave_tb.v](https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v) — **Tested separately.** The original bench completed 0 of 5 transfers. In ModelSim, holding `PSEL` and `PENABLE` through the rising `PCLK` edge with `PREADY=1` completed all five. The read returned `0xFF` at 195 ps.
