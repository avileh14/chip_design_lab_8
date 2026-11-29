`timescale 1ns/1ps

// tb_chip_top - system-level testbench for Lab 8
//   The testbench plays the PC: it only touches the chip_top pins.
//     uart_rxd : sends write / read commands (8N1, LSB first), waits while uart_rts is high
//     uart_txd : receives the 16-byte messages and checks every one of them
//     uart_cts : back pressure from the PC
//   Messages:
//     write    {W A2 A1 A0 , V 00 DH1 DH0 , V 00 DL1 DL0}    address = 3 ASCII hex characters, data = binary
//     read     {R A2 A1 A0}
//     response {R A2 A1 A0 , V 00 DH1 DH0 , V 00 DL1 DL0}
//     pixel    {R R2 R1 R0 , C C2 C1 C0 , P R  G  B}         row / col = 24-bit binary
//   The expected pixels come from a second instance of the ROM (u_ref_rom).


module tb_chip_top;
    import pkg_sys::*;
    import pkg_rgf::*;

    localparam int CLK_PERIOD = 10;             // ns, 100 MHz (timescale is 1ns)
    localparam int CPB        = 16;             // clocks per UART bit in simulation (the chip default is 100 = 1 Mbps)
    localparam int BYTE_CLKS  = 10*CPB;         // one UART byte: start + 8 data + stop
    localparam int MSG_CLKS   = MSG_LEN*BYTE_CLKS;      // one 16-byte message
    localparam int N_SHORT    = 16_000;         // pixels to receive in the first image. The image starts with 13,971
                                                // white pixels: fewer than ~14,500 does not check any colour
    localparam bit FULL_IMAGE = 0;              // 1 = receive the whole image at the end (long simulation)
    localparam int N_PIXELS   = IMG_HEIGHT*IMG_WIDTH;   // 65536
    localparam int TIMEOUT_CYCLES = FULL_IMAGE ? 400_000_000 : 100_000_000;
    localparam int PIX_TIMEOUT = 40;            // message times without a new pixel message before wait_pixels gives up

    logic clk = 0;
    logic cpu_resetn = 0;
    logic uart_rxd = 1;                         // PC -> FPGA, idle = 1
    logic uart_cts = 0;                         // PC -> FPGA flow control, 0 = PC can receive
    logic uart_txd;                             // FPGA -> PC
    logic uart_rts;                             // FPGA -> PC flow control, 1 = FPGA is busy

//DUT signals
    chip_top #(.CLKS_PER_BIT(CPB)) dut (
        .clk        (clk),
        .cpu_resetn (cpu_resetn),
        .uart_rxd   (uart_rxd),
        .uart_cts   (uart_cts),
        .uart_txd   (uart_txd),
        .uart_rts   (uart_rts)
    );
//clock
    always #(CLK_PERIOD/2) clk = ~clk;

    int sim_cycles = 0;

    always @(posedge clk) begin : clock_timeout
        sim_cycles <= sim_cycles + 1;
        if (sim_cycles == TIMEOUT_CYCLES)
            $fatal(1, "[%0t] TIMEOUT: the test did not finish in %0d cycles", $time, TIMEOUT_CYCLES);
    end

//refernce rom - the same rom module as inside the chip, used only to know what the next pixel must be.

    int exp_pix = 0;                            // index of the next pixel that must arrive (row*width + col)

    logic [ROM_ADDR_W-1:0] ref_addr;
    logic [ROM_WIDTH-1:0]  ref_red, ref_green, ref_blue;
    logic [BYTE-1:0]       exp_red, exp_green, exp_blue;

    rom u_ref_rom (
        .clk        (clk),
        .addr       (ref_addr),
        .red_data   (ref_red),
        .green_data (ref_green),
        .blue_data  (ref_blue)
    );

    //every ROM word holds 4 pixels, pixel 0 in the top byte
    assign ref_addr  = ROM_ADDR_W'(exp_pix / PUSH_BYTES_NUM);
    assign exp_red   = ref_red  [ROM_WIDTH-1 - BYTE*(exp_pix % PUSH_BYTES_NUM) -: BYTE];
    assign exp_green = ref_green[ROM_WIDTH-1 - BYTE*(exp_pix % PUSH_BYTES_NUM) -: BYTE];
    assign exp_blue  = ref_blue [ROM_WIDTH-1 - BYTE*(exp_pix % PUSH_BYTES_NUM) -: BYTE];

//PC receiver - samples uart_txd, builds 16-byte messages and checks each one. 
    int n_errors = 0;
    int n_pix_errors = 0;                       // pixel messages with a wrong row / column / colour

    logic [BYTE-1:0]   rx_b;                    // byte that is being received
    logic [BYTE-1:0]   msg [MSG_LEN];           // message that is being received
    int                msg_idx = 0;
    logic              ignore_rx = 0;           // 1 = do not check (around a SW reset the stream is cut)

    int                pixel_count    = 0;      // pixel messages received
    int                response_count = 0;      // read responses received
    logic [11:0]       rsp_addr;                // last read response
    logic [DATA_W-1:0] rsp_data;

    // ASCII hex character -> value (16 = not a hex character)
    function automatic int hex_val (input logic [BYTE-1:0] c);
        if (c >= "0" && c <= "9")      return c - "0";
        else if (c >= "A" && c <= "F") return c - "A" + 10;
        else                           return 16;
    endfunction

    function automatic void check_message ();
        logic [3*BYTE-1:0] row, col, pixel;
        if (msg[0] != "{" || msg[1] != "R" || msg[5] != "," || msg[10] != "," || msg[15] != "}") begin
            $error("[%0t] message with a bad frame: %p", $time, msg);
            n_errors++;
        end
        else if (msg[6] == "C" && msg[11] == "P") begin                 // pixel message
            row   = {msg[2],  msg[3],  msg[4]};
            col   = {msg[7],  msg[8],  msg[9]};
            pixel = {msg[12], msg[13], msg[14]};
            if (row !== 24'(exp_pix / IMG_WIDTH) || col !== 24'(exp_pix % IMG_WIDTH) ||
                pixel !== {exp_red, exp_green, exp_blue}) begin
                n_pix_errors++;
                if (n_pix_errors <= 10)                                 // print only the first 10, count all of them
                    $error("[%0t] pixel %0d: got row %0d col %0d rgb %06h, expected row %0d col %0d rgb %06h",
                       $time, pixel_count, row, col, pixel,
                       exp_pix / IMG_WIDTH, exp_pix % IMG_WIDTH, {exp_red, exp_green, exp_blue});
                n_errors++;
            end
            exp_pix++;
            pixel_count++;
        end
        else if (msg[6] == "V" && msg[11] == "V" && msg[7] == 8'h00 && msg[12] == 8'h00 &&
                 hex_val(msg[2]) < 16 && hex_val(msg[3]) < 16 && hex_val(msg[4]) < 16) begin   // read response
            rsp_addr = {4'(hex_val(msg[2])), 4'(hex_val(msg[3])), 4'(hex_val(msg[4]))};
            rsp_data = {msg[8], msg[9], msg[13], msg[14]};
            response_count++;
        end
        else begin
            $error("[%0t] unknown message: %p", $time, msg);
            n_errors++;
        end
    endfunction

    always begin : pc_receiver
        @(negedge uart_txd);                            // start bit
        repeat (CPB/2) @(posedge clk);                  // middle of the start bit
        if (uart_txd !== 0 && !ignore_rx) begin
            $error("[%0t] UART start bit error", $time);
            n_errors++;
        end
        for (int i = 0; i < BYTE; i++) begin
            repeat (CPB) @(posedge clk);                // middle of data bit i
            rx_b[i] = uart_txd;                         // LSB first
        end
        repeat (CPB) @(posedge clk);                    // middle of the stop bit
        if (uart_txd !== 1 && !ignore_rx) begin
            $error("[%0t] UART stop bit error", $time);
            n_errors++;
        end
        if (!ignore_rx) begin
            msg[msg_idx] = rx_b;
            if (msg_idx == MSG_LEN-1) begin
                msg_idx = 0;
                check_message();
            end
            else begin
                msg_idx++;
            end
        end
    end

    // uart_rts must never be unknown after reset
    always @(posedge clk) begin : check_rts_known
        if (cpu_resetn && (uart_rts === 1'bx || uart_txd === 1'bx)) begin
            $error("[%0t] uart_rts / uart_txd is unknown", $time);
            n_errors++;
        end
    end

 //intial functions and tasks
    int n_cmd = 0;                              // valid commands sent since the last reset (= RX_PKT_CNT)
    int tx_base = 0;                            // messages received before the last reset
    logic [DATA_W-1:0] rd_val;                  // value of the last read

    task automatic reset ();
        cpu_resetn = 0;
        repeat (5) @(negedge clk);
        cpu_resetn = 1;
        repeat (10) @(negedge clk);
    endtask

    task automatic check (input string name, input logic ok);
        if (ok) $display("  pass  %s", name);
        else begin
            $error("[%0t] FAIL  %s", $time, name);
            n_errors++;
        end
    endtask

    // value -> ASCII hex character
    function automatic logic [BYTE-1:0] hex_char (input logic [3:0] v);
        return (v <= 4'd9) ? 8'("0") + 8'(v) : 8'("A") + 8'(v) - 8'd10;
    endfunction

    // one UART byte to the chip. Like a PC with RTS/CTS flow control: waits while uart_rts is high
    task automatic send_byte (input logic [BYTE-1:0] b);
        int waited;
        waited = 0;
        while (uart_rts && waited < 100*MSG_CLKS) begin // the PC waits while the FPGA is busy, but not forever
            @(negedge clk);
            waited++;
        end
        if (uart_rts) begin
            $error("[%0t] FAIL  uart_rts is stuck high, the byte is sent anyway", $time);
            n_errors++;
        end
        uart_rxd = 0;                                   // start bit
        repeat (CPB) @(negedge clk);
        for (int i = 0; i < BYTE; i++) begin
            uart_rxd = b[i];                            // LSB first
            repeat (CPB) @(negedge clk);
        end
        uart_rxd = 1;                                   // stop bit
        repeat (CPB) @(negedge clk);
    endtask

    task automatic write_message (input logic [11:0] a, input logic [DATA_W-1:0] d);
        send_byte("{");  send_byte("W");
        send_byte(hex_char(a[11:8]));  send_byte(hex_char(a[7:4]));  send_byte(hex_char(a[3:0]));
        send_byte(",");  send_byte("V");  send_byte(8'h00);  send_byte(d[31:24]);  send_byte(d[23:16]);
        send_byte(",");  send_byte("V");  send_byte(8'h00);  send_byte(d[15:8]);   send_byte(d[7:0]);
        send_byte("}");
        n_cmd++;
        repeat (10) @(negedge clk);
    endtask

    task automatic read_message (input logic [11:0] a);
        send_byte("{");  send_byte("R");
        send_byte(hex_char(a[11:8]));  send_byte(hex_char(a[7:4]));  send_byte(hex_char(a[3:0]));
        send_byte("}");
        n_cmd++;
    endtask

    // read a register and wait for its response (up to 60 message times)
    task automatic read_reg (input logic [11:0] a);
        int count0, waited;
        count0 = response_count;
        waited = 0;
        read_message(a);
        while (response_count == count0 && waited < 60*MSG_CLKS) begin
            @(posedge clk);
            waited++;
        end
        if (response_count == count0) begin
            $error("[%0t] no response to the read of address 0x%03h", $time, a);
            n_errors++;
            rd_val = 'x;
        end
        else begin
            if (rsp_addr !== a) begin
                $error("[%0t] response address 0x%03h, expected 0x%03h", $time, rsp_addr, a);
                n_errors++;
            end
            rd_val = rsp_data;
        end
    endtask

    task automatic read_check (input logic [11:0] a, input logic [DATA_W-1:0] expected, input string name);
        read_reg(a);
        check($sformatf("%s: read 0x%08h, expected 0x%08h", name, rd_val, expected), rd_val === expected);
    endtask

    // wait until n pixel messages were received.
    // gives up (and reports) if no new pixel message arrives for PIX_TIMEOUT message times
    task automatic wait_pixels (input int n);
        int last, quiet;
        last  = pixel_count;
        quiet = 0;
        while (pixel_count < n && quiet < PIX_TIMEOUT*MSG_CLKS) begin
            @(posedge clk);
            if (pixel_count != last) begin
                last  = pixel_count;
                quiet = 0;
            end
            else quiet++;
        end
        if (pixel_count < n) begin
            $error("[%0t] FAIL  the pixel stream stopped: %0d pixel messages received, waiting for %0d",
                   $time, pixel_count, n);
            n_errors++;
        end
    endtask

    // wait some time and check that no pixel message arrives
    task automatic check_stream_stopped (input string name);
        int count0;
        repeat (3*MSG_CLKS) @(posedge clk);             // let the message in flight finish
        count0 = pixel_count;
        repeat (5*MSG_CLKS) @(posedge clk);
        check(name, pixel_count == count0);
    endtask

//initial
    int count0;
    int err0;                                   // n_errors at the start of the current step
    int waited;
    logic level_ok;

    initial begin
        reset();
        $display("=== tb_chip_top: %0d clocks per UART bit, full image = %0d", CPB, FULL_IMAGE);

        $display("--- 1. registers after reset, through the whole UART path");
        read_check(SYS_VERSION[11:0], 32'h0008_0001, "SYS_VERSION");
        read_check(IMG_STATUS[11:0],  32'h0014_0100, "IMG_STATUS ready, 256x256");
        read_check(IMG_TX_MON[11:0],  32'h0000_0000, "IMG_TX_MON");
        read_check(IMG_CTRL[11:0],    32'h0000_0000, "IMG_CTRL");
        read_check(FIFO_CFG[11:0],    32'h0000_0016, "FIFO_CFG af=6 ae=2");
        read_check(FIFO_STATUS[11:0], 32'h0000_00A0, "FIFO_STATUS empty, almost_empty");
        read_check(SYS_CTRL[11:0],    32'h0000_0002, "SYS_CTRL enable");
        read_check(SYS_STATUS[11:0],  32'h0000_0000, "SYS_STATUS");
        read_check(RX_PKT_CNT[11:0],    n_cmd,          "RX_PKT_CNT");
        read_check(TX_PKT_CNT[11:0],    response_count, "TX_PKT_CNT");
        read_check(CFG_MSG_CNT[11:0],   n_cmd,          "CFG_MSG_CNT");
        read_check(COLOR_MSG_CNT[11:0], 32'h0000_0000,  "COLOR_MSG_CNT");

        $display("--- 2. write and read back");
        write_message(FIFO_CFG[11:0], 32'hFFFF_FFFF);
        read_check(FIFO_CFG[11:0], 32'h0000_003F, "FIFO_CFG all ones, reserved = 0");
        write_message(FIFO_CFG[11:0], 32'h0000_0016);
        read_check(FIFO_CFG[11:0], 32'h0000_0016, "FIFO_CFG back to default");

        $display("--- 3. error flags");
        read_check(12'h014, 32'h0000_0000, "unmapped address reads 0");
        read_check(SYS_STATUS[11:0], 32'h0000_0001, "SYS_STATUS invalid_addr_err");
        read_check(SYS_STATUS[11:0], 32'h0000_0000, "SYS_STATUS cleared by the read");
        write_message(SYS_VERSION[11:0], 32'h1234_5678);
        read_check(SYS_STATUS[11:0], 32'h0000_0002, "SYS_STATUS ro_wr_err");
        read_check(SYS_VERSION[11:0], 32'h0008_0001, "SYS_VERSION unchanged");
        check("no pixel message before start", pixel_count == 0);

        $display("--- 4. start image");
        err0 = n_errors;
        write_message(IMG_CTRL[11:0], 32'h0000_0001);
        wait_pixels(3);
        read_check(IMG_STATUS[11:0], 32'h0004_0100, "IMG_STATUS ready = 0 during the image");
        write_message(IMG_CTRL[11:0], 32'h0000_0001);           // start during an image: ignored
        wait_pixels(pixel_count + 3);
        check("start during an image is ignored, the stream continues in order", n_errors == err0);

        $display("--- 5. reads in the middle of the image");
        err0 = n_errors;
        read_reg(IMG_TX_MON[11:0]);
        $display("        IMG_TX_MON = 0x%08h (row %0d, col %0d), pixels received: %0d",
                 rd_val, rd_val[9:0], rd_val[19:10], pixel_count);
        check("IMG_TX_MON row / col follow the stream, no flags",
              rd_val[21:20] == 2'b00 &&
              int'(rd_val[9:0])*IMG_WIDTH + int'(rd_val[19:10]) >= pixel_count - 1 &&
              int'(rd_val[9:0])*IMG_WIDTH + int'(rd_val[19:10]) <= pixel_count + 1);
        level_ok = 1;
        repeat (8) begin
            read_reg(IMG_TX_MON[11:0]);
            read_reg(FIFO_STATUS[11:0]);
            if (rd_val[9:8] != 2'b00 || rd_val[FIFO_LVL_W-1:0] > FIFO_DEPTH) begin
                level_ok = 0;
                $display("        FIFO_STATUS = 0x%08h (level %0d)", rd_val, rd_val[FIFO_LVL_W-1:0]);
            end
            wait_pixels(pixel_count + 3);
        end
        check("FIFO_STATUS during the image: level <= FIFO_DEPTH, no overflow, no underflow", level_ok);
        check("16 reads answered between the pixel messages", n_errors == err0);

        $display("--- 6. CTS back pressure from the PC");
        wait_pixels(pixel_count + 2);
        uart_cts = 1;
        check_stream_stopped("no pixel message while CTS is high");
        count0 = response_count;
        read_message(FIFO_STATUS[11:0]);                        // a read while the PC cannot receive
        repeat (3*MSG_CLKS) @(posedge clk);
        check("read during CTS: no response yet, RTS is high", response_count == count0 && uart_rts === 1'b1);
        uart_cts = 0;
        waited = 0;
        while (response_count == count0 && waited < 60*MSG_CLKS) begin
            @(posedge clk);
            waited++;
        end
        check("response arrives after CTS drops", response_count != count0 && rsp_addr === FIFO_STATUS[11:0]);
        wait_pixels(pixel_count + 4);

        $display("--- 7. SYS_CTRL.enable = 0 pauses the image, = 1 resumes");
        err0 = n_errors;
        write_message(SYS_CTRL[11:0], 32'h0000_0000);
        check_stream_stopped("no pixel message while enable = 0");
        read_check(SYS_CTRL[11:0], 32'h0000_0000, "registers are still served");
        write_message(SYS_CTRL[11:0], 32'h0000_0002);
        wait_pixels(pixel_count + 6);
        check("stream resumed after enable = 1", n_errors == err0);

        wait_pixels(N_SHORT);
        check($sformatf("%0d pixels received in order, same as the ROM", pixel_count),
              pixel_count >= N_SHORT && n_pix_errors == 0);

        $display("--- 8. SW reset in the middle of the image");
        ignore_rx = 1;                                          // the message in flight is cut by the reset
        write_message(SYS_CTRL[11:0], 32'h0000_0003);           // sw_rst = 1, enable stays 1
        repeat (3*MSG_CLKS) @(posedge clk);
        msg_idx = 0;
        ignore_rx = 0;
        n_cmd = 0;                                              // the counters were reset too
        tx_base = pixel_count + response_count;
        count0 = pixel_count;
        repeat (5*MSG_CLKS) @(posedge clk);
        check("stream stopped after sw_rst", pixel_count == count0);
        read_check(IMG_STATUS[11:0], 32'h0014_0100, "IMG_STATUS ready again");
        read_check(SYS_CTRL[11:0],   32'h0000_0002, "SYS_CTRL: sw_rst cleared itself, enable kept");
        read_check(RX_PKT_CNT[11:0], n_cmd,         "RX_PKT_CNT restarted");
        read_check(TX_PKT_CNT[11:0], pixel_count + response_count - tx_base, "TX_PKT_CNT restarted");

        exp_pix = 0;                                            // a new image starts from pixel (0,0)
        count0 = pixel_count;
        err0 = n_errors;
        write_message(IMG_CTRL[11:0], 32'h0000_0001);

        if (!FULL_IMAGE) begin
            wait_pixels(count0 + 40);
            check("new image after sw_rst starts from pixel (0,0)", n_errors == err0);
        end
        else begin
            $display("--- 9. full image");
            while (pixel_count < count0 + N_PIXELS) begin
                wait_pixels(((pixel_count + 8192) < (count0 + N_PIXELS)) ? pixel_count + 8192 : count0 + N_PIXELS);
                $display("        [%0t] %0d pixels received", $time, pixel_count - count0);
            end
            repeat (3*MSG_CLKS) @(posedge clk);
            check($sformatf("full image: %0d pixels, all in order, same as the ROM", pixel_count - count0),
                  pixel_count == count0 + N_PIXELS && n_errors == err0);
            read_check(IMG_STATUS[11:0], 32'h0014_0100, "IMG_STATUS ready after the image");
            write_message(IMG_CTRL[11:0], 32'h0000_0001);       // blocked: complete is still set
            repeat (5*MSG_CLKS) @(posedge clk);
            check("start is blocked while complete is set", pixel_count == count0 + N_PIXELS);
            read_check(IMG_TX_MON[11:0], 32'h0013_FCFF, "IMG_TX_MON complete, row 255, col 255");
            read_check(IMG_TX_MON[11:0], 32'h0003_FCFF, "IMG_TX_MON complete cleared by the read");
            read_check(TX_PKT_CNT[11:0], pixel_count + response_count - tx_base, "TX_PKT_CNT = pixels + responses");
            exp_pix = 0;
            err0 = n_errors;
            write_message(IMG_CTRL[11:0], 32'h0000_0001);       // accepted now
            wait_pixels(count0 + N_PIXELS + 20);
            check("second image starts from pixel (0,0)", n_errors == err0);
        end

        // summary
        $display("pixel messages: %0d, read responses: %0d, errors: %0d", pixel_count, response_count, n_errors);
        if (n_errors == 0)
            $display("\n=== tb_chip_top PASSED ===");
        else
            $display("\n=== tb_chip_top FAILED: %0d errors ===", n_errors);
        $finish;
    end

endmodule        
