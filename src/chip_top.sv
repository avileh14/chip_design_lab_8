`timescale 1ns/1ps
//ROM image -> FIFO -> UART TX to the PC, with RTS/CTS flow control
//The PC sends write/read commands (registers) and starts the image transfer with IMG_CTRL.start
module chip_top
    import pkg_rgf::*;
    import pkg_sys::*;
 #(
    parameter CLKS_PER_BIT = pkg_sys::CLKS_PER_BIT    //from package
)(
    input logic clk,
    input logic cpu_resetn,
    input logic uart_rxd,                   //serial line from the PC
    input logic uart_cts,                   //flow control from the PC, 0 = PC can recevie

    output logic uart_txd,                  //serial line to the PC
    output logic uart_rts                   //flow control to the PC, 1 = FPGA is busy
);

//resets and conditioned inputs
    logic hw_rst_n;                         //cpu_resetn only to sys_rgf
    logic rst_n;                            //cpu_resetn or sw reset to everything else
    logic sw_rst;                           //SYS_CTRL.sw_rst pulse
    logic enable;                           //SYS_CTRL.enable
    logic rxd_s;                            //synchronized uart rx line
    logic cts_s;                            //synchronized uart cts line
 //rx path
    logic [BYTE-1:0] rx_byte;                    //byte from RX_fsm (PHY)
    logic rx_ready;                         //1-cycle pulse: new byte
    logic [7:0] row_idx, col_idx, pix_val;
    logic rgb_wr_en, led_wr_en, led_cmd;    //parser to param_ctrl
    logic rx_pkt, color_msg, cfg_msg;       //parser to cnt_rgf
//requests from the PC: parser to sequencer
    logic [ADDR_W-1:0] req_addr;
    logic [DATA_W-1:0] req_wdata;
    logic req_wen, req_ren;
    logic seq_busy;                         //sequencer is processing a request: to RX_fsm and uart_rts
//register bus: sequencer (addr_xbar inside) to the RGFs
    rgf_bus_if img_bus ();
    rgf_bus_if fifo_rgf_bus ();
    rgf_bus_if cnt_bus ();
    rgf_bus_if sys_bus ();
    logic invalid_addr_evt, ro_wr_evt;      //addr_xbar to sys_rgf
//image path
    fifo_if fifo_bus ();                    //sequencer / FIFO / fifo_rgf
    logic [ROM_ADDR_W-1:0] rom_addr;
    logic [PUSH_WIDTH-1:0] rom_red_data, rom_green_data, rom_blue_data;
    logic start_img;                        //IMG_CTRL.start pulse
    logic img_idle;                         //to IMG_STATUS.ready
    logic img_complete, img_error;          //to IMG_TX_MON
    logic [IMG_DIM_W-1:0] img_row, img_col; //to IMG_TX_MON   
//tx path
    logic tx_start;
    logic tx_busy;                          //not used: tx_fsm works with tx_done
    logic tx_done;
    logic [7:0] tx_data;
    logic tx_fsm_busy;                      //not used yet
    logic tx_pkt;                           //tx_fsm -> cnt_rgf
    logic [127:0] tx_msg;                   //sequencer (msg_composer) -> tx_fsm, 16-byte message
    logic tx_valid;                         //sequencer -> tx_fsm, 1-cycle pulse: tx_msg is ready
    logic msg_done;                         //tx_fsm -> sequencer, 1-cycle pulse: the 16 bytes were sent

//input conditioning
    sync u_sync (
        .clk(clk), .cpu_resetn(cpu_resetn), .uart_rxd(uart_rxd), .uart_cts(uart_cts),
        .sw_rst(sw_rst),
        .hw_rst_n(hw_rst_n), .rst_n(rst_n), .rxd_s(rxd_s), .cts_s(cts_s)
    );

//uart rx: PHY and parser
    RX_fsm #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx_fsm (
        .clk(clk), .rst_n(rst_n), .rx(rxd_s), .seq_busy(seq_busy),
        .rx_byte(rx_byte), .rx_ready(rx_ready)
    );

    parser u_parser (
        .clk(clk), .rst_n(rst_n), .rx_ready(rx_ready), .rx_byte(rx_byte),
        .row_index(row_idx), .col_index(col_idx), .pixel_value(pix_val),
        .led(led_cmd), .RGB_wr_en(rgb_wr_en), .led_wr_en(led_wr_en),
        .req_addr(req_addr), .req_wdata(req_wdata),
        .req_wen(req_wen), .req_ren(req_ren),
        .rx_pkt(rx_pkt), .color_msg(color_msg), .cfg_msg(cfg_msg)
    );

//sequencer: PC requests, ROM -> FIFO, FIFO -> TX
    sequencer u_sequencer (
        .clk(clk), .rst_n(rst_n),
        .img_rgf_bus(img_bus), .fifo_rgf_bus(fifo_rgf_bus), .cnt_rgf_bus(cnt_bus), .sys_rgf_bus(sys_bus),
        .invalid_addr_evt(invalid_addr_evt), .ro_wr_evt(ro_wr_evt),
        .fifo_bus(fifo_bus),
        .req_addr(req_addr), .req_wdata(req_wdata), .req_wen(req_wen), .req_ren(req_ren),
        .rom_red_data(rom_red_data), .rom_green_data(rom_green_data), .rom_blue_data(rom_blue_data),
        .rom_addr(rom_addr),
        .msg_done(msg_done), .tx_valid(tx_valid), .tx_msg(tx_msg),
        .start_img(start_img), .img_col(img_col), .img_row(img_row),
        .img_idle(img_idle), .img_complete(img_complete), .img_error(img_error),
        .enable(enable),
        .seq_busy(seq_busy)
    );

//flow control to the PC: 1 = FPGA is busy, the PC stops sending (pin D3 -> FT2232 CTS)
    assign uart_rts = seq_busy;

//image storage
    rom u_rom (
        .clk(clk), .addr(rom_addr),
        .red_data(rom_red_data), .green_data(rom_green_data), .blue_data(rom_blue_data)
    );

//the same interface is connected twice: pixel side (seq_bus) and thresholds / status side (params_bus)
    seq_tx_img_fifo u_fifo (
        .clk(clk), .rst_n(rst_n),
        .seq_bus(fifo_bus), .params_bus(fifo_bus)
    );

//register files
    img_rgf u_img_rgf (
        .clk(clk), .rst_n(rst_n),
        .img_idle(img_idle), .img_row(img_row), .img_col(img_col),
        .img_complete(img_complete), .img_error(img_error),
        .start_img(start_img), .bus(img_bus)
    );

//fifo_bus.level is FIFO_THR_W bits, FIFO_STATUS.level is 1 bit wider
    fifo_rgf u_fifo_rgf (
        .clk(clk), .rst_n(rst_n),
        .fifo_level(FIFO_LVL_W'(fifo_bus.level)),
        .fifo_full(fifo_bus.full), .fifo_empty(fifo_bus.empty),
        .fifo_almost_full(fifo_bus.almost_full), .fifo_almost_empty(fifo_bus.almost_empty),
        .fifo_overflow(fifo_bus.overflow), .fifo_underflow(fifo_bus.underflow),
        .fifo_bus(fifo_bus), .bus(fifo_rgf_bus)
    );

    cnt_rgf u_cnt_rgf (
        .clk(clk), .rst_n(rst_n),
        .rx_pkt(rx_pkt), .color_msg(color_msg), .cfg_msg(cfg_msg), .tx_pkt(tx_pkt),
        .bus(cnt_bus)
    );

//reset by hw_rst_n only: sw_rst must not reset the register that creates it
    sys_rgf u_sys_rgf (
        .clk(clk), .rst_n(hw_rst_n),
        .invalid_addr_evt(invalid_addr_evt), .ro_wr_evt(ro_wr_evt),
        .sw_rst(sw_rst), .enable(enable),
        .bus(sys_bus)
    );

//uart tx: MAC and PHY
    tx_fsm u_tx_fsm (
        .clk(clk), .rst_n(rst_n),
        .tx_valid(tx_valid), .tx_msg(tx_msg), .cts_s(cts_s), .tx_done(tx_done),
        .tx_start(tx_start), .tx_data(tx_data), .msg_done(msg_done), .tx_pkt(tx_pkt)
    );

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_uart_tx (
        .clk(clk), .rst_n(rst_n), .tx_start(tx_start), .tx_data(tx_data),
        .tx(uart_txd), .tx_busy(tx_busy), .tx_done(tx_done)
    );

endmodule

