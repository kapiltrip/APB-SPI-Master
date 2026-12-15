`define APB_DATA_WIDTH 8
`define SPI_REG_WIDTH 8
`define APB_ADDR_WIDTH 3

module spi_apb_slave_tb();
reg PCLK=1'b0;
reg PRESET_n;
reg [`APB_ADDR_WIDTH-1:0] PADDR;
reg PWRITE;
// Earlier, both controls started at X until the first setup.
// reg PSEL;
reg PSEL = 1'b0;
// reg PENABLE;
reg PENABLE = 1'b0;
reg [`APB_DATA_WIDTH-1:0] PWDATA;
reg receive_data;
wire send_data;
wire [`APB_DATA_WIDTH-1:0] PRDATA;
// New storage for the byte sampled on the APB completion edge.
reg [`APB_DATA_WIDTH-1:0] read_data;
wire PREADY;
wire PSLVERR;
reg tip;
reg ss;
reg [`APB_DATA_WIDTH-1:0] miso_data;
wire [`APB_DATA_WIDTH-1:0]mosi_data;
wire [1:0] spi_mode;
wire mstr;
wire cpol;
wire cpha;
wire lsbfe;
wire spiswai;
wire [2:0] sppr;
wire [2:0] spr;
wire spi_interrupt_request;

spi_apb_interface DUT(.PCLK(PCLK),
                      .PRESET_n(PRESET_n),
                      .PADDR_i(PADDR),
                      .PWRITE_i(PWRITE),
                      .PSEL_i(PSEL),
                      .PENABLE_i(PENABLE),
                      .PWDATA_i(PWDATA),
                      .PRDATA_i(PRDATA),
                      .PREADY_o(PREADY),
                      .receive_data_i(receive_data),
                      .send_data_o(send_data),
                      .ss_i(ss),
                      .data_miso_i(miso_data),
                      .data_mosi_o(mosi_data),
                      .spi_mode_o(spi_mode),
                      .mstr_o(mstr),
                      .cpol_o(cpol),
                      .cpha_o(cpha),
                      .lsbfe_o(lsbfe),
                      .spiswai_o(spiswai),
                      .sppr_o(sppr),
                      .spr_o(spr),
                      .spi_interrupt_request_o(spi_interrupt_request),
                      .tip_i(tip),
                      .PSLVERR_o(PSLVERR)
                     );

always #5 PCLK = ~PCLK;

task reset;
    begin
        @(negedge PCLK)
        PRESET_n = 1'b0;
        @(negedge PCLK)
        PRESET_n = 1'b1;
    end
endtask

// The testbench acts as the APB master.

// Earlier, every access lasted one clock even when PREADY was low.
// Only the PENABLE transitions are shown here.
// @(negedge PCLK) PENABLE = 1'b1;
// @(negedge PCLK) PENABLE = 1'b0;
task apb_access;
    begin
        // Keep PSEL, address, direction and data as driven in SETUP.
        @(negedge PCLK);
        PENABLE = 1'b1;

        // Hold the request until a rising edge of PCLK samples PREADY high.
        @(posedge PCLK);
        while (PREADY !== 1'b1) begin
            @(posedge PCLK);
        end
    end
endtask

// Earlier, the final falling edge of each task left the slave selected.
// PSEL = 1'b1;
// PENABLE = 1'b0;
task apb_idle;
    begin
        @(negedge PCLK);
        PENABLE = 1'b0;
        PSEL = 1'b0;
    end
endtask

task initialize;
    begin
        // In SETUP, select the slave and keep PENABLE low.
        @(negedge PCLK)
        PADDR = 3'b0;   // Select SPI_CR_1 for the first write.
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b1111_0100;
        ss=1'b1;
        tip = 1'b0;
        // Earlier, CR1 used a single PENABLE pulse. Now wait for PREADY
        // before starting the next setup with PSEL still high.
        apb_access;

        // Keep PSEL high between consecutive configuration writes.
        @(negedge PCLK)
        PADDR = 3'b1;  // Write to SPI_CR_2.
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b1100_0010;
        // Earlier, CR2 repeated the same fixed one-clock access.
        apb_access;

        @(negedge PCLK)
        PADDR = 3'b010;  // Write the baud rate settings to SPI_BR.
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b0010_0111;
        // Earlier, the last configuration write also left PSEL high.
        // PSEL = 1'b1;
        // PENABLE = 1'b0;
        apb_access;
        apb_idle;
    end
endtask

task write;
    begin
        @(negedge PCLK)
        PADDR = 3'b101;  // Write the transmit byte to SPI_DR.
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b1100_1111;
        tip=1'b0;

        // Earlier, these two falling edges could end the write too soon.
        // @(negedge PCLK) PENABLE = 1'b1;
        // @(negedge PCLK) PENABLE = 1'b0;
        apb_access;
        apb_idle;
    end
endtask

task read;
    begin
        @(negedge PCLK)
        PADDR = 3'b101;    // Read the received byte from SPI_DR.
        PWRITE = 1'b0;
        PSEL = 1'b1;
        PENABLE =1'b0;

        // Earlier, the read ended on the next falling edge without saving PRDATA.
        // @(negedge PCLK) PENABLE = 1'b1;
        // @(negedge PCLK) PENABLE = 1'b0;
        apb_access;
        // Sample PRDATA on the completion edge, before returning to IDLE.
        read_data = PRDATA;
        apb_idle;
    end
endtask

initial begin
    #5;
    reset;
    #10;
    initialize;
    #10;
    write;
    #10;
    miso_data = 8'hff;
    ss =1'b0;
    receive_data=1'b1;
    read;
    #20;
    receive_data=1'b0;
    #50 $finish();
end
endmodule
