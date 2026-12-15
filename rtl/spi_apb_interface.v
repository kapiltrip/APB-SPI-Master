`define SPI_APB_DATA_WIDTH 8
`define SPI_REG_WIDTH 8
`define SPI_APB_ADDR_WIDTH 3

module spi_apb_interface(input PCLK,
    input                               PRESET_n,
    input [`SPI_APB_ADDR_WIDTH-1:0]     PADDR_i,
    input                               PWRITE_i,
    input                               PSEL_i,
    input                               PENABLE_i,
    input [`SPI_APB_DATA_WIDTH-1:0]     PWDATA_i,
    output reg [`SPI_APB_DATA_WIDTH-1:0] PRDATA_i,
    output                              PREADY_o,
    output                              PSLVERR_o,
    input                               ss_i,
    input [`SPI_APB_DATA_WIDTH-1:0]     data_miso_i,
    // Earlier, the clocked block drove this output.
    // output reg                          send_data_o,
    output                              send_data_o,
    input                               receive_data_i,
    input                               tip_i,
    output reg [`SPI_APB_DATA_WIDTH-1:0] data_mosi_o,
    output reg [1:0]                    spi_mode_o,
    output                              mstr_o,
    output                              cpol_o,
    output                              cpha_o,
    output                              lsbfe_o,
    output                              spiswai_o,
    output [2:0]                        sppr_o,
    output [2:0]                        spr_o,
    output                              spi_interrupt_request_o);
// APB slave states 
localparam IDLE   = 2'b00;
localparam SETUP  = 2'b01;
localparam ENABLE = 2'b10;

//SPI states 
localparam spi_run  = 2'b00;
localparam spi_wait = 2'b01;
localparam spi_stop = 2'b10;

// Masks to update the Contol Register and Baud Rate Register
localparam cr2_mask = 8'b0001_1011;
localparam br_mask  = 8'b0111_0111;

reg[1:0] STATE;
reg[1:0] next_state;
reg[1:0] next_mode;
wire     spie;
wire     sptie;
wire     spe;
wire     modf;
wire     ssoe;
wire     modfen;
// Earlier, the status block assigned sptef.
// reg      sptef;
wire     sptef;
reg      spif;
// New helper for the APB completion edge.
wire     apb_done;
wire     wr_enb;
wire     rd_enb;
// New signals for the address match, stored request and mode check.
wire     dr_selected;
reg      tx_pending;
wire     tx_mode_ok;

//--REGISTERS--
reg [7:0] SPI_CR_1;
reg [7:0] SPI_CR_2;
reg [7:0] SPI_BR;
reg [7:0] SPI_SR;
reg [7:0] SPI_DR;

//logic for APB States
always @(posedge PCLK or negedge PRESET_n) begin
    if(!PRESET_n)
        STATE <= IDLE;
    else
        STATE <= next_state;
end

//logic for APB States
always @(*) begin
    case(STATE)
        IDLE : begin
            if(PSEL_i && !PENABLE_i)
                next_state = SETUP;
            else
                next_state = IDLE;
        end
        SETUP : begin
            if(PSEL_i && PENABLE_i)
                next_state = ENABLE;
            else if(PSEL_i && !PENABLE_i)
                next_state = SETUP;
            else
                next_state = IDLE;
        end
        ENABLE: begin
            if(PSEL_i)
                next_state = SETUP;
            else
                next_state = IDLE;
        end
        default: next_state = IDLE;
    endcase
end

// Accept bus reads and writes only on a completed, error-free APB access.
// Earlier, the same ready condition used a ternary.
// assign PREADY_o = (STATE==ENABLE)?1'b1:1'b0;
assign PREADY_o = (STATE == ENABLE);

// The new completion check also requires PSEL_i and PENABLE_i to stay high.
assign apb_done = PSEL_i && PENABLE_i && PREADY_o;

