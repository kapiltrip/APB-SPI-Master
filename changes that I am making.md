# Changes that I am making

[spi_apb_interface.v](#spi_apb_interfacev) · [spi_apb_slave_tb.v](#spi_apb_slave_tbv) · [spi_baud_generator.v](#spi_baud_generatorv) · **[Resume at TODO](#todo)**

## 15 December 2026

**Track the byte and its enable separately.** In the [APB waveform](waveform-discussion/apb-interface.md#when-does-the-master-complete-a-transfer), `wr_enb` lets the interface accept `0xCF` at **155 ps**. The shifter can load it when `send_data_o` is sampled at **165 ps**. At **195 ps**, `rd_enb` lets the APB master read `0xFF`, supplied by the testbench.

### [spi_apb_interface.v](rtl/spi_apb_interface.v#L110-L200)

1. **A register could change after the master dropped `PENABLE_i`.**

   The [old write enable](https://github.com/kapiltrip/APB-SPI-Master/blob/706a62ed92c4382069c5cae7b1e5da89eb507209/rtl/spi_apb_interface.v#L100-L108) tested `PWRITE_i && (STATE == ENABLE)`. The FSM could still be in `ENABLE` after the master released the request. Now [`apb_done = PSEL_i && PENABLE_i && PREADY_o`](rtl/spi_apb_interface.v#L110-L116) requires all three signals to be high at the same rising `PCLK` edge.

2. **A rejected write still changed `SPI_BR`.**

   With `tip_i = 1`, the slave raised `PSLVERR_o` but left `wr_enb` high. Both [`wr_enb` and `rd_enb`](rtl/spi_apb_interface.v#L120-L130) now require `apb_done && !PSLVERR_o`. The APB master writes when `PWRITE_i` is high and reads when it is low. The busy write of `0x27` now leaves `SPI_BR` at `0x77`.

3. **Writing the status register could start a transmission.**

   `SPI_SR` had no write case, so address 3 reached the [old `default` branch](https://github.com/kapiltrip/APB-SPI-Master/blob/706a62ed92c4382069c5cae7b1e5da89eb507209/rtl/spi_apb_interface.v#L120-L128) and executed `SPI_DR <= PWDATA_i`. Now `dr_selected` checks `PADDR_i == 3'b101`. Only [`wr_enb && dr_selected`](rtl/spi_apb_interface.v#L170-L185) queues a byte, so writes to addresses 3, 4, 6 and 7 produced zero starts.

4. **Changing `PWDATA_i` after a write could cancel the transfer.**

   The [old start condition](https://github.com/kapiltrip/APB-SPI-Master/blob/706a62ed92c4382069c5cae7b1e5da89eb507209/rtl/spi_apb_interface.v#L128-L135) was `(SPI_DR == PWDATA_i) && (SPI_DR != data_miso_i)` in Run or Wait. Once the bus changed from `0xCF` to `0x42`, the first comparison failed. Now [`data_mosi_o <= PWDATA_i`](rtl/spi_apb_interface.v#L181-L190) saves `0xCF` on the write edge, so the bus is free to change.

5. **A valid `0x00` could disappear.**

   The old `SPI_DR != data_miso_i` test failed whenever both bytes were zero. The [`tx_pending` flip-flop](waveform-discussion/apb-interface.md#why-does-an-echo-produce-only-one-start) remembers whether a byte is waiting. [An accepted write to address 5](rtl/spi_apb_interface.v#L181-L190) sets it even for `0x00`. The edge that loads the shifter clears it.

6. **An echo could look like another write.**

   After an echo, `SPI_DR` matched the byte still on `PWDATA_i`. Once the [shifter drove zero](rtl/spi_shifter.v#L40-L41) on the receive bus, any nonzero match could start another transfer. Now [reception updates `SPI_DR`](rtl/spi_apb_interface.v#L192-L199) without setting `tx_pending`. The `0xFF` and `0xA5` echoes each went from two starts to one.

7. **A one-cycle receive pulse could be lost.**

   In the old `else if` chain, a write or transmit request took priority over `receive_data_i`. [Separate `if` blocks](rtl/spi_apb_interface.v#L181-L199) let the interface hand off `0xA5` on `data_mosi_o` while `SPI_DR <= data_miso_i` saves `0x96` on the same edge.

8. **A second write could overwrite a waiting byte.**

   `tip_i` stays low while a byte waits in Stop mode because no frame has started. The [error check](rtl/spi_apb_interface.v#L119-L126) now also tests `PWRITE_i && dr_selected && tx_pending`. With `0x75` waiting, a write of `0x22` returned an error. The interface requested `0x75` once in Wait mode with `SPISWAI = 0`.

9. **The interface could request a transfer while the clock was stopped.**

   The old code allowed every Wait cycle. [`tx_mode_ok`](rtl/spi_apb_interface.v#L132-L145) matches the [clock](rtl/spi_baud_generator.v#L36-L52) and [slave-select](rtl/spi_slave_select.v#L31-L38) logic. Run permits either `SPISWAI` value. Wait requires `!spiswai_o`. Stop blocks a start. The expression `send_data_o = tx_pending && mstr_o && !tip_i && tx_mode_ok` also requires a pending byte and an idle SPI master.

10. **`SPTEF` can be high while SPI is busy.**

    The old `SPI_DR == 0` test marked a queued zero byte as empty. Now [`sptef = !tx_pending`](rtl/spi_apb_interface.v#L147-L154) reports whether the transmit buffer is free. Once the shifter takes the byte, `SPTEF` rises while [`tip_o = (~ss_o)`](rtl/spi_slave_select.v#L18-L19) stays high for the serial frame.

### [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v#L77-L179)

1. **A fixed `PENABLE` pulse missed the completion edge.**

   `PREADY` rose just after 135 ps. The [original task](https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v#L149-L173) lowered `PENABLE` at 140 ps and missed the **145 ps** rising edge. [`apb_access`](tb/spi_apb_slave_tb.v#L77-L93) repeats `@(posedge PCLK)` while `PREADY !== 1'b1`. With that timing, the bench must hold the request through 145 ps and can lower `PENABLE` at 150 ps.

2. **The read value disappeared when the bus went idle.**

   The [read mux](rtl/spi_apb_interface.v#L205-L217) drives zero when `rd_enb` falls. In the [corrected run](waveform-discussion/apb-interface.md#when-does-the-master-complete-a-transfer), [`read_data = PRDATA`](tb/spi_apb_slave_tb.v#L163-L178) saved `0xFF` on the completion edge at 195 ps. [`apb_idle`](tb/spi_apb_slave_tb.v#L95-L104) lowered `PENABLE` and `PSEL` at 200 ps. For consecutive writes, `PSEL` stays high through the next setup cycle.

### [spi_baud_generator.v](rtl/spi_baud_generator.v#L22-L46)

1. **The counter measures the time between SCLK toggles.**

   The counter and strobes repeated `BaudRateDivisor/2`. The shared wire [`half_period_s`](rtl/spi_baud_generator.v#L22-L31) names that interval without changing the timing. For a divisor of 8, `count_s` visits 0, 1, 2 and 3. [SCLK toggles at count 3](rtl/spi_baud_generator.v#L41-L48), giving four `PCLK` cycles per half-period.

2. **A registered pulse reaches the shifter one `PCLK` later.**

   Both blocks run on `posedge PCLK`. With nonblocking assignments (`<=`), the shifter sees the previous flag value at that edge. The [send flag rises at 1365 ps](waveform-discussion/baud-generator.md#why-send-one-pclk-early). The shifter can act on it at 1375 ps, exactly when SCLK rises.

**Simulation check.** Icarus Verilog reproduced the [five original APB failures](https://github.com/kapiltrip/APB-SPI-Master/blob/5579dff9801d2e8793b13870bf47026371de93f9/changes%20that%20I%20am%20making.md#five-apb-failures-and-their-fixes) and confirmed the fixes. With `SPI_BR = 0x02`, all 256 Mode 0 loopback bytes matched. The test counted 256 starts, 256 frames, 4,096 SCLK edges and 256 completion pulses. Point 3 under [TODO](#todo) explains why readback alone missed a timing problem.

[Earlier code in comments](https://github.com/kapiltrip/APB-SPI-Master/commit/5579dff9801d2e8793b13870bf47026371de93f9) · [Waveforms by block](waveform-discussion/README.md) · [Maven Silicon SPI master sessions](https://elearn.maven-silicon.com/v3/myaccount/course/2383/classrecords?class_id=18970&lesson=730&section=1363) (December 2026)

For the original diagrams, see 2 December, slides 20 and 31–32 (status and phase), 4 December, slides 45–47 (clock strobes), and 9 December, slides 62 and 71–74 (APB and the data path).

## TODO

**Resume here.** Reset before each run. Send `0x96` (`1001 0110`) MSB first in Mode 0 with MOSI connected to MISO. Compare `mosi_o` immediately **before** each rising SCLK edge with its value **after** the clocked assignments update.

1. **[spi_baud_generator.v](rtl/spi_baud_generator.v#L101-L110) — Recover the missing send pulse at `SPI_BR = 0x00`.**

   `half_period_s` is 1. In `count_s == (half_period_s - 2)`, the subtraction underflows and the counter only visits zero. Meanwhile, the [receive comparison](rtl/spi_baud_generator.v#L71-L80) matches zero even while idle. The shifter made zero MOSI updates and nine MISO captures across 16 SCLK edges. Readback was `0x00`. Derive the enables from active SCLK edges.

2. **[spi_baud_generator.v](rtl/spi_baud_generator.v#L85-L113) — Prevent the extra shift at `SPI_BR = 0x01`.**

   `half_period_s - 2` is zero. The [idle branch](rtl/spi_baud_generator.v#L49-L52) holds `count_s` at zero while `ss_i = 1`, so the send flag is already high when selection begins. The shifter advances twice by the first rising SCLK edge. Nine shifts rotated `0x96` to `0x2D`. Gate both strobes with the SCLK select and mode checks.

3. **[spi_baud_generator.v](rtl/spi_baud_generator.v#L101-L110) and [spi_shifter.v](rtl/spi_shifter.v#L78-L85) — Make MOSI stable before sampling at `SPI_BR = 0x02`.**

   At count 2, `mosi_send_sclk_o <= 1'b1` schedules the send flag. At count 3, `mosi_o <= shift_register_s[count1_s]` updates MOSI as SCLK rises. MOSI changed on six of eight sampling edges. In simulation the bits just before those edges formed **`0x4B`** (`0100 1011`). The [registered receive flag](rtl/spi_baud_generator.v#L71-L80) made the [shifter sample MISO](rtl/spi_shifter.v#L127-L132) one `PCLK` later, so loopback returned **`0x96`**.

4. **[spi_shifter.v](rtl/spi_shifter.v#L31-L55) — Check the first bit and the full frame.**

   [`shift_register_s <= data_mosi_i`](rtl/spi_shifter.v#L31-L38) loads the byte. A [separate block](rtl/spi_shifter.v#L69-L90) drives `mosi_o`. For `CPHA = 0`, preload the first bit before edge 1. For `CPHA = 1`, launch on edge 1 and sample on edge 2. Change and sample on opposite edges. Check each divider for 16 SCLK edges, eight stable samples and one completion pulse.

5. **[spi_apb_interface.v](rtl/spi_apb_interface.v#L288-L302) — Make `SPIF` record byte reception.**

   `if (SPI_DR != 8'b0000_0000)` tests the stored value. Receiving `0x00` leaves `SPIF` low. Reading `0xFF` leaves it high because a read preserves `SPI_DR`. Set the flag when [the receive branch stores a byte](rtl/spi_apb_interface.v#L198-L199). Define which successful read clears it, then test both values.
