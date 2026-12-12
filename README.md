# APB SPI Master

This Verilog project covers four blocks of an 8-bit SPI master. An APB slave interface holds the control and data registers. A clock generator drives SCLK, a shifter handles MOSI and MISO, and a slave-select controller marks the start and end of a transfer.

The four blocks have been simulated individually. Top-level integration is still pending.

## Blocks and simulation results

| Block | RTL | Testbench | Observed in ModelSim |
| --- | --- | --- | --- |
| APB slave | [spi_apb_interface.v](rtl/spi_apb_interface.v) | [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v) | The interface presents `0xCF` for transmission at 155 ps and returns `0xFF` on the read at 165 ps. |
| Serial clock | [spi_baud_generator.v](rtl/spi_baud_generator.v) | [spi_baud_generator_tb.v](tb/spi_baud_generator_tb.v) | With a divisor of 8, SCLK toggles every four PCLK cycles while enabled. |
| Shifter | [spi_shifter.v](rtl/spi_shifter.v) | [spi_shifter_tb.v](tb/spi_shifter_tb.v) | The two transfers load `0xC3` and `0x33`. Both receive `0xFF` with MISO held high during sampling. |
| Slave select | [spi_slave_select.v](rtl/spi_slave_select.v) | [spi_slave_select_tb.v](tb/spi_slave_select_tb.v) | Stop mode releases the active-low select signal at 345 ps. The interrupted transfer produces no receive pulse. |

### Slave-select timing Q&A

[Why does the counter check 63 for a 64-cycle transfer?](docs/questions-and-answers/README.md) Follow the last two clock periods in ModelSim and see why `receive_data_o` rises one clock after `rcv_s`.

## Repository structure

```text
APB-SPI-Master/
├── rtl/                         Verilog design files
├── tb/                          Block testbenches
├── docs/
│   ├── architecture/
│   ├── design-decisions/
│   ├── diagrams/
│   ├── questions-and-answers/
│   ├── observations/
│   ├── debugging/
│   ├── improvements/
│   └── roadmap/
├── verification/
│   ├── test-plan/
│   ├── simulation-results/
│   └── waveforms/
│       ├── apb-interface/
│       ├── baud-generator/
│       ├── shifter/
│       └── slave-select/
├── scripts/                     Simulation scripts
└── README.md
```

## Run a simulation

Start ModelSim in the repository root. Paste the following into the Transcript to compile all four pairs and run the shifter testbench.

```tcl
file mkdir sim
cd sim
if {![file isdirectory work]} {vlib work}
vlog {*}[glob ../rtl/*.v] {*}[glob ../tb/*.v]
vsim -t 1ps -onfinish stop -voptargs=+acc work.spi_shifter_tb
add wave sim:/spi_shifter_tb/*
add wave sim:/spi_shifter_tb/DUT/*
run -all
wave zoom full
```

For another block, replace `spi_shifter_tb` in the simulation and waveform commands with `spi_apb_slave_tb`, `spi_serial_clock_gen_tb`, or `spi_slave_select_tb`. The testbenches use a 10 ps PCLK period with the simulation resolution above.

The RTL and testbenches follow the Maven Silicon SPI master classroom project. The results above come from local ModelSim 2020.1 runs.
