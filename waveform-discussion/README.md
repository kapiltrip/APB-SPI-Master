# APB SPI Master waveform discussion

[Project overview](../README.md) · [Run the simulations](../README.md#run-a-simulation) · [Question index](#question-index) · [References](#evidence-and-references)

## Choose a block

| Module | What to trace | Extra check |
| --- | --- | --- |
| [APB interface](apb-interface.md) | Follow `CF` into the transmit slot at 155 ps and `FF` into `read_data` at 195 ps. | [Why does an echo produce only one start?](apb-interface.md#why-does-an-echo-produce-only-one-start) |
| [Baud generator](baud-generator.md) | Count four PCLK periods per SCLK toggle. Compare the send and receive strobes. | [Which pair does the shifter use?](baud-generator.md#how-do-the-flags-reach-the-shifter) |
| [Shifter](shifter.md) | Read `C3` LSB first and `33` MSB first. Follow all eight sample positions. | [How can the same bits produce 69 and 96?](shifter.md#what-changes-when-miso-carries-mixed-bits) |
| [Slave select](slave-select.md) | Compare an interrupted frame at 345 ps with a receive pulse at 675 ps. | [What does SPISWAI change in Wait?](slave-select.md#what-happens-if-the-same-frame-enters-wait) |

## Reading a waveform

One rising `PCLK` edge can end one operation and start the next. Read the values **immediately before** the edge to predict what the clocked logic samples, then use the settled values at the cursor to check the result. Nonblocking assignments update later in the same simulation time step. A second register on that clock sees the new value on a later edge.

The four blocks run independently. Each testbench has its own time origin and a **10 ps PCLK period**. Data bytes are hexadecimal, addresses and state codes are binary, and counts are decimal. `X` means unknown. Each page ends with revision questions and expandable answers.

## Question index

The first three APB questions use the current RTL. The other APB questions refer to the [original capture](apb-interface.md#original-run).

| Module | Question | Where to look |
| --- | --- | --- |
| [APB interface](apb-interface.md) | [When does the master complete a transfer?](apb-interface.md#when-does-the-master-complete-a-transfer) | Write at 155 ps and read at 195 ps |
| [APB interface](apb-interface.md) | [Why does an echo produce only one start?](apb-interface.md#why-does-an-echo-produce-only-one-start) | `tx_pending` circuit and `A5` replay |
| [APB interface](apb-interface.md) | [When can a pending byte leave in Wait mode?](apb-interface.md#when-can-a-pending-byte-leave-in-wait-mode) | `SPISWAI` and the transition to Stop |
| [APB interface](apb-interface.md) | [Why is PREADY still low?](apb-interface.md#why-is-pready-still-low) | 65, 72 and 75 ps |
| [APB interface](apb-interface.md) | [Why does CR2 store 02 instead of C2?](apb-interface.md#why-does-cr2-store-02-instead-of-c2) | Cursors at 84 and 201 ps |
| [APB interface](apb-interface.md) | [Who generates wr_enb?](apb-interface.md#who-generates-wr_enb) | 135 ps, entry into ENABLE |
| [APB interface](apb-interface.md) | [Which edge writes CF?](apb-interface.md#which-edge-writes-cf) | 140 and 145 ps, end of ENABLE |
| [APB interface](apb-interface.md) | [Why does FF wait until 165 ps?](apb-interface.md#why-does-ff-wait-until-165-ps) | 150 ps stimulus and the next two rising edges |
| [APB interface](apb-interface.md) | [Does SPIF prove a byte arrived?](apb-interface.md#does-spif-prove-a-byte-arrived) | Reset, outgoing CF and incoming FF |
| [APB interface](apb-interface.md) | [What if the byte is zero or the receive pulse is shorter?](apb-interface.md#what-if-the-byte-is-zero-or-the-receive-pulse-is-shorter) | Controlled receive comparisons |
| [Baud generator](baud-generator.md) | [Why does SCLK stop in Wait mode?](baud-generator.md#why-does-sclk-stop-in-wait-mode) | 1384 and 1385 ps |
| [Baud generator](baud-generator.md) | [Why send one PCLK early?](baud-generator.md#why-send-one-pclk-early) | Counts 2 and 3, both strobe pairs |
| [Baud generator](baud-generator.md) | [How do the flags reach the shifter?](baud-generator.md#how-do-the-flags-reach-the-shifter) | Mode table and frame count |
| [Shifter](shifter.md) | [How does C3 go out LSB first?](shifter.md#how-does-c3-go-out-lsb-first) | 65–715 ps, rising SCLK |
| [Shifter](shifter.md) | [How does 33 prove the bit order?](shifter.md#how-does-33-prove-the-bit-order) | 735–1385 ps, falling SCLK |
| [Shifter](shifter.md) | [What changes when MISO carries mixed bits?](shifter.md#what-changes-when-miso-carries-mixed-bits) | Mixed MISO replay |
| [Slave select](slave-select.md) | [Why does Stop drive SS high?](slave-select.md#why-does-stop-drive-ss-high) | 345 ps, interrupted count |
| [Slave select](slave-select.md) | [Why compare with 63 for 64 cycles?](slave-select.md#why-compare-with-63-for-64-cycles) | 655–685 ps, uninterrupted count |
| [Slave select](slave-select.md) | [What happens if the same frame enters Wait?](slave-select.md#what-happens-if-the-same-frame-enters-wait) | Wait with SPISWAI low and high |

## Evidence and references

The examples use ModelSim 2020.1. The collection includes eight original screenshots from 13 December 2026, four additional ModelSim captures and nine timing plots drawn from exported simulation data. The dark green plots show selected signals at a larger scale. The echo, mixed MISO, receive-priority and Wait comparisons use temporary simulator input overrides. The 15 December APB plot and flip-flop diagram show the current transmit logic.

The [APB bench](../tb/spi_apb_slave_tb.v#L158-L172) supplies its own incoming byte. The [shifter bench](../tb/spi_shifter_tb.v#L55-L127) produces its own clock and strobes. These observations describe block behavior. Top-level integration is pending.

- [Arm AMBA APB Protocol Specification, IHI 0024D](https://documentation-service.arm.com/static/60d5b505677cf7536a55c245#page=20), chapter 3, write and read transfers.
- *ModelSim User’s Manual*, v2020.1, “Waveform Analysis”, pp. 315–316, adding cursors and measuring time.
- [Maven Silicon SPI master sessions](https://elearn.maven-silicon.com/v3/myaccount/course/2383/classrecords?class_id=18970&lesson=730&section=1363), as recorded in the project study notes *Architecture*, *Microarchitecture* and *Timing and Waveforms*. The course page requires sign-in.

| December 2026 session | Where to review |
| --- | --- |
| 2 December | Baud and status registers, slides 19–20 at 55:28 and 1:02:17. Clock phase, slides 31–32 at 1:20:34 and 1:22:56. |
| 4 December | PCLK and strobe timing at 41:06. Baud generator at 1:12:42. |
| 7 December | Shifter load and receive muxes at 33:54, slide 53. Rising and falling shifter demonstrations at 1:22:35 and 1:24:09. |
| 9 December | APB write at 29:34, SPI modes at 48:41, original data register at 1:01:42, read at 1:39:19 and slave waveform at 1:48:39. |
| 11 December | Frame count at 14:36, completed transfer at 55:07 and Stop mode at 58:58. |

[Choose a block](#choose-a-block) · [Project overview](../README.md)
