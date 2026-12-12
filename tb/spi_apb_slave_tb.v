`define APB_DATA_WIDTH 8
`define SPI_REG_WIDTH 8
`define APB_ADDR_WIDTH 3

module spi_apb_slave_tb();
reg PCLK=1'b0;
reg PRESET_n;
reg [`APB_ADDR_WIDTH-1:0] PADDR;
reg PWRITE;
reg PSEL;
reg PENABLE;
reg [`APB_DATA_WIDTH-1:0] PWDATA;
reg receive_data;
wire send_data;
wire [`APB_DATA_WIDTH-1:0] PRDATA;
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
//To work from here . 
// Behaving like a apb master doing apb transactions 

task initialize;
    begin
        // behaving like a setup phase block 

        @(negedge PCLK)
        PADDR = 3'b0;   // spi_cr_1 , basically setup phase for cr1 
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b1111_0100;
        ss=1'b1;
        tip = 1'b0;
        // SPI hardware is currently doing a transfer through miso or mosi 
        // this is the access phase, 
        // i can tell that by seeing the penable , set by apb master 

        @(negedge PCLK)
        PADDR = 3'b0;
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b1;
        PWDATA = 8'b1111_0100;

        @(negedge PCLK)
        PADDR = 3'b0;
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b1111_0100;
// first write transaction is completed 

        @(negedge PCLK)
        PADDR = 3'b1;  // writing to cr2 
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b1100_0010;

        @(negedge PCLK)
        PADDR = 3'b1;
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b1;
        PWDATA = 8'b1100_0010;

        @(negedge PCLK)
        PADDR = 3'b1;
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b1100_0010;
// writing to cr2 finished 

        @(negedge PCLK)
        PADDR = 3'b010;  // writing to br 

        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b0010_0111;

        @(negedge PCLK)
        PADDR = 3'b010;
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b1;
        PWDATA = 8'b0010_0111;

        @(negedge PCLK)
        PADDR = 3'b010;
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b0010_0111;
    end
endtask

task write;
    begin
        @(negedge PCLK)
        PADDR = 3'b101;  // writing to dr 
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b1100_1111;
        tip=1'b0;

        @(negedge PCLK)
        PADDR = 3'b101;
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b1;
        PWDATA = 8'b1100_1111;

        @(negedge PCLK)
        PADDR = 3'b101;
        PWRITE = 1'b1;
        PSEL = 1'b1;
        PENABLE =1'b0;
        PWDATA = 8'b1100_1111;
    end
endtask

task read;
    begin
        @(negedge PCLK)
        PADDR = 3'b101;    // will read from dr 
        PWRITE = 1'b0;
        PSEL = 1'b1;
        PENABLE =1'b0;

        @(negedge PCLK)
        PADDR = 3'b101;
        PWRITE = 1'b0;
        PSEL = 1'b1;
        PENABLE =1'b1;

        @(negedge PCLK)
        PADDR = 3'b101;
        PWRITE = 1'b0;
        PSEL = 1'b1;
        PENABLE =1'b0;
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
