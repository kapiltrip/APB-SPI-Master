# APB SPI Master waveform comparison

**Old** [`37c784c`](https://github.com/kapiltrip/APB-SPI-Master/tree/37c784cb810461ac54dc8618251c45917f32da36) · **New** [`e8cbb65`](https://github.com/kapiltrip/APB-SPI-Master/tree/e8cbb657f00a721ddf73c36921e3feb463e1cf96) · [Code changes](changes%20that%20I%20am%20making.md) · [Waveforms by block](waveform-discussion/README.md)

Each pair shows the old ModelSim waveform above the new one over the same time window. **Follow the yellow cursor.** Read the inputs just to its left and the register updates just to its right. The value column shows the signals at the cursor. A red trace with `X` means the value is unknown. One `PCLK` cycle is 10 ps. Byte values are hexadecimal.

Open **Full signal view** below any comparison to see both runs with the surrounding signals. Shared rows stay in the same order. The new design adds signals such as `apb_done` and `tx_pending`.

## Index

| Topic | Jump to a comparison |
| --- | --- |
| [APB master timing](#apb-master-timing) | [01 Setup](#01-back-to-back-configuration-writes) · [02 Write 0xCF](#02-the-write-completion-edge) · [03 Read 0xFF](#03-saving-the-read-byte) |
| [APB slave checks](#apb-slave-checks) | [04 Early release](#04-an-access-that-ends-too-soon) · [05 Busy write](#05-writing-spi_br-while-busy) · [06 Busy read](#06-reading-spi_br-and-retrying) · [07 Address decode](#07-writing-spi_sr-and-reserved-addresses) |
| [Transmit and receive data](#transmit-and-receive-data) | [08 Changing PWDATA](#08-changing-pwdata-after-the-write) · [09 Sending zero](#09-transmitting-0x00) · [10 Echoing 0xFF](#10-one-write-followed-by-an-echo) · [11 Repeated bytes](#11-two-writes-of-the-same-byte) · [12 Send and receive](#12-sending-and-receiving-on-one-edge) |
| [When a byte can start](#when-a-byte-can-start) | [13 Second write](#13-protecting-a-byte-in-stop-mode) · [14 Wait mode](#14-wait-mode-and-spiswai) · [15 Master enable](#15-enabling-the-spi-master) · [16 Busy after write](#16-busy-asserted-after-the-write) |
| [Status flags](#status-flags) | [17 Transmit empty](#17-why-sptef-can-stay-high-during-a-frame) · [18 Receive flag](#18-why-spif-misses-a-received-zero) |
| [Clock divider and shift count](#clock-divider-and-shift-count) | [19 Divider](#19-four-clocks-per-sclk-half-period) · [20 0x00 missing send](#20-spi_br-0x00-and-the-missing-send-pulse) · [21 0x01 first edge](#21-spi_br-0x01-and-the-first-two-shifts) · [22 0x01 ninth shift](#22-spi_br-0x01-and-the-ninth-shift) |
| [MOSI timing](#mosi-timing) | [23 0x02 first bit](#23-spi_br-0x02-and-the-first-mosi-bit) · [24 0x02 loopback](#24-why-loopback-returns-0x96) · [25 Mode 1](#25-mode-1-and-the-falling-edge) |

## APB master timing

Each run uses its own version of [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v). The bench acts as the APB master and supplies the incoming byte. `PWRITE = 1` means the master writes to the interface. With `PWRITE = 0` it reads from the interface.

### 01 Back-to-back configuration writes

**Old · 55 ps**

![Old ModelSim waveform. PENABLE drops at 50 ps before the first completion edge.](waveform-discussion/images/comparison/bus-setup-old.png)

**New · 55 ps**

![New ModelSim waveform. PENABLE covers 55 ps and PSEL stays high for the next setup.](waveform-discussion/images/comparison/bus-setup-new.png)

**Look at 55 ps.** Follow `PENABLE` from 40 ps. It falls at 50 ps in the old run and at 60 ps in the new one. `PREADY` is high just before 55 ps in both.

**Improved.** The new master starts with `PSEL` and `PENABLE` low. It holds the first access through 55 ps, then keeps `PSEL` high and drops `PENABLE` for the next setup. The second write completes at 85 ps.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 55 ps**

![Old ModelSim full signal view for back-to-back configuration writes at 55 ps.](waveform-discussion/images/comparison/bus-setup-old-full.png)

**New · 55 ps**

![New ModelSim full signal view for back-to-back configuration writes at 55 ps.](waveform-discussion/images/comparison/bus-setup-new-full.png)

</details>

### 02 The write completion edge

**Old · 145 ps**

![Old ModelSim waveform. PREADY rises after 135 ps but PENABLE falls before 145 ps.](waveform-discussion/images/comparison/bus-write-old.png)

**New · 155 ps**

![New ModelSim waveform. PSEL, PENABLE and PREADY are high at the 155 ps sampling edge.](waveform-discussion/images/comparison/bus-write-new.png)

**Look at `PSEL`, `PENABLE` and `PREADY` together.** In the old run, `PREADY` rises just after 135 ps. The next rising `PCLK` edge is **145 ps**, but the master has already lowered `PENABLE` at 140 ps.

**Improved.** In the new run the write starts one clock later. All three signals are high at **155 ps**, so the master completes the `0xCF` write and lowers `PENABLE` at 160 ps. Both runs show `send_data` rising at 155 ps. That pulse alone cannot prove the APB write was valid.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 145 ps**

![Old ModelSim full signal view for the write completion edge at 145 ps.](waveform-discussion/images/comparison/bus-write-old-full.png)

**New · 155 ps**

![New ModelSim full signal view for the write completion edge at 155 ps.](waveform-discussion/images/comparison/bus-write-new-full.png)

</details>

### 03 Saving the read byte

**Old · 175 ps**

![Old ModelSim waveform. PRDATA shows FF but PENABLE falls before the 175 ps edge.](waveform-discussion/images/comparison/bus-read-old.png)

**New · 195 ps**

![New ModelSim waveform. read_data latches FF at 195 ps and retains it after PRDATA returns to zero.](waveform-discussion/images/comparison/bus-read-new.png)

**Look at `PENABLE`, `PRDATA` and the new `read_data` row.** In the old run, `PRDATA` shows `FF` from 165 to 175 ps. `PENABLE` falls at 170 ps, so the master misses the completion edge.

**Improved.** At **195 ps** the new master samples `0xFF` while `rd_enb` is high. `PRDATA` then goes to zero, but `read_data` keeps `0xFF`. Both `PSEL` and `PENABLE` fall at 200 ps.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 175 ps**

![Old ModelSim full signal view for saving the read byte at 175 ps.](waveform-discussion/images/comparison/bus-read-old-full.png)

**New · 195 ps**

![New ModelSim full signal view for saving the read byte at 195 ps.](waveform-discussion/images/comparison/bus-read-new-full.png)

</details>

[Back to index](#index)

## APB slave checks

For comparisons 04–18, a temporary testbench drives [spi_apb_interface.v](rtl/spi_apb_interface.v) with the same inputs in both runs. A high `send_data_o` on a rising `PCLK` edge is a request to the shifter. These tests stop at the interface.

### 04 An access that ends too soon

**Old · 135 ps**

![Old ModelSim waveform. The old slave stores CF at 135 ps after the master releases both inputs.](waveform-discussion/images/comparison/early-release-old.png)

**New · 135 ps**

![New ModelSim waveform. apb_done and wr_enb drop at 130 ps and the register stays at zero.](waveform-discussion/images/comparison/early-release-new.png)

**Look at 130–135 ps.** In both tests the master deliberately drops `PSEL_i` and `PENABLE_i` at 130 ps. `PREADY_o` remains high until 135 ps. The old `wr_enb` stays high too, so `SPI_DR` takes `0xCF` and a send follows.

**Fixed.** The new `apb_done` falls with the request at 130 ps. At the marked edge `wr_enb` is low, so the incomplete access has no effect.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 135 ps**

![Old ModelSim full signal view for an access that ends too soon at 135 ps.](waveform-discussion/images/comparison/early-release-old-full.png)

**New · 135 ps**

![New ModelSim full signal view for an access that ends too soon at 135 ps.](waveform-discussion/images/comparison/early-release-new-full.png)

</details>

### 05 Writing SPI_BR while busy

**Old · 135 ps**

![Old ModelSim waveform. PSLVERR is high but SPI_BR changes from 77 to 27.](waveform-discussion/images/comparison/busy-write-old.png)

**New · 135 ps**

![New ModelSim waveform. PSLVERR blocks wr_enb and SPI_BR stays at 77.](waveform-discussion/images/comparison/busy-write-new.png)

**Look at 135 ps.** `tip_i = 1` means SPI is busy. Both slaves raise `PSLVERR_o` for the write of `0x27` to address 2. Check `wr_enb` just before the cursor and `SPI_BR` just after it.

**Fixed.** The old `wr_enb` lets `SPI_BR` change from `0x77` to `0x27` despite the error. The new enable stays low and preserves `0x77`.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 135 ps**

![Old ModelSim full signal view for writing SPI_BR while busy at 135 ps.](waveform-discussion/images/comparison/busy-write-old-full.png)

**New · 135 ps**

![New ModelSim full signal view for writing SPI_BR while busy at 135 ps.](waveform-discussion/images/comparison/busy-write-new-full.png)

</details>

### 06 Reading SPI_BR and retrying

**Old · 175 ps**

![Old ModelSim waveform. The read mux exposes 27 on both the rejected read and the retry.](waveform-discussion/images/comparison/busy-read-old.png)

**New · 175 ps**

![New ModelSim waveform. The read mux stays off during the error and returns 77 on the retry.](waveform-discussion/images/comparison/busy-read-new.png)

**Look at 175 ps, then 225 ps.** The first read returns an error. The old `rd_enb` still exposes `0x27` on `PRDATA_i`. The new read mux stays off and drives zero. Discard the result whenever `PSLVERR_o` is high.

**Fixed.** After `tip_i` falls at 190 ps, both versions allow the retry. The successful read returns `0x27` in the old run and `0x77` in the new one. That difference comes from the [preceding write](#05-writing-spi_br-while-busy).

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 175 ps**

![Old ModelSim full signal view for reading SPI_BR and retrying at 175 ps.](waveform-discussion/images/comparison/busy-read-old-full.png)

**New · 175 ps**

![New ModelSim full signal view for reading SPI_BR and retrying at 175 ps.](waveform-discussion/images/comparison/busy-read-new-full.png)

</details>

### 07 Writing SPI_SR and reserved addresses

**Old · 135 ps**

![Old ModelSim waveform. Writes to addresses 3, 4, 6 and 7 cause four unwanted send pulses.](waveform-discussion/images/comparison/address-old.png)

**New · 135 ps**

![New ModelSim waveform. dr_selected stays low through all four writes and the send output stays low.](waveform-discussion/images/comparison/address-new.png)

**Start at 135 ps.** Address 3 selects `SPI_SR`. The old register logic copies `0xCF` into `SPI_DR` and raises `send_data_o` at 145 ps. Addresses 4, 6 and 7 produce three more pulses.

**Fixed.** There are still four `wr_enb` pulses, but `dr_selected` stays low throughout. Only address 5 can queue a transmit byte. Unwanted requests fall from **four to zero**.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 135 ps**

![Old ModelSim full signal view for writing SPI_SR and reserved addresses at 135 ps.](waveform-discussion/images/comparison/address-old-full.png)

**New · 135 ps**

![New ModelSim full signal view for writing SPI_SR and reserved addresses at 135 ps.](waveform-discussion/images/comparison/address-new-full.png)

</details>

[Back to index](#index)

## Transmit and receive data

Follow `data_mosi_o` for the outgoing byte and `SPI_DR` for the received byte in the new design. `tx_pending` means one byte is waiting for the shifter.

### 08 Changing PWDATA after the write

**Old · 140 ps**

![Old ModelSim waveform. SPI_DR stores CF but the change to 42 prevents a send.](waveform-discussion/images/comparison/bus-data-old.png)

**New · 140 ps**

![New ModelSim waveform. The transmit register holds CF across the PWDATA change and issues one request.](waveform-discussion/images/comparison/bus-data-new.png)

**Look at 140 ps.** The bus changes from `0xCF` to `0x42`, five picoseconds after the write. The old `SPI_DR` still holds `0xCF`, but the comparison with live `PWDATA_i` now fails. `data_mosi_o` stays unknown and `send_data_o` stays low.

**Fixed.** The new `data_mosi_o` starts at zero and captures `0xCF` at 135 ps. It still holds `0xCF` when the request is sampled at **145 ps**. The master can reuse the bus.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 140 ps**

![Old ModelSim full signal view for changing PWDATA after the write at 140 ps.](waveform-discussion/images/comparison/bus-data-old-full.png)

**New · 140 ps**

![New ModelSim full signal view for changing PWDATA after the write at 140 ps.](waveform-discussion/images/comparison/bus-data-new-full.png)

</details>

### 09 Transmitting 0x00

**Old · 145 ps**

![Old ModelSim waveform. Equal zero bytes suppress the request and sptef stays high.](waveform-discussion/images/comparison/zero-old.png)

**New · 145 ps**

![New ModelSim waveform. tx_pending records one write of zero and sptef goes low until 145 ps.](waveform-discussion/images/comparison/zero-new.png)

**Look just left of 145 ps.** `PWDATA_i`, `SPI_DR` and `data_miso_i` all read `00`. The old test `SPI_DR != data_miso_i` fails, leaving `send_data_o` low and `sptef` high. There is no visible change in the byte itself.

**Fixed.** Follow the new `tx_pending` row. It rises on the write at 135 ps, holds the request for one clock and clears at 145 ps. `sptef` goes low for that clock. **Zero is a valid byte.**

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 145 ps**

![Old ModelSim full signal view for transmitting 0x00 at 145 ps.](waveform-discussion/images/comparison/zero-old-full.png)

**New · 145 ps**

![New ModelSim full signal view for transmitting 0x00 at 145 ps.](waveform-discussion/images/comparison/zero-new-full.png)

</details>

### 10 One write followed by an echo

**Old · 175 ps**

![Old ModelSim waveform. One write produces two sends and the echoed FF is cleared before the read.](waveform-discussion/images/comparison/echo-old.png)

**New · 175 ps**

![New ModelSim waveform. The echo stays in SPI_DR until the read and only one send occurs.](waveform-discussion/images/comparison/echo-new.png)

**Look at 175 ps.** Count `wr_enb` pulses first, then `send_data_o` pulses. The old run has one write but two requests. After the echo, `SPI_DR` still matches `PWDATA_i` and `data_miso_i` falls to zero at 170 ps. Both old comparisons pass again.

**Fixed.** Reception leaves `tx_pending` clear. There is one request, and the master reads `0xFF` at 205 ps. The old failure could occur with **any nonzero echo** while the same write byte stayed on the bus.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 175 ps**

![Old ModelSim full signal view for one write followed by an echo at 175 ps.](waveform-discussion/images/comparison/echo-old-full.png)

**New · 175 ps**

![New ModelSim full signal view for one write followed by an echo at 175 ps.](waveform-discussion/images/comparison/echo-new-full.png)

</details>

### 11 Two writes of the same byte

**Old · 195 ps**

![Old ModelSim waveform. Two writes of 75 produce two delayed requests.](waveform-discussion/images/comparison/repeat-old.png)

**New · 195 ps**

![New ModelSim waveform. Two writes of 75 produce two requests even though PWDATA never changes between them.](waveform-discussion/images/comparison/repeat-new.png)

**Look at the second write at 195 ps.** `PWDATA_i` stays at `0x75` between writes. Compare the [echo](#10-one-write-followed-by-an-echo) with the two separate `wr_enb` pulses here. The master writes at 135 and 195 ps.

**Correct in both.** Two writes should produce two requests. The old requests begin at 145 and 205 ps. The new ones begin one clock earlier, at 135 and 195 ps. Each accepted write sets `tx_pending`, even when the byte repeats.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 195 ps**

![Old ModelSim full signal view for two writes of the same byte at 195 ps.](waveform-discussion/images/comparison/repeat-old-full.png)

**New · 195 ps**

![New ModelSim full signal view for two writes of the same byte at 195 ps.](waveform-discussion/images/comparison/repeat-new-full.png)

</details>

### 12 Sending and receiving on one edge

**Old · 145 ps**

![Old ModelSim waveform. The transmit branch clears SPI_DR and loses the incoming 96.](waveform-discussion/images/comparison/simultaneous-old.png)

**New · 145 ps**

![New ModelSim waveform. A5 remains on the transmit path while SPI_DR captures 96.](waveform-discussion/images/comparison/simultaneous-new.png)

**Look at 145 ps.** `receive_data_i` is high for one clock with `data_miso_i = 0x96`. The old transmit branch moves `0xA5` out of `SPI_DR` and clears it. The receive branch misses its only chance to store `0x96`.

**Fixed.** The new request hands off `0xA5` from `data_mosi_o` while `SPI_DR` captures `0x96`. Check `PRDATA_i` just before **185 ps**. The read returns `0x96` instead of `0x00`.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 145 ps**

![Old ModelSim full signal view for sending and receiving on one edge at 145 ps.](waveform-discussion/images/comparison/simultaneous-old-full.png)

**New · 145 ps**

![New ModelSim full signal view for sending and receiving on one edge at 145 ps.](waveform-discussion/images/comparison/simultaneous-new-full.png)

</details>

[Back to index](#index)

## When a byte can start

A saved byte waits for three conditions. The master must be enabled, SPI must be idle and the operating mode must allow the clock to run.

### 13 Protecting a byte in Stop mode

**Old · 175 ps**

![Old ModelSim waveform. A second write overwrites 75 with 22 in Stop mode.](waveform-discussion/images/comparison/pending-old.png)

**New · 175 ps**

![New ModelSim waveform. PSLVERR rejects 22 and 75 remains pending until Wait mode allows a send.](waveform-discussion/images/comparison/pending-new.png)

**Look at 175 ps.** With `spi_mode_o = 10` (Stop), `0x75` has been waiting since 135 ps. The old interface accepts a second write of `0x22` into the same register. The original byte is lost.

**Fixed.** In the new run `PSLVERR_o` is high and `wr_enb` is low on the second write. `data_mosi_o` keeps `0x75`. When the mode changes to `01` (Wait) at 225 ps with `spiswai_o = 0`, the pending byte gets one request.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 175 ps**

![Old ModelSim full signal view for protecting a byte in Stop mode at 175 ps.](waveform-discussion/images/comparison/pending-old-full.png)

**New · 175 ps**

![New ModelSim full signal view for protecting a byte in Stop mode at 175 ps.](waveform-discussion/images/comparison/pending-new-full.png)

</details>

### 14 Wait mode and SPISWAI

**Old · 175 ps**

![Old ModelSim waveform. The send request starts while SPISWAI is high in Wait mode.](waveform-discussion/images/comparison/wait-old.png)

**New · 175 ps**

![New ModelSim waveform. tx_mode_ok enables the saved byte only after SPISWAI falls.](waveform-discussion/images/comparison/wait-new.png)

**Look at `spiswai_o` at 175 ps.** This test holds `spi_mode_o` at `01` to isolate Wait mode. The old interface raises `send_data_o` at 145 ps while `spiswai_o = 1`, when the serial clock would be stopped.

**Fixed.** The new interface keeps `0xC3` pending. At 175 ps `spiswai_o` falls, `tx_mode_ok` rises and the request becomes available for the 185 ps edge. Run allows either `SPISWAI` value. Wait requires zero.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 175 ps**

![Old ModelSim full signal view for wait mode and SPISWAI at 175 ps.](waveform-discussion/images/comparison/wait-old-full.png)

**New · 175 ps**

![New ModelSim full signal view for wait mode and SPISWAI at 175 ps.](waveform-discussion/images/comparison/wait-new-full.png)

</details>

### 15 Enabling the SPI master

**Old · 175 ps**

![Old ModelSim waveform. The request for B6 occurs with mstr_o low.](waveform-discussion/images/comparison/master-old.png)

**New · 175 ps**

![New ModelSim waveform. B6 stays pending until the control write enables the master.](waveform-discussion/images/comparison/master-new.png)

**Look at 175 ps.** The SPI bus is idle throughout. In the old run the `0xB6` request has already ended by the time `mstr_o` rises. An inactive master could miss it.

**Fixed.** The control write of `0x50` raises `mstr_o`. Only then does the new `send_data_o` rise. `data_mosi_o` still holds `0xB6`, ready for the 185 ps edge.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 175 ps**

![Old ModelSim full signal view for enabling the SPI master at 175 ps.](waveform-discussion/images/comparison/master-old-full.png)

**New · 175 ps**

![New ModelSim full signal view for enabling the SPI master at 175 ps.](waveform-discussion/images/comparison/master-new-full.png)

</details>

### 16 Busy asserted after the write

**Old · 145 ps**

![Old ModelSim waveform. The old request is high at 155 ps while tip_i is high.](waveform-discussion/images/comparison/late-busy-old.png)

**New · 145 ps**

![New ModelSim waveform. The pending byte survives the busy interval and is sampled once at 175 ps.](waveform-discussion/images/comparison/late-busy-new.png)

**Look at 145 ps.** The test raises `tip_i` at 140 ps, after the `0x60` write. The old request rises at 145 ps and is high at the 155 ps edge while SPI is busy. The new request falls at 140 ps and `tx_pending` stays high.

**Fixed.** Count **rising `PCLK` edges that sample a high request**. The short high interval from just after 135 to 140 ps contains none. Once `tip_i` falls at 170 ps, exactly one edge takes the byte, at **175 ps**.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 145 ps**

![Old ModelSim full signal view for busy asserted after the write at 145 ps.](waveform-discussion/images/comparison/late-busy-old-full.png)

**New · 145 ps**

![New ModelSim full signal view for busy asserted after the write at 145 ps.](waveform-discussion/images/comparison/late-busy-new-full.png)

</details>

[Back to index](#index)

## Status flags

In `SPI_SR`, bit 5 (`sptef`) reports an empty transmit buffer. Bit 7 (`spif`) is the receive flag.

### 17 Why SPTEF can stay high during a frame

**Old · 175 ps**

![Old ModelSim waveform. Receiving FF clears sptef and gives SPI_SR equal to 80.](waveform-discussion/images/comparison/tx-empty-old.png)

**New · 175 ps**

![New ModelSim waveform. The transmit slot stays free after reception and SPI_SR becomes A0.](waveform-discussion/images/comparison/tx-empty-new.png)

**Look at 175 ps.** Both runs store `0xFF` in `SPI_DR`. The old logic treats that received byte as a full transmit buffer. `sptef` falls and `SPI_SR` reads `0x80`. Earlier, the outgoing `0xCF` even raised `spif` at 135 ps before any receive pulse.

**Fixed for `SPTEF`.** The new transmit slot is free from 145 ps onward, including the busy interval from 150 to 170 ps. At 175 ps `spif` and `sptef` are both high, giving `0xA0`. An empty transmit slot and a completed serial frame are separate events.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 175 ps**

![Old ModelSim full signal view for why SPTEF can stay high during a frame at 175 ps.](waveform-discussion/images/comparison/tx-empty-old-full.png)

**New · 175 ps**

![New ModelSim full signal view for why SPTEF can stay high during a frame at 175 ps.](waveform-discussion/images/comparison/tx-empty-new-full.png)

</details>

### 18 Why SPIF misses a received zero

**Old · 235 ps**

![Old ModelSim waveform. spif remains high after a read and falls when a zero arrives.](waveform-discussion/images/comparison/rx-status-old.png)

**New · 235 ps**

![New ModelSim waveform. spif still follows the byte value and misses the second receive event.](waveform-discussion/images/comparison/rx-status-new.png)

**Look at 215 ps, then 235 ps.** The master reads `0xFF` at 215 ps, but `spif` stays high. At the marker, `receive_data_i` announces another byte. This time the byte is `0x00` and `spif` falls.

**Still open in both.** The flag follows `SPI_DR != 0`. A valid zero looks the same as an empty register. A receive event should set the flag, and the design still needs a defined way to clear it after a read.

<details>
<summary>Full signal view · APB bus, state, registers and SPI signals</summary>

**Old · 235 ps**

![Old ModelSim full signal view for why SPIF misses a received zero at 235 ps.](waveform-discussion/images/comparison/rx-status-old-full.png)

**New · 235 ps**

![New ModelSim full signal view for why SPIF misses a received zero at 235 ps.](waveform-discussion/images/comparison/rx-status-new-full.png)

</details>

[Back to index](#index)

## Clock divider and shift count

A temporary bench connects [spi_baud_generator.v](rtl/spi_baud_generator.v), [spi_slave_select.v](rtl/spi_slave_select.v) and [spi_shifter.v](rtl/spi_shifter.v). It starts each transfer directly with `send_data_i`, loops MOSI back to MISO and sends `0x96` MSB first. `SPI_BR` labels give the equivalent divider settings with `sppr_i = 0`. Mode 0 applies through comparison 24.

The bench counts `samples` and `sends` on rising `PCLK` edges with `ss_o = 0` and the corresponding receive or send strobe high. Both counters belong to the testbench.

### 19 Four clocks per SCLK half-period

**Old · 85 ps**

![Old ModelSim waveform. A full divisor of eight gives four PCLK cycles per SCLK toggle.](waveform-discussion/images/comparison/divider-old.png)

**New · 85 ps**

![New ModelSim waveform. half_period_s equals four and the SCLK edges stay in the same places.](waveform-discussion/images/comparison/divider-new.png)

**Look at 85 and 125 ps.** `BaudRateDivisor` is 8, while `BaudRateDivisor_o` is 4. Watch `count_s` run through `0, 1, 2, 3` and return to zero at each `sclk_o` transition.

**Unchanged as intended.** The new `half_period_s` row names the value already used by the counter. The two SCLK edges are still 40 ps apart, exactly four `PCLK` periods. This checks clock spacing. The next pairs check when data moves.

<details>
<summary>Full signal view · slave select, clock divider, shifter and data</summary>

**Old · 85 ps**

![Old ModelSim full signal view for four clocks per SCLK half-period at 85 ps.](waveform-discussion/images/comparison/divider-old-full.png)

**New · 85 ps**

![New ModelSim full signal view for four clocks per SCLK half-period at 85 ps.](waveform-discussion/images/comparison/divider-new-full.png)

</details>

### 20 SPI_BR 0x00 and the missing send pulse

**Old · 215 ps**

![Old ModelSim waveform. MOSI stays low for the frame and the receive counter reaches nine.](waveform-discussion/images/comparison/fastest-old.png)

**New · 215 ps**

![New ModelSim waveform. The send strobe is still absent and SCLK rises as slave select is released.](waveform-discussion/images/comparison/fastest-new.png)

**Look across `mosi_send_sclk_o`, then at 215 ps.** It stays low for the entire frame. `samples` reaches 9 by 205 ps. Count 16 SCLK transitions while `ss_o` is low. At the marker, SCLK rises again as `ss_o` goes high. Readback is `0x00`.

**Still open in both.** With a half-period of 1, the send threshold `1 - 2` underflows. The receive threshold `1 - 1` matches the idle count of zero, leaving the receive strobe high for both 55 and 65 ps. The shifter takes nine samples without a single transmit shift.

<details>
<summary>Full signal view · slave select, clock divider, shifter and data</summary>

**Old · 215 ps**

![Old ModelSim full signal view for SPI_BR 0x00 and the missing send pulse at 215 ps.](waveform-discussion/images/comparison/fastest-old-full.png)

**New · 215 ps**

![New ModelSim full signal view for SPI_BR 0x00 and the missing send pulse at 215 ps.](waveform-discussion/images/comparison/fastest-new-full.png)

</details>

### 21 SPI_BR 0x01 and the first two shifts

**Old · 65 ps**

![Old ModelSim waveform. count1_s advances twice before the first SCLK rise has finished.](waveform-discussion/images/comparison/extra-shift-old.png)

**New · 65 ps**

![New ModelSim waveform. The idle send flag still causes two advances by the first SCLK rise.](waveform-discussion/images/comparison/extra-shift-new.png)

**Start before `ss_o` falls at 45 ps.** The send strobe is already high. `count1_s` moves from 7 to 6 at 55 ps, then from 6 to 5 at **65 ps**, the first rising SCLK edge. `mosi_o` goes high and then low.

**Still open in both.** The half-period is 2, so the send threshold `2 - 2` matches the idle counter value. The shifter has advanced twice by the first sampling edge. Follow the same transfer to its [last shift](#22-spi_br-0x01-and-the-ninth-shift).

<details>
<summary>Full signal view · slave select, clock divider, shifter and data</summary>

**Old · 65 ps**

![Old ModelSim full signal view for SPI_BR 0x01 and the first two shifts at 65 ps.](waveform-discussion/images/comparison/extra-shift-old-full.png)

**New · 65 ps**

![New ModelSim full signal view for SPI_BR 0x01 and the first two shifts at 65 ps.](waveform-discussion/images/comparison/extra-shift-new-full.png)

</details>

### 22 SPI_BR 0x01 and the ninth shift

**Old · 375 ps**

![Old ModelSim waveform. Nine shifts turn the transmitted 96 into 2D on loopback.](waveform-discussion/images/comparison/rotated-old.png)

**New · 375 ps**

![New ModelSim waveform. The ninth shift and the incorrect loopback byte 2D remain.](waveform-discussion/images/comparison/rotated-new.png)

**Look at `sends` before the 375 ps marker.** The eighth shift at 305 ps wraps `count1_s` from 0 to 7. At 345 ps it advances again to 6. The test counter reads **9** and `temp_reg_s` becomes `0x2D` at 355 ps.

**Still open in both.** At 375 ps `receive_data_o` goes high and `data_miso_o` presents `0x2D`. The intended byte was `0x96`. The extra shift has rotated `1001 0110` into `0010 1101`.

<details>
<summary>Full signal view · slave select, clock divider, shifter and data</summary>

**Old · 375 ps**

![Old ModelSim full signal view for SPI_BR 0x01 and the ninth shift at 375 ps.](waveform-discussion/images/comparison/rotated-old-full.png)

**New · 375 ps**

![New ModelSim full signal view for SPI_BR 0x01 and the ninth shift at 375 ps.](waveform-discussion/images/comparison/rotated-new-full.png)

</details>

[Back to index](#index)

## MOSI timing

Keep the divider at `SPI_BR = 0x02`. Compare the first bit and the last bit in Mode 0, then change only `cpha_i` to 1 for Mode 1.

### 23 SPI_BR 0x02 and the first MOSI bit

**Old · 85 ps**

![Old ModelSim waveform. The MSB of 96 reaches MOSI on the first rising edge at 85 ps.](waveform-discussion/images/comparison/first-bit-old.png)

**New · 85 ps**

![New ModelSim waveform. The first bit still changes on the sampling edge and the shifter reads it at 95 ps.](waveform-discussion/images/comparison/first-bit-new.png)

**Look at the space between 45 and 85 ps.** `shift_register_s` already holds `0x96`, whose first bit is 1. `mosi_send_sclk_o` rises at 75 ps. The shifter acts one `PCLK` later, so `mosi_o` and `sclk_o` rise together at **85 ps**.

**Still open in both.** Mode 0 needs that first bit stable before the rising edge. The internal receive path waits until 95 ps, when `temp_reg_s` becomes `0x80`. That delay explains how the [loopback check](#24-why-loopback-returns-0x96) can pass.

<details>
<summary>Full signal view · slave select, clock divider, shifter and data</summary>

**Old · 85 ps**

![Old ModelSim full signal view for SPI_BR 0x02 and the first MOSI bit at 85 ps.](waveform-discussion/images/comparison/first-bit-old-full.png)

**New · 85 ps**

![New ModelSim full signal view for SPI_BR 0x02 and the first MOSI bit at 85 ps.](waveform-discussion/images/comparison/first-bit-new-full.png)

</details>

### 24 Why loopback returns 0x96

**Old · 645 ps**

![Old ModelSim waveform. Six sampling edges change MOSI and the bits just before the rises form 4B.](waveform-discussion/images/comparison/loopback-old.png)

**New · 645 ps**

![New ModelSim waveform. The diagnostic byte is still 4B even though the receive output shows 96.](waveform-discussion/images/comparison/loopback-new.png)

**Look at the eighth SCLK rise at 645 ps.** `mosi_o` falls on that edge. The testbench records the MOSI values immediately **before** each rise in `pre_bit` and counts changes **on** those rises in `late`. One picosecond after the marker they show `0x4B` and **6**.

**Readback passes. Timing is still open.** At 695 ps the internal loopback returns `0x96` because it samples one `PCLK` later. MOSI changed on six of eight sampling edges. `0x4B` describes the levels just before those edges. An external device’s actual readback is unknown.

<details>
<summary>Full signal view · slave select, clock divider, shifter and data</summary>

**Old · 645 ps**

![Old ModelSim full signal view for why loopback returns 0x96 at 645 ps.](waveform-discussion/images/comparison/loopback-old-full.png)

**New · 645 ps**

![New ModelSim full signal view for why loopback returns 0x96 at 645 ps.](waveform-discussion/images/comparison/loopback-new-full.png)

</details>

### 25 Mode 1 and the falling edge

**Old · 125 ps**

![Old ModelSim waveform. In Mode 1 the first MOSI bit changes at 125 ps as SCLK falls.](waveform-discussion/images/comparison/falling-edge-old.png)

**New · 125 ps**

![New ModelSim waveform. The falling-edge strobes still place the MOSI transition on the sampling edge.](waveform-discussion/images/comparison/falling-edge-new.png)

**Compare 85 and 125 ps.** With `cpol_i = 0` and `cpha_i = 1`, the first rising edge at 85 ps is the launch edge. MOSI stays low. `mosi_send_sclk0_o` rises at 115 ps, then `mosi_o` finally rises as `sclk_o` falls at **125 ps**.

**Still open in both.** The first bit of `0x96` should already be high before that falling edge. The internal shifter waits until 135 ps to store it in `temp_reg_s`. The same one-clock delay seen in [Mode 0](#23-spi_br-0x02-and-the-first-mosi-bit) affects the other strobe path.

<details>
<summary>Full signal view · slave select, clock divider, shifter and data</summary>

**Old · 125 ps**

![Old ModelSim full signal view for Mode 1 and the falling edge at 125 ps.](waveform-discussion/images/comparison/falling-edge-old-full.png)

**New · 125 ps**

![New ModelSim full signal view for Mode 1 and the falling edge at 125 ps.](waveform-discussion/images/comparison/falling-edge-new-full.png)

</details>

[Back to index](#index)

## Simulation and references

ModelSim Intel FPGA Starter Edition 2020.1 ran both revisions at 1 ps resolution. The screenshots show ModelSim’s Wave pane with the saved simulation results loaded. The focused and full views use the same time window and cursor for each run. The code notes include the [remaining timing and flag checks](changes%20that%20I%20am%20making.md#todo).

[APB transfer rules and Maven Silicon session references](waveform-discussion/README.md#evidence-and-references) · [Back to index](#index) · [Project README](README.md)
