# Changes that I am making

## 14 December 2026

- Moved the [SPI improvement plan](SPI%20Improvement%20Plan.md) and five initial findings into this repository.
- [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v) — **Tested separately, pending here.** The original bench completed 0 of 5 transfers. In ModelSim, holding `PSEL` and `PENABLE` through the rising `PCLK` edge with `PREADY=1` completed all five. The read returned `0xFF` at 195 ps.
