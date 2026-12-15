# Changes that I am making

[spi_apb_interface.v](#spi_apb_interfacev) · [spi_apb_slave_tb.v](#spi_apb_slave_tbv) · [spi_baud_generator.v](#spi_baud_generatorv) · **[Resume at TODO](#todo)**

## 15 December 2026

**Track the byte and its enable separately.** In the [APB waveform](waveform-discussion/apb-interface.md#when-does-the-master-complete-a-transfer), `wr_enb` lets the interface accept `0xCF` at **155 ps**. The shifter can load it when `send_data_o` is sampled at **165 ps**. At **195 ps**, `rd_enb` lets the APB master read the `0xFF` supplied by the testbench.

### [spi_apb_interface.v](rtl/spi_apb_interface.v#L110-L200)

1. **A register could change after the master dropped `PENABLE_i`.**

   The [old write enable](https://github.com/kapiltrip/APB-SPI-Master/blob/706a62ed92c4382069c5cae7b1e5da89eb507209/rtl/spi_apb_interface.v#L100-L108) could stay high in `ENABLE` even after the master released the request. [`PREADY_o`](rtl/spi_apb_interface.v#L110-L116) says the slave is ready. A transfer completes only on a rising `PCLK` edge that samples all three inputs to `apb_done` high.

   ```verilog
   assign PREADY_o = (STATE == ENABLE);
   assign apb_done = PSEL_i && PENABLE_i && PREADY_o;
   ```

2. **A rejected write still changed `SPI_BR`.**

   With `tip_i = 1`, the slave raised `PSLVERR_o` but left `wr_enb` high. In the [corrected logic](rtl/spi_apb_interface.v#L120-L130), `PWRITE_i` selects a write when high and a read when low. Both enables now require `!PSLVERR_o`, so a rejected write of `0x27` leaves `SPI_BR` at `0x77`.

   ```verilog
   // Earlier  assign wr_enb = PWRITE_i && (STATE == ENABLE);
   assign wr_enb = apb_done && PWRITE_i && !PSLVERR_o;

   // Earlier  assign rd_enb = !PWRITE_i && (STATE == ENABLE);
   assign rd_enb = apb_done && !PWRITE_i && !PSLVERR_o;
   ```

3. **Writing the status register could start a transmission.**

   Address 3 selects `SPI_SR`. It fell through to the [old `default` branch](https://github.com/kapiltrip/APB-SPI-Master/blob/706a62ed92c4382069c5cae7b1e5da89eb507209/rtl/spi_apb_interface.v#L120-L128), which copied the write data into `SPI_DR`. The [configuration case](rtl/spi_apb_interface.v#L170-L179) now ignores unmatched addresses. The [data register](rtl/spi_apb_interface.v#L118-L119) has its own check, `dr_selected = (PADDR_i == 3'b101)`. Writes to 3, 4, 6 and 7 produced zero starts.

   ```verilog
   case (PADDR_i)
       3'b000: SPI_CR_1 <= PWDATA_i;
       3'b001: SPI_CR_2 <= PWDATA_i & cr2_mask;
       3'b010: SPI_BR   <= PWDATA_i & br_mask;
       // Earlier  default: SPI_DR <= PWDATA_i;
       default: ;
   endcase
   ```

4. **Changing `PWDATA_i` after a write could cancel the transfer.**

   The [earlier transmit branch](https://github.com/kapiltrip/APB-SPI-Master/blob/706a62ed92c4382069c5cae7b1e5da89eb507209/rtl/spi_apb_interface.v#L128-L135) compared the saved byte with the live bus after the write. Once `PWDATA_i` changed to `0x42`, the first comparison became `0xCF == 0x42`. The branch never ran. The [current write](rtl/spi_apb_interface.v#L183-L185) saves `0xCF` immediately, as shown in point 5.

   ```verilog
   // Earlier, after the APB write branch
   else if (((SPI_DR == PWDATA_i) && (SPI_DR != data_miso_i)) &&
            (spi_mode_o == spi_run || spi_mode_o == spi_wait)) begin
       send_data_o <= 1'b1;
       data_mosi_o <= SPI_DR;
       SPI_DR      <= 8'b0;
   end
   ```

5. **A valid `0x00` could disappear.**

   The old `SPI_DR != data_miso_i` check fails when both bytes are zero. Now [`data_mosi_o`](rtl/spi_apb_interface.v#L181-L190) holds the byte and the [`tx_pending` flip-flop](waveform-discussion/apb-interface.md#why-does-an-echo-produce-only-one-start) remembers that it is waiting. An accepted write to address 5 sets the bit even for `0x00`. Loading the shifter clears the bit and leaves the byte intact.

   ```verilog
   // Current transmit path
   if (wr_enb && dr_selected) begin
       data_mosi_o <= PWDATA_i;
       tx_pending  <= 1'b1;
   end else if (send_data_o) begin
       tx_pending <= 1'b0;
   end
   ```

6. **An echo could look like another write.**

   After an echo, `SPI_DR` matched the byte still on `PWDATA_i`. When `receive_data_i` fell, [spi_shifter.v](rtl/spi_shifter.v#L40-L41) drove zero onto `data_miso_o`, the interface’s `data_miso_i`. Both old comparisons then passed for any nonzero echo. Reception now leaves `tx_pending` clear after the handoff. The `0xFF` and `0xA5` tests each went from two starts to one.

   ```verilog
   assign data_miso_o = receive_data_i ? temp_reg_s : 8'b0000_0000;
   ```

7. **A one-cycle receive pulse could be lost.**

   The old `else if` chain skipped reception whenever it took the write or transmit branch. This [independent `if`](rtl/spi_apb_interface.v#L192-L199) runs alongside the transmit logic in point 5. In one test, the interface handed off `0xA5` and captured `0x96` on the same edge.

   ```verilog
   if (receive_data_i && (spi_mode_o == spi_run || spi_mode_o == spi_wait))
       SPI_DR <= data_miso_i;
   ```

8. **A second write could overwrite a waiting byte.**

   `tip_i` covers a frame already in progress. In Stop mode a byte can be waiting with `tip_i = 0`. The second term in [`PSLVERR_o`](rtl/spi_apb_interface.v#L119-L126) protects that byte. With `0x75` waiting, a write of `0x22` failed. The original `0x75` produced one start in Wait with `SPISWAI = 0`.

   ```verilog
   // Earlier  assign PSLVERR_o = (STATE == ENABLE) ? tip_i : 1'b0;
   assign PSLVERR_o = apb_done &&
                      (tip_i || (PWRITE_i && dr_selected && tx_pending));
   ```

9. **The interface could request a transfer while the clock was stopped.**

   The old branch allowed every Wait cycle. [`tx_mode_ok`](rtl/spi_apb_interface.v#L132-L145) now follows the [clock generator](rtl/spi_baud_generator.v#L36-L52) and [slave-select controller](rtl/spi_slave_select.v#L31-L38). Run accepts either `SPISWAI` value. Wait requires `SPISWAI = 0`. Stop blocks a start. `send_data_o` also requires a pending byte and an idle SPI master.

   ```verilog
   assign tx_mode_ok = (spi_mode_o == spi_run) ||
                       (spi_mode_o == spi_wait && !spiswai_o);

   assign send_data_o = tx_pending && mstr_o && !tip_i && tx_mode_ok;
   ```

10. **`SPTEF` can be high while SPI is busy.**

    The old `SPI_DR == 0` test marked a queued zero byte as empty. Now [`sptef = !tx_pending`](rtl/spi_apb_interface.v#L147-L154) reports whether the transmit buffer is free. After the shifter loads, `SPTEF` rises while [`tip_o = (~ss_o)`](rtl/spi_slave_select.v#L18-L19) stays high for the serial frame.

### [spi_apb_slave_tb.v](tb/spi_apb_slave_tb.v#L77-L179)

1. **A fixed `PENABLE` pulse missed the completion edge.**

   `PREADY` rose just after 135 ps. The [original task](https://github.com/kapiltrip/APB-SPI-Master/blob/c04f56ad29c922b2bb13329ea8713c4ae6ea7910/tb/spi_apb_slave_tb.v#L149-L173) lowered `PENABLE` at 140 ps. In [`apb_access`](tb/spi_apb_slave_tb.v#L77-L93), the loop checks `PREADY` at each rising edge. `!==` keeps it waiting for a definite 1. With the original timing, the loop would exit at **145 ps** and the bench could lower `PENABLE` at 150 ps.

   ```verilog
   @(negedge PCLK);
   PENABLE = 1'b1;

   @(posedge PCLK);
   while (PREADY !== 1'b1) begin
       @(posedge PCLK);
   end
   ```

2. **The read value disappeared when the bus went idle.**

   The [read mux](rtl/spi_apb_interface.v#L205-L217) drives zero when `rd_enb` falls. In the [corrected run](waveform-discussion/apb-interface.md#when-does-the-master-complete-a-transfer), [`read_data`](tb/spi_apb_slave_tb.v#L163-L178) saved `0xFF` at 195 ps, before [`apb_idle`](tb/spi_apb_slave_tb.v#L95-L104) lowered `PENABLE` and `PSEL` at the next falling edge, 200 ps. For consecutive writes, `PSEL` stays high through the next setup cycle.

   ```verilog
   apb_access;
   read_data = PRDATA;
   apb_idle;
   ```

### [spi_baud_generator.v](rtl/spi_baud_generator.v#L22-L46)

1. **The counter measures the time between SCLK toggles.**

   [`half_period_s`](rtl/spi_baud_generator.v#L22-L31) gives the number of `PCLK` cycles between SCLK toggles. A full divisor of 8 gives a half-period of 4. The counter visits 0, 1, 2 and 3. The [toggle condition](rtl/spi_baud_generator.v#L41-L48) uses `half_period_s - 1'b1` because counting starts at zero. The output `BaudRateDivisor_o` carries 4 in this example.

   ```verilog
   assign BaudRateDivisor   = ((sppr_i + 1) * (2 ** (spr_i + 1)));
   assign half_period_s     = BaudRateDivisor / 2;
   assign BaudRateDivisor_o = half_period_s;
   ```

2. **A registered pulse reaches the shifter one `PCLK` later.**

   Both blocks run on `posedge PCLK`. The nonblocking assignment in [spi_baud_generator.v](rtl/spi_baud_generator.v#L101-L110) schedules a new flag value. On that same edge [spi_shifter.v](rtl/spi_shifter.v#L78-L85) still sees the previous value. In the [waveform](waveform-discussion/baud-generator.md#why-send-one-pclk-early) the flag rises at 1365 ps. The shifter can act at 1375 ps, just as SCLK rises.

   ```verilog
   // spi_baud_generator.v, Mode 0 while SCLK is low
   if (count_s == (half_period_s - 2))
       mosi_send_sclk_o <= 1'b1;
   else
       mosi_send_sclk_o <= 1'b0;

   // spi_shifter.v, selected and MSB first
   if (mosi_send_sclk_i) begin
       mosi_o   <= shift_register_s[count1_s];
       count1_s <= count1_s - 1'b1;
   end
   ```

**Simulation check.** Icarus Verilog reproduced the [five original APB failures](https://github.com/kapiltrip/APB-SPI-Master/blob/5579dff9801d2e8793b13870bf47026371de93f9/changes%20that%20I%20am%20making.md#five-apb-failures-and-their-fixes) and confirmed the fixes. With `SPI_BR = 0x02`, all 256 Mode 0 loopback bytes matched. The test counted 256 starts, 256 frames, 4,096 SCLK edges and 256 completion pulses. Point 3 under [TODO](#todo) explains why readback alone missed a timing problem.

[Earlier code in comments](https://github.com/kapiltrip/APB-SPI-Master/commit/5579dff9801d2e8793b13870bf47026371de93f9) · [Waveforms by block](waveform-discussion/README.md) · [Maven Silicon SPI master sessions](https://elearn.maven-silicon.com/v3/myaccount/course/2383/classrecords?class_id=18970&lesson=730&section=1363) (December 2026)

For the original diagrams, see 2 December, slides 20 and 31–32 (status and phase), 4 December, slides 45–47 (clock strobes), and 9 December, slides 62 and 71–74 (APB and the data path).

## TODO

**Resume here.** Reset before each run. Send `0x96` (`1001 0110`) MSB first in Mode 0 with MOSI connected to MISO. Compare `mosi_o` just before and after each rising SCLK edge. The snippets below show the current logic. The fixes are still open.

1. **[spi_baud_generator.v](rtl/spi_baud_generator.v#L101-L110) — Recover the missing send pulse at `SPI_BR = 0x00`.**

   With `half_period_s = 1`, the send comparison uses `1 - 2`, which underflows. The counter stays at zero. The [receive test](rtl/spi_baud_generator.v#L71-L80) below matches zero even while idle. Across 16 SCLK edges, the shifter made zero MOSI updates and nine MISO captures. Readback was `0x00`. Generate both enables from active SCLK edges.

   ```verilog
   // Mode 0 while SCLK is low
   if (count_s == (half_period_s - 1'b1))
       miso_receive_sclk_o <= 1'b1;
   else
       miso_receive_sclk_o <= 1'b0;
   ```

2. **[spi_baud_generator.v](rtl/spi_baud_generator.v#L85-L113) — Prevent the extra shift at `SPI_BR = 0x01`.**

   `half_period_s - 2` is zero. The [idle branch](rtl/spi_baud_generator.v#L49-L52) sets `count_s <= 12'b0` while `ss_i = 1`, so the send flag is already high when selection begins. The shifter advances twice by the first rising SCLK edge. Nine shifts rotated `0x96` to `0x2D`. Gate both strobes with the same select and mode checks as SCLK.

3. **[spi_baud_generator.v](rtl/spi_baud_generator.v#L101-L110) and [spi_shifter.v](rtl/spi_shifter.v#L78-L85) — Make MOSI stable before sampling at `SPI_BR = 0x02`.**

   At count 2 the generator sets the send flag. At count 3 the shifter updates MOSI as SCLK rises. MOSI changed on six of eight sampling edges. The bits just before those edges formed **`0x4B`** (`0100 1011`). The [registered receive flag](rtl/spi_baud_generator.v#L71-L80) delays [MISO capture](rtl/spi_shifter.v#L127-L132) by one `PCLK`, so loopback returned **`0x96`**. Move subsequent MOSI changes to falling edges in Mode 0.

   ```verilog
   // spi_shifter.v, MSB-first receive path
   if (miso_receive_sclk_i) begin
       temp_reg_s[count3_s] <= miso_i;
       count3_s             <= count3_s - 1'b1;
   end
   ```

4. **[spi_shifter.v](rtl/spi_shifter.v#L31-L55) — Check the first bit and the full frame.**

   [Loading `shift_register_s`](rtl/spi_shifter.v#L31-L38) saves the byte. A [separate block](rtl/spi_shifter.v#L69-L90) drives `mosi_o`. Bit 7 of `0x96` is 1, so with `CPHA = 0` MOSI must be high before edge 1. With `CPHA = 1`, launch on edge 1 and sample on edge 2. Check each divider for 16 SCLK edges, eight stable samples and one completion pulse.

   ```verilog
   always @(posedge PCLK or negedge PRESET_n) begin
       if (!PRESET_n) begin
           shift_register_s <= 8'b0;
       end else if (send_data_i) begin
           shift_register_s <= data_mosi_i;
       end
   end
   ```

5. **[spi_apb_interface.v](rtl/spi_apb_interface.v#L288-L302) — Make `SPIF` record byte reception.**

   The current logic tests the value in `SPI_DR`. Receiving `0x00` leaves `SPIF` low. Reading `0xFF` leaves it high because a read preserves `SPI_DR`. Set `spif` (bit 7) when [the receive branch stores a byte](rtl/spi_apb_interface.v#L198-L199). Define which successful read clears it, then test both values.

   ```verilog
   if (SPI_DR != 8'b0000_0000) begin
       spif = 1'b1;
   end else begin
       spif = 1'b0;
   end
   SPI_SR = {spif, 1'b0, sptef, modf, 4'b0};
   ```
