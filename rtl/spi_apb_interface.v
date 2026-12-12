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
    output reg                          send_data_o,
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
reg      sptef;
reg      spif;
wire     wr_enb;
wire     rd_enb;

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

// Logic to up date the PREADY_i and PSLVERR_o
// By apb slave to apb master 
assign PREADY_o = (STATE==ENABLE)?1'b1:1'b0;  // in access phase 
assign PSLVERR_o = (STATE==ENABLE)? tip_i:1'b0; 

// Logic to generate the Write Enable and Read Enable
assign wr_enb = PWRITE_i && (STATE == ENABLE);  // allowing apb master to write to apb slave which is inside spi master . 

assign rd_enb = !PWRITE_i && (STATE == ENABLE);


// Logic to update the CSR and the send the data to shift register
// Data Register updated with miso data when receive_data is asserted
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
        SPI_CR_1    <= 8'b0000_0100;  // default value is 4 
        SPI_CR_2    <= 8'b0000_0000;
        SPI_BR      <= 8'b0000_0000;
        SPI_DR      <= 8'b0000_0000;
        send_data_o <= 1'b0;
    end else if (wr_enb) begin
        case(PADDR_i)  // given in setup phase itself 
            3'b000: SPI_CR_1 <= PWDATA_i;
            3'b001: SPI_CR_2 <= (PWDATA_i & cr2_mask);
            3'b010: SPI_BR   <= (PWDATA_i & br_mask);
            3'b101: SPI_DR   <= PWDATA_i;  // master write data here 
            default:SPI_DR   <= PWDATA_i;
        endcase
    end else if (((SPI_DR == PWDATA_i) && (SPI_DR != data_miso_i)) && (spi_mode_o == spi_run || spi_mode_o == spi_wait)) begin
        // Condition : 
        send_data_o <= 1'b1;  // data is available to be transmitted 
        data_mosi_o <= SPI_DR;
        SPI_DR      <= 8'b0;
    end else if(receive_data_i && (spi_mode_o == spi_run || spi_mode_o == spi_wait)) begin
        SPI_DR      <= data_miso_i;
        send_data_o <= 1'b0;
    end else begin
        send_data_o <= 1'b0;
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
        if(SPI_DR==8'b0000_0000) begin
            sptef =1'b1;
        end else begin
            sptef =1'b0;
        end 
        if(SPI_DR!=8'b0000_0000) begin
            spif =1'b1;
        end else begin
            spif =1'b0;
        end 
        // spie (receive interrupt {saying that im able to receive more data })
        // sptif  transmit interrupt , saying that, im ready to transmit more data outwards 
        // modf is mode fault assign modf = (~ss_o && mstr_o && modefen && ~ss_oe)
        SPI_SR = {spif, 1'b0, sptef, modf, 4'b0};
        // sptef tells that the transmit register is empty i.e the data reg is empty 

        // spif tells if , the  spi transfer is completed and the received data is ready to be read . 
        // sptef , transmission is done and the transmit register i.e dr is ready to be filled with new data 
        
    end
end

endmodule
