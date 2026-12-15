# APB interface waveforms

[Waveform index](README.md) · [spi_apb_interface.v](../rtl/spi_apb_interface.v) · [spi_apb_slave_tb.v](../tb/spi_apb_slave_tb.v) · [Revision](#revision)

The original bench changed the registers without completing a single APB handshake. The corrected bench completes **four writes and one read** with the same RTL. Compare the new timing plot with the [six original screenshots](#original-run).

## Questions

| Question | Where to look |
| --- | --- |
| [When does the master complete a transfer?](#when-does-the-master-complete-a-transfer) | Corrected run, 155 and 195 ps |
| [Why is PREADY still low?](#why-is-pready-still-low) | 65, 72 and 75 ps |
| [Why does CR2 store 02 instead of C2?](#why-does-cr2-store-02-instead-of-c2) | Cursors at 84 and 201 ps |
| [Who generates wr_enb?](#who-generates-wr_enb) | 135 ps, entry into ENABLE |
| [Which edge writes CF?](#which-edge-writes-cf) | 140 and 145 ps, end of ENABLE |
| [Why does FF wait until 165 ps?](#why-does-ff-wait-until-165-ps) | 150 ps stimulus and the next two rising edges |
| [Does SPIF prove a byte arrived?](#does-spif-prove-a-byte-arrived) | Reset, outgoing CF and incoming FF |
| [What if the byte is zero or the receive pulse is shorter?](#what-if-the-byte-is-zero-or-the-receive-pulse-is-shorter) | Controlled receive comparisons |

## When does the master complete a transfer?

**Look just before the rising edge of `PCLK`.** The master needs `PSEL`, `PENABLE` and `PREADY` high together. If `PREADY` rises just after the edge, the master holds the address, direction, select, enable and write data steady until the next rising edge. See [Arm AMBA APB, chapter 3](https://documentation-service.arm.com/static/60d5b505677cf7536a55c245#page=21).

![Corrected ModelSim trace with PSEL, PENABLE and PREADY high before 155 and 195 ps. At 195 ps read_data captures FF as PRDATA returns to zero.](images/apb-interface/apb-completion.png)

*15 December 2026 · ModelSim 2020.1 · The yellow markers show the two completed accesses to `SPI_DR` at address `101`. The three configuration writes completed earlier at 55, 85 and 115 ps.*

| Time | What to check in the corrected run |
| --- | --- |
| 145 ps ↑ | `PREADY` is still low when the master samples it. It rises just after the edge. `PENABLE` stays high. |
| **155 ps ↑** | `PWRITE = 1`. The master sends `CF` on `PWDATA` and the APB slave stores it in `SPI_DR`. The bench lowers `PENABLE` and `PSEL` at 160 ps. |
| 175 ps ↑ | The transmit path takes `CF`. `send_data` rises and `SPI_DR` clears. |
| 185 ps ↑ | The receive path stores `FF`. `PRDATA` and `PREADY` settle after this edge. |
| **195 ps ↑** | `PWRITE = 0`. The master copies `PRDATA` into `read_data`. The bus output returns to `00` while the saved byte stays `FF`. The bench releases the bus at 200 ps. |

[`apb_access`](../tb/spi_apb_slave_tb.v#L73-L85) checks `PREADY` at each rising edge. The [read task](../tb/spi_apb_slave_tb.v#L143-L156) saves the byte immediately when that wait ends. [`apb_idle`](../tb/spi_apb_slave_tb.v#L87-L93) lowers both controls on the following falling edge. For [consecutive configuration writes](../tb/spi_apb_slave_tb.v#L95-L126), `PSEL` stays high and `PENABLE` goes low for the next setup cycle.

## Original run

The screenshots, comparison runs and times below use [the original testbench at c04f56a](https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v). Here `wr_enb` rises just after 135 ps. At 145 ps the cursor shows `CF` in `SPI_DR` even though `PENABLE` went low early. Follow the bus pins and the internal write enable separately.

### Why is PREADY still low?

![ModelSim at 72 ps with PSEL and PENABLE high, STATE at 01 and PREADY low](images/apb-interface/apb-setup-72ps.png)

**At 65 ps the bus is still in Setup.** The screenshot cursor is a little later, at **72 ps**. By then the bus has entered Access, but the internal state register still holds `01`. That explains why both observations show `PREADY = 0`.

| Time | Bus pins | Internal state and response |
| --- | --- | --- |
| 60 ps | The bench selects address `001` with `PWDATA = C2`. | `PSEL = 1`, `PENABLE = 0`. |
| 65 ps ↑ | `PENABLE` is still low. | `STATE` stays in `SETUP` (`01`). |
| 70–72 ps | `PENABLE` rises at 70 ps. | `next_state` changes to `ENABLE`. The registered `STATE` still says `SETUP`. |
| 75 ps ↑ | The request is still present. | `STATE` becomes `ENABLE` (`10`). `PREADY` and `wr_enb` rise. |

`PREADY` tells the APB requester whether the peripheral can complete the access. The [state machine and output logic](../rtl/spi_apb_interface.v#L66-L108) decode it from `STATE == ENABLE`. The word **Access** describes the APB phase. This version of the RTL names the corresponding internal state **ENABLE**.

There is a second state machine here. At 65 ps, [the SPI operating mode](../rtl/spi_apb_interface.v#L189-L224) actually does change from Wait to Run because the earlier CR1 write set `spe`. That change has no direct control over `PREADY`.

### Why does CR2 store 02 instead of C2?

![ModelSim cursors at 84 and 201 ps with C2 on PWDATA before the CR2 register changes to 02](images/apb-interface/apb-cursors-84-201ps.png)

At the first yellow cursor, **84 ps**, `PREADY` and `wr_enb` are high, but `SPI_CR_2` is still `00`. Move one picosecond to the right. At **85 ps** the register samples the write and stores only the writable bits. The [register masks](../rtl/spi_apb_interface.v#L40-L42) and [address decoder](../rtl/spi_apb_interface.v#L113-L127) explain all three configuration writes.

| Address | Register | Input | Operation | Result after the edge |
| --- | --- | --- | --- | --- |
| `000` | `SPI_CR_1` | `F4` | Direct write | `04 → F4` at 55 ps |
| `001` | `SPI_CR_2` | `C2` | `1100_0010 & 0001_1011` | `00 → 02` at 85 ps |
| `010` | `SPI_BR` | `27` | `0010_0111 & 0111_0111` | `00 → 27` at 115 ps |

CR2 retains bit 1, which drives `spiswai_o`. In CR1, `F4` sets the master and enable bits. The baud register here contains `27`. The [standalone baud test](baud-generator.md#why-does-sclk-stop-in-wait-mode) drives its own divider inputs.

**How do I add the yellow lines?** In the ModelSim Wave window, use **Insert Cursor** or **Add → To Wave → Cursor**. Drag the cursors to two events. The bottom ruler shows **117 ps** between 84 and 201 ps. To measure the write delay, put them at 75 and 85 ps instead. The difference is one `PCLK` period.

### Who generates wr_enb?

![ModelSim at 135 ps showing address 101, data CF, wr_enb high and SPI_DR still 00](images/apb-interface/apb-enable-135ps.png)

**The APB slave generates it locally.** The requester drives `PSEL`, `PENABLE`, `PWRITE`, the address and the write data. The [interface](../rtl/spi_apb_interface.v#L102-L108) uses the registered state to produce these signals.

| Signal | Condition in this RTL | What it controls |
| --- | --- | --- |
| `PREADY_o` | `STATE == ENABLE` | Ready response to the APB requester |
| `wr_enb` | `PWRITE_i && (STATE == ENABLE)` | Local register write |
| `rd_enb` | `!PWRITE_i && (STATE == ENABLE)` | Local readback multiplexer |
| `PSLVERR_o` | `tip_i` during `ENABLE`, zero otherwise | Error response if a transfer is in progress |

At 135 ps the address is `101`, the data is `CF` and `PENABLE` is high. **Before** that rising edge, `STATE = SETUP` and `wr_enb = 0`. **After** the edge, `STATE = ENABLE` and `wr_enb = 1`. The write logic already sampled zero. This is why the selected row reads 1 while the register still holds `00`.

### Which edge writes CF?

![ModelSim at 145 ps with SPI_DR equal to CF, STATE back at 01 and PREADY low](images/apb-interface/apb-write-145ps.png)

**145 ps writes the byte.** Just before this edge, the internal state is still `ENABLE` and `wr_enb = 1`. The write block queues `SPI_DR <= PWDATA_i`. On the same edge the state machine queues its return to `SETUP`. Once both updates settle, the cursor shows `CF` beside a low `PREADY`. The CR1 write at 55 ps follows the same pattern.

**Does that prove a valid APB transfer?** The [original write task](https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v#L149-L173) lowers `PENABLE` at **140 ps**. At 135 ps, `PREADY` was low just before the edge. At 145 ps, `PENABLE` is already low. Neither rising edge samples `PSEL`, `PENABLE` and `PREADY` high together.

The register still changes because `wr_enb` depends on the stored state and `PWRITE_i`. An APB requester must hold the access signals through the rising edge that completes the transfer. This distinction also matters on the read below. See [Arm AMBA APB Protocol Specification, §3.1.2, Figure 3-2](https://documentation-service.arm.com/static/60d5b505677cf7536a55c245#page=21).

[Back to questions](#questions)

### Why does FF wait until 165 ps?

![ModelSim at 150 ps with receive_data high, miso_data FF and the previous CF still in SPI_DR](images/apb-interface/apb-receive-150ps.png)

At the cursor the [original bench drives](https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v#L197-L211) `miso_data = FF` and `receive_data = 1`. The clock has just **fallen**. There are 5 ps until the next rising edge. The extra 10 ps comes from the order of the [three competing branches](../rtl/spi_apb_interface.v#L120-L138).

![ModelSim data plot showing the APB write enable, CF handoff, FF capture and readback across four rising edges](images/apb-interface/apb-handoff.png)

| Rising edge | What the block samples | What changes after the edge |
| --- | --- | --- |
| 135 ps | `wr_enb = 0` | The write enable rises. `SPI_DR` stays `00`. |
| 145 ps | `wr_enb = 1`, address `101` | The APB write stores `CF`. |
| 155 ps | `SPI_DR` equals `PWDATA` (`CF`) and differs from `miso_data` (`FF`). | The transmit branch wins. `send_data` rises, `mosi_data` takes `CF` and `SPI_DR` clears. |
| 165 ps | `SPI_DR = 00` no longer matches `CF`. `receive_data` is still high. | The receive branch stores `FF`. `send_data` falls and the read mux shows `FF`. |
| 175 ps | The state leaves `ENABLE`. | `PRDATA` returns to `00`. `SPI_DR` keeps `FF`. |

**Does a received byte need `wr_enb`?** No. The SPI receive path can update the same register independently. With reset released, an APB write takes priority, followed by transmit, then receive. The latter two require Run or Wait. If `receive_data` were high only at 155 ps, this example would miss the incoming byte. Here it stays high until 190 ps.

**Where does the byte go?** `mosi_data` carries eight parallel bits to the shifter. The serial pin is `mosi_o`. In the opposite direction, [the read mux](../rtl/spi_apb_interface.v#L143-L155) exposes `SPI_DR` at address `101` while `rd_enb` is high. The [original read task](https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v#L175-L195) drops `PENABLE` at 170 ps, so the visible `FF` window alone cannot establish that an APB master sampled it.

### Does SPIF prove a byte arrived?

![ModelSim with cursors at 20 and 145 ps comparing SPI_SR, spif and sptef before and after the outgoing write](images/apb-interface/apb-status-20ps.png)

**Look at 145 ps first.** `SPIF` is already high, yet the bench does not drive `receive_data` until 150 ps. That one observation rules out using this flag alone as proof of reception in this implementation.

- **SPIF** is the SPI interrupt flag, bit 7. Its intended use is to indicate a completed transfer.
- **SPTEF** is the SPI transmit buffer empty flag, bit 5. It indicates room for another transmit byte. Emptying a transmit buffer and finishing a serial transfer are different events.

| Time | `SPI_DR` | `SPIF` | `SPTEF` | `SPI_SR` | Reason |
| --- | --- | --- | --- | --- | --- |
| 20 ps | `00` | 0 | 1 | `20` | Reset released, register empty |
| 145 ps | `CF` | 1 | 0 | `80` | Outgoing byte written |
| 155 ps | `00` | 0 | 1 | `20` | Outgoing byte handed off |
| 165 ps | `FF` | 1 | 0 | `80` | Incoming byte copied |

[The status block](../rtl/spi_apb_interface.v#L227-L251) forces `SPI_SR = 20` during reset. After reset it tests whether `SPI_DR` is zero. With `modf = 0` here, that gives the two values above. That makes a valid zero byte worth testing.

### What if the byte is zero or the receive pulse is shorter?

![Three ModelSim runs comparing received FF, received 00 and an FF request that ends before the receive edge](images/apb-interface/apb-receive-checks.png)

The top group repeats the original test. Each additional run changes just one input with a ModelSim force. Read all three groups at **165 ps**, when the transmit condition is finally false.

| Run | Only change from the bench | Result at 165 ps |
| --- | --- | --- |
| Bench | None | `receive_data = 1`, `SPI_DR = FF`, `SPIF = 1`. |
| Zero | Drive `miso_data = 00` at 150 ps. | The receive branch writes zero. `SPI_DR` was already zero, so it stays flat. `SPIF = 0`, `SPTEF = 1`. |
| Short | End `receive_data` at 160 ps, keeping `miso_data = FF`. | The receive branch misses the pulse. `SPI_DR = 00`, `SPIF = 0`, `SPTEF = 1`. |

The last two outputs look identical. One run accepted a zero and the other lost a request. **Check the receive qualifier and the branch priority alongside the data.** A separate valid flag could distinguish those cases.

<details>
<summary>Repeat the comparison without editing the bench</summary>

Use the [original source at c04f56a](https://github.com/kapiltrip/APB-SPI-Master/tree/c04f56ad29c922b2bb13329ea8713c4ae6ea7910) with the [simulation instructions](../README.md#run-a-simulation). Load `spi_apb_slave_tb`. Before `run -all`, apply **one** of these commands from time zero. Reload the bench before trying the other case.

```tcl
force -freeze sim:/spi_apb_slave_tb/miso_data 8'h00 150ps
```

```tcl
force -freeze sim:/spi_apb_slave_tb/receive_data 0 160ps
```

</details>

## Revision

<details>
<summary>If PREADY rises just after 135 ps, when should the master lower PENABLE?</summary>

Hold `PENABLE` high through **145 ps**, the next rising edge, assuming `PSEL` and `PREADY` remain high. With this bench's falling-edge stimulus, lower `PENABLE` at **150 ps**. The [corrected run](#when-does-the-master-complete-a-transfer) starts the data write one clock later, so those two events occur at 155 and 160 ps.

</details>

<details>
<summary>At 135 ps, which value of wr_enb did the register actually sample?</summary>

Zero. The high value displayed at 135 ps is the result of entering `ENABLE`. The write uses that high level at [145 ps](#which-edge-writes-cf).

</details>

<details>
<summary>If receive_data went low at 160 ps, would FF enter SPI_DR?</summary>

No. The transmit branch wins at 155 ps and the receive request would be gone by [165 ps](#why-does-ff-wait-until-165-ps).

</details>

<details>
<summary>Can the same SPI_SR value mean either a valid receive or a missed pulse?</summary>

Yes. A received zero and a missed request can both leave `SPI_SR = 20`. Compare the [three receive cases](#what-if-the-byte-is-zero-or-the-receive-pulse-is-shorter) and check `receive_data` at the 165 ps edge.

</details>

[Source notes](README.md#evidence-and-references) · [Arm AMBA APB, chapter 3](https://documentation-service.arm.com/static/60d5b505677cf7536a55c245#page=20) · *ModelSim User’s Manual*, v2020.1, pp. 315–316 · Maven Silicon, 2 December, slide 20 and 9 December, 29:34, 1:39:19 and 1:48:39.

[Back to questions](#questions) · [Waveform index](README.md) · [Next · Baud generator](baud-generator.md)