// The new address signal reuses the match that was inside the register cases.
assign dr_selected = (PADDR_i == 3'b101);
// A second write must not overwrite a byte waiting for the shifter.
// Earlier, only a busy transfer raised an error.
// assign PSLVERR_o = (STATE==ENABLE)? tip_i:1'b0;
assign PSLVERR_o = apb_done && (tip_i || (PWRITE_i && dr_selected && tx_pending));
// Earlier, even a write that returned PSLVERR_o could change a register.
// assign wr_enb = PWRITE_i && (STATE == ENABLE);
assign wr_enb = apb_done && PWRITE_i && !PSLVERR_o;

// Earlier, the read mux could also turn on during an error.
// assign rd_enb = !PWRITE_i && (STATE == ENABLE);
assign rd_enb = apb_done && !PWRITE_i && !PSLVERR_o;

// The shifter and slave-select controller sample this request on the same edge.
// Earlier, the transmit branch allowed Wait even with SPISWAI set.
// (spi_mode_o == spi_run || spi_mode_o == spi_wait)
assign tx_mode_ok = (spi_mode_o == spi_run) ||
                    (spi_mode_o == spi_wait && !spiswai_o);

// Earlier, comparing the bytes could skip 0x00 or start again on an echo.
// else if (((SPI_DR == PWDATA_i) && (SPI_DR != data_miso_i)) &&
//          (spi_mode_o == spi_run || spi_mode_o == spi_wait)) begin
//     send_data_o <= 1'b1;
//     data_mosi_o <= SPI_DR;
//     SPI_DR      <= 8'b0;
// end
assign send_data_o = tx_pending && mstr_o && !tip_i && tx_mode_ok;

// The transmit slot is free once the shifter takes the byte.
// Earlier, a pending 0x00 looked like an empty transmit buffer.
// if (SPI_DR == 8'b0000_0000) begin
//     sptef = 1'b1;
// end else begin
//     sptef = 1'b0;
// end
assign sptef = !tx_pending;

// Address 5 has independent transmit and receive paths.
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
        SPI_CR_1    <= 8'b0000_0100;
        SPI_CR_2    <= 8'b0000_0000;
        SPI_BR      <= 8'b0000_0000;
        SPI_DR      <= 8'b0000_0000;
        // Earlier, reset cleared the registered start pulse.
        // send_data_o <= 1'b0;
        data_mosi_o <= 8'b0000_0000;
        tx_pending  <= 1'b0;
    end else begin
        // Earlier, a write took priority over both transmit and receive.
        // end else if (wr_enb) begin
        if (wr_enb) begin
            case (PADDR_i)
                3'b000: SPI_CR_1 <= PWDATA_i;
                3'b001: SPI_CR_2 <= PWDATA_i & cr2_mask;
                3'b010: SPI_BR   <= PWDATA_i & br_mask;
                // Earlier, status and reserved writes could load SPI_DR.
                // default: SPI_DR <= PWDATA_i;
                default: ;  // No configuration register selected.
            endcase
        end

        // Earlier, writes and received bytes shared SPI_DR.
        // 3'b101: SPI_DR <= PWDATA_i;
        if (wr_enb && dr_selected) begin
            data_mosi_o <= PWDATA_i;
            tx_pending  <= 1'b1;
        end else if (send_data_o) begin
            // Earlier, handing off the byte cleared the whole register.
            // SPI_DR <= 8'b0;
            tx_pending <= 1'b0;
        end

        // A received byte can arrive on the same edge as a transmit handoff.
        // Earlier, the else-if chain could miss a one-cycle receive pulse.
        // else if (receive_data_i && (spi_mode_o == spi_run || spi_mode_o == spi_wait)) begin
        //     SPI_DR      <= data_miso_i;
        //     send_data_o <= 1'b0;
        // end
        if (receive_data_i && (spi_mode_o == spi_run || spi_mode_o == spi_wait))
            SPI_DR <= data_miso_i;
    end
end
// Reading is done by APB master here, and the registers will be filled by spi master , like dr , sr , and also the others cr1 and cr2 
// are being read, just for the sake of selectively changing cpol or cpha if needed . 

always @ (*) begin
    if (rd_enb) begin
        case(PADDR_i)
            3'b000: PRDATA_i=SPI_CR_1 ;
            3'b001: PRDATA_i=SPI_CR_2;
            3'b010: PRDATA_i=SPI_BR ;
            3'b011: PRDATA_i=SPI_SR;
            3'b101: PRDATA_i=SPI_DR ;
            default:PRDATA_i = 8'b0 ;
        endcase
    end else
        PRDATA_i = 8'b0 ;
end

// Logic to update the Register Fields or Flags
assign mstr_o  = SPI_CR_1[4];
assign cpol_o  = SPI_CR_1[3];
assign cpha_o  = SPI_CR_1[2];
assign ssoe    = SPI_CR_1[1];
assign lsbfe_o = SPI_CR_1[0];
assign spie    = SPI_CR_1[7];
assign spe     = SPI_CR_1[6];
assign sptie   = SPI_CR_1[5];

assign modfen    = SPI_CR_2[4];
assign spiswai_o = SPI_CR_2[1];

// logic to update the sppr_o and spr_o
assign sppr_o = SPI_BR[6:4];
assign spr_o  = SPI_BR[2:0];


// Logic update the flags  modf of status register
// ss_i is a active low signal 
// means , ss_i && mstr_o && modfen && when these 3 are active , i need ssoe to be inactive , hence a modf will be 1 . 

assign modf=((~ss_i)&& mstr_o && modfen && (~ssoe));

//logic to update the SPI Interrupt Request
assign spi_interrupt_request_o = ( !spie && !sptie )? 0 :
                                 ( spie && !sptie )? (spif || modf ):
                                 ( !spie && sptie )? sptef :
                                 (spif || sptef || modf );
// spif -> spi interrupt flag || spi transmit empty flag || modefault 
// logic to update the SPI Mode (Low Power Mode Options(run_mode, wait_mode,
// stop_mode))
always @(posedge PCLK or negedge PRESET_n) begin
    if(!PRESET_n)
        spi_mode_o <= spi_run;
    else
        spi_mode_o <= next_mode;
end

// logic to update the SPI Mode (Low Power Mode Options(run_mode, wait_mode,
// stop_mode))
always @(*) begin
    case(spi_mode_o)
        spi_run:  begin
            if(!spe)
                next_mode = spi_wait;
            else
                next_mode = spi_run;
        end
        spi_wait: begin
            if(spe)
                next_mode = spi_run;
            else if(spiswai_o)
                next_mode = spi_stop;//next_mode= spi_wait
            else
                next_mode = spi_wait;//next_mode = spi_run;
        end
        spi_stop: begin
            if(spe)
                next_mode = spi_run;
            else if(!spiswai_o)
                next_mode = spi_wait;
            else
                next_mode = spi_stop;
        end
        default: next_mode = spi_run;
    endcase
end

// Logic to set the  flags in the status registers
always @(*) begin //change in schematic
    if(!PRESET_n) begin
        SPI_SR = 8'b0010_0000;

    end else begin
        // Earlier, both flags tested SPI_DR. Now sptef follows !tx_pending.
        // The unchanged spif test still misses a received 0x00.
        if(SPI_DR!=8'b0000_0000) begin
            spif =1'b1;
        end else begin
            spif =1'b0;
        end 
        SPI_SR = {spif, 1'b0, sptef, modf, 4'b0};
    end
end

endmodule
