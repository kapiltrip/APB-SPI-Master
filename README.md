# APB SPI Master

This Verilog project covers four blocks of an 8-bit SPI master. An APB slave interface holds the control and data registers. A clock generator drives SCLK, a shifter handles MOSI and MISO, and a slave-select controller marks the start and end of a transfer.

The four blocks have individual testbenches. A temporary [mode 0 loopback test](changes%20that%20I%20am%20making.md#15-december-2026) connected all four and verified every byte from `0x00` through `0xFF`. The permanent top-level module is still pending.

[SPI improvement plan](SPI%20Improvement%20Plan.md) · [Change log](changes%20that%20I%20am%20making.md) · **[Old and new ModelSim waveforms](ModelSim%20Waveform%20Comparison.md)**

**[Waveform discussion and index](waveform-discussion/README.md)** · Compare the original and corrected APB transfers, trace both shifter transfers and compare a completed byte with a transfer cut short by Stop mode.

[APB interface](waveform-discussion/apb-interface.md) · [Baud generator](waveform-discussion/baud-generator.md) · [Shifter](waveform-discussion/shifter.md) · [Slave select](waveform-discussion/slave-select.md)

## Blocks and simulation results

| Block | RTL | Testbench | Observed in ModelSim |
| --- | --- | --- | --- |
| APB slave | [spi_apb_interface.v](rtl/spi_apb_interface.v) | [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v) | [All five accesses complete](waveform-discussion/apb-interface.md#when-does-the-master-complete-a-transfer). The master writes `0xCF` at 155 ps and reads `0xFF` at 195 ps. [Each accepted write to address 5 requests one transfer](waveform-discussion/apb-interface.md#why-does-an-echo-produce-only-one-start). |
| Serial clock | [spi_baud_generator.v](rtl/spi_baud_generator.v) | [spi_baud_generator_tb.v](tb/spi_baud_generator_tb.v) | With a divisor of 8, SCLK toggles every four PCLK cycles while enabled. |
| Shifter | [spi_shifter.v](rtl/spi_shifter.v) | [spi_shifter_tb.v](tb/spi_shifter_tb.v) | The two transfers load `0xC3` and `0x33`. Both receive `0xFF` with MISO held high during sampling. |
| Slave select | [spi_slave_select.v](rtl/spi_slave_select.v) | [spi_slave_select_tb.v](tb/spi_slave_select_tb.v) | Stop mode releases the active-low select signal at 345 ps. The interrupted transfer produces no receive pulse. |

## Repository structure

```text
APB-SPI-Master/
├── rtl/                         Verilog design files
├── tb/                          Block testbenches
├── waveform-discussion/
│   ├── README.md                Waveform index
│   ├── apb-interface.md         Register access and status flags
│   ├── baud-generator.md        Clock division and strobes
│   ├── shifter.md               Bit order and receive timing
│   ├── slave-select.md          Frame length and Stop mode
│   └── images/                  Screenshots and plots by block
├── SPI Improvement Plan.md      Observed failures and planned tests
├── changes that I am making.md  Change log and test results
├── ModelSim Waveform Comparison.md  Old and new traces with the clock edges to inspect
└── README.md
```

## Run a simulation

Start ModelSim in the repository root. Paste the following into the Transcript to compile all four pairs and run the shifter testbench.

```tcl
file mkdir sim
cd sim
if {![file isdirectory work]} {vlib work}
vlog -timescale 1ps/1ps {*}[glob ../rtl/*.v] {*}[glob ../tb/*.v]
vsim -t 1ps -onfinish stop -voptargs=+acc work.spi_shifter_tb
add wave sim:/spi_shifter_tb/*
add wave sim:/spi_shifter_tb/DUT/*
run -all
wave zoom full
```

For another block, replace `spi_shifter_tb` in the simulation and waveform commands with `spi_apb_slave_tb`, `spi_serial_clock_gen_tb`, or `spi_slave_select_tb`. The testbenches use a 10 ps PCLK period with the simulation resolution above.

The RTL and testbenches follow the Maven Silicon SPI master classroom project. The results above come from local ModelSim 2020.1 runs.
