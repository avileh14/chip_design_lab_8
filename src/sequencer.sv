`timescale 1ns/1ps

module sequencer 
    import pkg_sys::*; 
    import pkg_rgf::*; (

    input logic clk, rst_n,

    // --- addr_xbar (register bus) ---
    seq_xbar_if.master xbar_bus,

    // --- FIFO ---
    fifo_if.sequencer  fifo_bus,
    
    // --- parser (requests from the PC) ---
    input logic [ADDR_W-1:0] req_addr,       // register address {A2, A1, A0}
    input logic [DATA_W-1:0] req_wdata,     // write data {DH1, DH0, DL1, DL0}
    input logic req_wen,                   // write command to sequencer (1 cycle)
    input logic req_ren,            // read command to sequencer (1 cycle)


    // --- ROM ---
    input  logic [PUSH_WIDTH-1:0] rom_red_data,     // {R0,R1,R2,R3} from the ROM
    input  logic [PUSH_WIDTH-1:0] rom_green_data,   // {G0,G1,G2,G3}
    input  logic [PUSH_WIDTH-1:0] rom_blue_data,    // {B0,B1,B2,B3}
    output logic [ROM_ADDR_W-1:0] rom_addr,  // to the RGB ROMs
    

    // --- tx_fsm ---
    input logic msg_done,       // 1-cycle pulse: tx_fsm finished sending a message
    output logic tx_valid,      // 1 cycle: tx_msg is ready, tx_fsm samples it
    output logic [127:0] tx_msg,  // to tx_fsm 

    // --- img_rgf ---
    input  logic start_img,       // 1-cycle pulse: the PC wrote IMG_CTRL.start = 1
    output logic [IMG_DIM_W-1:0] img_col,         // current column (0..255) -> IMG_TX_MON.col_cnt
    output logic [IMG_DIM_W-1:0] img_row,         // current row (0..255)    -> IMG_TX_MON.row_cnt
    output logic  img_idle,        // 1 = idle, a new image read can start -> IMG_STATUS.ready
    output logic  img_complete,    // 1-cycle pulse: the last pixel message was sent -> IMG_TX_MON.complete
    output logic  img_error,       // 1-cycle pulse: FIFO overflow / underflow -> IMG_TX_MON.error

    // --- sys_rgf ---
    input  logic  enable,          // SYS_CTRL.enable: 0 = no ROM reads, no image transmit (RGF requests still served)

    // --- RTS / RX_fsm ---
    output logic seq_busy          // 1 = processing a request: to RX_fsm and to uart_rts (active low -> PC stops)
    );


    // =====================================================================
    // internal signals
    // =====================================================================

    // --- shared (used by more than one part) ---
    logic   img_start;      // 1-cycle pulse: a new image transfer starts (parts B and C)
    logic   img_msg_sel;    // 1 = pixel message, 0 = RGF response (which part uses the TX)

    // --- part A: requests from the PC ---
    logic [11:0]        rsp_addr_q;     // RGF response address (latched in part A)
    logic [DATA_W-1:0]  rsp_data_q;     // RGF response data    (latched in part A)

    // --- part B: ROM -> FIFO ---
    logic        rom_last;       // rom_addr points to the last ROM word
    logic        pushing;        // 1 = image transfer in progress on the ROM side (until the last word is pushed)
    logic        pause;          // 1 = ROM reads stopped: set at almost_full, cleared at almost_empty
    logic        push_ok;        // 1 = a word may be pushed now (transfer on, not paused, enabled, FIFO not full)
    logic [1:0]  push_cntr;      // 0..3: wr_en once every 4 cycles (the FIFO buffer writes 4 pixels)

    // --- part C: FIFO -> TX ---
    logic                   tx_busy;        // 1 = a message is being sent, waiting for msg_done
    logic [FIFO_WIDTH-1:0]  pixel_q;        // the pixel that is being sent (stored at the pop)
    logic                   col_last;       // img_col is the last column of the image (255)
    logic                   row_last;       // img_row is the last row of the image (255)

    // =====================================================================
    // shared logic
    // =====================================================================

    // start only if enabled and not in the middle of a transfer
    assign img_start   = start_img && enable && img_idle;

    // which message goes to the TX: for now pixel messages only (part A will change it)
    assign img_msg_sel = 1'b1;

    // busy while processing a request from the PC (lab spec, item 7) - not during the image
    always_comb begin : seq_busy_assign
        seq_busy = req_wen | req_ren; //| rsp_pending;
    end

    // idle flag: 1 = no image transfer in progress, 0 = a transfer is in progress
    // set at reset, cleared at img_start, set again at img_complete or img_error
    always_ff @(posedge clk or negedge rst_n) begin : img_idle_flag
        if (!rst_n)
            img_idle <= 1'b1;
        else if (img_start)
            img_idle <= 1'b0;          // new image: not idle
        else if (img_complete || img_error)
            img_idle <= 1'b1;           // the last pixel was sent or an error occurred: back to idle
    end

    // the last pixel message was sent: the last column of the last row was sent and tx_fsm reported msg_done
    // !img_idle: only once per image (the counters hold on 255/255 after the last pixel)
    assign img_complete = msg_done && row_last && col_last && !img_idle;
    
    assign img_error = fifo_bus.overflow || fifo_bus.underflow;


    // =====================================================================
    // part A: requests from the PC
    // =====================================================================

    // TODO: write / read through seq_xbar_if, latch rsp_addr_q / rsp_data_q


    // =====================================================================
    // part B: ROM -> FIFO
    // =====================================================================

    // the ROM words go straight to the FIFO buffer (the unpack to single pixels is in the FIFO)
    assign fifo_bus.red_push_px   = rom_red_data;
    assign fifo_bus.green_push_px = rom_green_data;
    assign fifo_bus.blue_push_px  = rom_blue_data;

    assign rom_last       = (rom_addr == ROM_ADDR_W'(ROM_DEPTH-1));
    assign push_ok        = pushing && !pause && enable && !fifo_bus.full;
    assign fifo_bus.wr_en = push_ok && (push_cntr == 2'd3);         // once every 4 cycles

    // ROM address counter: back to 0 on a new image, +1 every time a word is pushed to the FIFO,
    // stays on the last word at the end of the image (no wrap - otherwise the image would start again)
    always_ff @(posedge clk or negedge rst_n) begin : rom_addr_cnt
        if (!rst_n)
            rom_addr <= '0;
        else if (img_start)
            rom_addr <= '0;                     // new image: first word
        else if (fifo_bus.wr_en && !rom_last)
            rom_addr <= rom_addr + 1'b1;        // the word was pushed: next word
    end

    // transfer flag (ROM side): on from img_start until the last word is pushed
    always_ff @(posedge clk or negedge rst_n) begin : pushing_flag
        if (!rst_n)
            pushing <= '0;
        else if (img_start)
            pushing <= '1;                      // new image: start pushing
        else if (fifo_bus.wr_en && rom_last)
            pushing <= '0;                      // the last word was pushed: stop
    end

    // pause flag (hysteresis): stop at almost_full, resume only at almost_empty
    always_ff @(posedge clk or negedge rst_n) begin : pause_flag
        if (!rst_n)
            pause <= '0;
        else if (fifo_bus.almost_full)
            pause <= '1;                        // FIFO almost full: stop reading the ROM
        else if (fifo_bus.almost_empty)
            pause <= '0;                        // FIFO almost empty: resume
    end

    // push counter: 0,1,2,3,0,... while pushing is allowed - wr_en at 3
    always_ff @(posedge clk or negedge rst_n) begin : push_cntr_gen
        if (!rst_n)
            push_cntr <= '0;
        else if (img_start)
            push_cntr <= '0;                    // new image: count from 0
        else if (push_ok)
            push_cntr <= push_cntr + 1'b1;      // 2 bits wrap by themselves
    end


    // =====================================================================
    // part C: FIFO -> TX
    // =====================================================================

    // pop a pixel when the FIFO has one and the TX is free (enable = 0 also stops the image transmit)
    assign fifo_bus.rd_en = enable && !tx_busy && !fifo_bus.empty;

    assign col_last = (img_col == IMG_DIM_W'(IMG_WIDTH-1));
    assign row_last = (img_row == IMG_DIM_W'(IMG_HEIGHT-1));

    // TX busy flag: on from the pop of a pixel until tx_fsm reports msg_done
    always_ff @(posedge clk or negedge rst_n) begin : tx_busy_flag
        if (!rst_n)
            tx_busy <= '0;
        else if (fifo_bus.rd_en)
            tx_busy <= '1;                      // a pixel was popped: start sending it
        else if (msg_done)
            tx_busy <= '0;                      // tx_fsm finished sending the message
    end

    // pixel register: holds the popped pixel while the message is sent
    always_ff @(posedge clk or negedge rst_n) begin : pixel_reg
        if (!rst_n)
            pixel_q <= '0;
        else if (fifo_bus.rd_en)
            pixel_q <= fifo_bus.pop_px;         // a pixel was popped: store it
    end

    // message valid: the pop cycle delayed by one - pixel_q (and so tx_msg) is ready only in the next cycle
    always_ff @(posedge clk or negedge rst_n) begin : tx_valid_reg
        if (!rst_n)
            tx_valid <= '0;
        else
            tx_valid <= fifo_bus.rd_en;         // 1-cycle pulse, one cycle after the pop
    end

    // row / column of the pixel message being sent: they hold during the whole message
    // and move to the next pixel only after msg_done (the composer reads them in the tx_valid cycle)
    always_ff @(posedge clk or negedge rst_n) begin : img_col_cntr
        if (!rst_n)
            img_col <= '0;
        else if (img_start)
            img_col <= '0;                      // new image
        else if (img_complete || img_idle)
            img_col <= img_col;                 // last pixel sent / no image: hold (255 at the end)
        else if (msg_done && col_last)
            img_col <= '0;                      // end of the row: back to column 0
        else if (msg_done)
            img_col <= img_col + 1'b1;          // next column
    end

    always_ff @(posedge clk or negedge rst_n) begin : img_row_cntr
        if (!rst_n)
            img_row <= '0;
        else if (img_start)
            img_row <= '0;                      // new image
        else if (img_complete || img_idle)
            img_row <= img_row;                 // last pixel sent / no image: hold (255 at the end)
        else if (msg_done && col_last)
            img_row <= img_row + 1'b1;          // the last column was sent: next row
    end

    // message composer: builds the 16-byte message (pixel / RGF response) for tx_fsm
    msg_composer #(
        .IMG_DIM_W (IMG_DIM_W)
    ) u_msg_composer (
        .img_msg  (img_msg_sel),                // 0 = RGF response, 1 = pixel
        .rsp_addr (rsp_addr_q),                 // [11:0] address of the RGF response
        .rsp_data (rsp_data_q),                 // [31:0] value of the RGF response
        .row      (img_row),                    // [9:0]
        .col      (img_col),                    // [9:0]
        .pixel    (pixel_q),                    // [23:0]
        .tx_msg   (tx_msg)                      // [127:0] -> to tx_fsm
    );

endmodule
