`timescale 1ns / 1ps

module tb_fifo;
    import pkg_sys::*;
    import pkg_rgf::*;
    localparam int CLK_PERIOD = 10;                 // 100 MHz

//DUT signals
    logic clk = 0;
    logic rst_n = 0;

    fifo_if fifo_bus ();                    // all FIFO signals: push / pop side and thresholds / flags side

//DUT: the same interface on both ports.
    seq_tx_img_fifo dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .seq_bus    (fifo_bus),             // wr_en, rd_en, push_px -> / <- pop_px, flags
        .params_bus (fifo_bus)              // thresholds -> / <- level, flags
    );

    always #(CLK_PERIOD/2) clk = ~clk;

    int errors = 0;

//reference model: the pixels that should be in the FIFO, oldest first
    logic [FIFO_WIDTH-1:0] model_q [$];

//monitor: count the overflow / underflow pulses of the FIFO (they are 1-cycle pulses)
    int overflow_cnt = 0, underflow_cnt = 0;
    always @(posedge clk) begin
        if (fifo_bus.overflow)  overflow_cnt++;
        if (fifo_bus.underflow) underflow_cnt++;
    end


//one check: print FAIL and count it if the condition is false
    task automatic check(input string name, input logic ok);
        if (!ok) begin $display("  FAIL  %s", name); errors++; end
    endtask

//stop the simulation if it hangs
    initial begin
        #100_000;
        $display("tb_fifo FAILED: timeout");
        $finish;
    end

//drive the inputs of the FIFO to their idle values, thresholds as after reset of fifo_rgf
//(there is no fifo_rgf in this TB - the TB gives the thresholds itself)
    task automatic init_inputs();
        fifo_bus.wr_en = 0;
        fifo_bus.rd_en = 0;
        fifo_bus.red_push_px = '0;
        fifo_bus.green_push_px = '0;
        fifo_bus.blue_push_px  = '0;
        fifo_bus.almost_full_threshold  = FIFO_AF_THR_RST;   // 6
        fifo_bus.almost_empty_threshold = FIFO_AE_THR_RST;   // 2
    endtask

//push one word from each ROM (4 pixels), like the sequencer: wr_en high for one clock,
//then 3 clocks without wr_en - the FIFO writes pixels 1..3 from its buffer.
//the model gets the 4 pixels only if the FIFO accepts the word (not full)
    task automatic push_word(input logic [PUSH_WIDTH-1:0] r, g, b);
        @(negedge clk);
        fifo_bus.red_push_px   = r;
        fifo_bus.green_push_px = g;
        fifo_bus.blue_push_px  = b;
        fifo_bus.wr_en         = 1;
        if (!fifo_bus.full)                                 // accepted at the next rising edge
            for (int k = 0; k < PUSH_BYTES_NUM; k++)
                model_q.push_back({r[PUSH_WIDTH-1 - k*BYTE -: BYTE],
                                   g[PUSH_WIDTH-1 - k*BYTE -: BYTE],
                                   b[PUSH_WIDTH-1 - k*BYTE -: BYTE]});
        @(negedge clk);
        fifo_bus.wr_en = 0;
        repeat (PUSH_BYTES_NUM-1) @(negedge clk);           // wait for pixels 1..3
    endtask

//pop one pixel, like the sequencer: rd_en high for one clock.
//the FIFO is show-ahead - pop_px already shows the next pixel before rd_en,
//so it is compared with the head of the model before the read
    task automatic pop_check();
    logic [FIFO_WIDTH-1:0] expected_px; 
        @(negedge clk);
        if (!fifo_bus.empty) begin
            expected_px = model_q.pop_front();  // the next pixel the FIFO should give
            check($sformatf("pop: got %h expected %h", fifo_bus.pop_px, expected_px),
                fifo_bus.pop_px === expected_px);
        end
        fifo_bus.rd_en = 1;
        @(negedge clk);
        fifo_bus.rd_en = 0;
    endtask

    //compare the FIFO flags with the model (use only when no pixel waits in the FIFO buffer)
    task automatic check_flags(input string where);
        int n;
        n = model_q.size();
        check($sformatf("%s: level %0d expected %0d", where, fifo_bus.level, n), fifo_bus.level === n);
        check($sformatf("%s: empty %0d expected %0d", where, fifo_bus.empty, n == 0), fifo_bus.empty === (n == 0));
        check($sformatf("%s: full %0d expected %0d", where, fifo_bus.full, n == FIFO_DEPTH-1), fifo_bus.full === (n === FIFO_DEPTH-1));
        check($sformatf("%s: almost_empty %0d expected %0d", where, fifo_bus.almost_empty, n <= fifo_bus.almost_empty_threshold),
            fifo_bus.almost_empty === (n <= fifo_bus.almost_empty_threshold));
        check($sformatf("%s: almost_full %0d expected %0d", where, fifo_bus.almost_full, n >= fifo_bus.almost_full_threshold),
            fifo_bus.almost_full === (n >= fifo_bus.almost_full_threshold));    
    endtask

    //reset in the middle of a test: inputs back to idle (and thresholds to their reset values),
    //the model is emptied because the FIFO is empty after reset, rst_n is low for 3 clocks
    task automatic do_reset();
        @(negedge clk);
        rst_n = 0;
        init_inputs();
        model_q.delete();
        repeat (3) @(negedge clk);
        rst_n = 1;
    endtask

////////////////////////////////////////////////////////////////
///////////////////////////////////////////////////////////////
//main test sequence
    initial begin
        init_inputs();                  // idle inputs before reset is released
        #20 rst_n = 1;                  // release reset

//test 1: state after reset, and reset in the middle of work
        $display("Test 1: reset");
        @(negedge clk);
        check_flags("after reset");
        check("after reset: overflow is 0",  fifo_bus.overflow  === 0);
        check("after reset: underflow is 0", fifo_bus.underflow === 0);
        push_word(32'h0102_0304, 32'h1112_1314, 32'h2122_2324);    // FIFO not empty: 4 pixels
        check_flags("before the reset in the middle");
        do_reset();
        @(negedge clk);
        check_flags("after reset in the middle");
        check("after reset in the middle: overflow is 0",  fifo_bus.overflow  === 0);
        check("after reset in the middle: underflow is 0", fifo_bus.underflow === 0);

//test 2: write while the FIFO is full - overflow pulse, the word is dropped, the contents do not change
        $display("Test 2: write while full");
        do_reset();
        push_word(32'hA0A1_A2A3, 32'hB0B1_B2B3, 32'hC0C1_C2C3);    // 4 pixels
        push_word(32'hD0D1_D2D3, 32'hE0E1_E2E3, 32'hF0F1_F2F3);    // 3 more fit (= 7, full), the 4th waits in the buffer
        pop_check();                                                // one pixel out - the waiting pixel is written
        repeat (2) @(negedge clk);
        check_flags("full, nothing waits in the buffer");           // 7 pixels: full = 1, almost_full = 1
        begin
            int ov_before;
            ov_before = overflow_cnt;
            push_word(32'h1111_1111, 32'h2222_2222, 32'h3333_3333); // FIFO full: this word must be dropped
            check($sformatf("overflow pulses: %0d expected 1", overflow_cnt - ov_before), overflow_cnt - ov_before == 1);
        end
        check_flags("after the dropped word");                      // still 7, nothing changed
        repeat (7) pop_check();                                     // the 7 pixels come out in order, not the dropped word
        check_flags("empty again");

//test 3: read while the FIFO is empty - underflow pulse, nothing is read, the contents do not change
        $display("Test 3: read while empty");
        do_reset();
        repeat (2) @(negedge clk);
        check_flags("empty");
        begin
            int uf_before;
            uf_before = underflow_cnt;
            pop_check();                                        // FIFO empty: this read must generate an underflow pulse
            check($sformatf("underflow pulses: %0d expected 1", underflow_cnt - uf_before), underflow_cnt - uf_before == 1);
        end
        check_flags("after the underflow pulse");                   // still empty, nothing changed
        push_word(32'h5555_5555, 32'h6666_6666, 32'h7777_7777);    // write after the underflow ...
        repeat (4) pop_check();                                     // ... the 4 pixels come out in order: rd_pointer did not move
        check_flags("empty again");

//test 4: burst stopped by full - the last pixel waits in the buffer and is written after a read, no pixel is lost
        $display("Test 4: burst stopped by full");
        do_reset();
        push_word(32'hA0A1_A2A3, 32'hB0B1_B2B3, 32'hC0C1_C2C3);    // 4 pixels
        push_word(32'hD0D1_D2D3, 32'hE0E1_E2E3, 32'hF0F1_F2F3);    // 3 more fit (= 7, full), the 4th waits in the buffer
        repeat (10) @(negedge clk);                                // the 4th pixel waits - the state must stay the same
        check($sformatf("waiting: level %0d expected 7", fifo_bus.level), fifo_bus.level === 7);
        check("waiting: full is 1", fifo_bus.full === 1);
        check($sformatf("waiting: model %0d expected 8", model_q.size()), model_q.size() == 8);
        pop_check();                                                // one pixel out - the waiting pixel is written
        repeat (2) @(negedge clk);
        check_flags("full, nothing waits in the buffer");           // 7 pixels: full = 1, almost_full = 1
        repeat (7) pop_check();                                     // all pixels in order, including the one that waited
        check_flags("empty again");

//test 5: almost_full - on exactly when level >= threshold (reset value 6), off below it,
//and it follows a new threshold written by the "PC" (fifo_rgf)
        $display("Test 5: almost_full");
        do_reset();
        push_word(32'h0001_0203, 32'h1011_1213, 32'h2021_2223);    // level 4
        check_flags("level 4, almost_full = 0");
        push_word(32'h3031_3233, 32'h4041_4243, 32'h5051_5253);    // level 7, one pixel waits in the buffer
        pop_check();                                                // level 7 (the waiting pixel is written)
        repeat (2) @(negedge clk);
        check_flags("level 7, almost_full = 1");
        pop_check();                                                // level 6 - exactly on the threshold
        check_flags("level 6, almost_full = 1");
        pop_check();                                                // level 5 - below the threshold
        check_flags("level 5, almost_full = 0");
        repeat (5) pop_check();
        check_flags("empty again");

        @(negedge clk) fifo_bus.almost_full_threshold = 4;          // a new threshold
        push_word(32'h6061_6263, 32'h7071_7273, 32'h8081_8283);    // level 4 - now on the threshold
        check_flags("threshold 4, level 4, almost_full = 1");
        pop_check();                                                // level 3
        check_flags("threshold 4, level 3, almost_full = 0");
        repeat (3) pop_check();
        fifo_bus.almost_full_threshold = FIFO_AF_THR_RST;           // back to the reset value
        check_flags("empty again");


//test 6: almost_empty - on exactly when level <= threshold (reset value 2), off above it,
//and it follows a new threshold written by the "PC" (fifo_rgf)
        $display("Test 6: almost_empty");
        do_reset();
        push_word(32'h0001_0203, 32'h1011_1213, 32'h2021_2223);    // level 4
        check_flags("level 4, almost_empty = 0");
        pop_check();                                                // level 3
        check_flags("level 3, almost_empty = 0");
        pop_check();                                                // level 2 - exactly on the threshold
        check_flags("level 2, almost_empty = 1");
        pop_check();                                                // level 1 - below the threshold
        check_flags("level 1, almost_empty = 1");
        pop_check();
        check_flags("empty again");

        @(negedge clk) fifo_bus.almost_empty_threshold = 1;         // a new threshold
        push_word(32'h6061_6263, 32'h7071_7273, 32'h8081_8283);    // level 4
        repeat (2) pop_check();                                     // level 2 - above the new threshold
        check_flags("threshold 1, level 2, almost_empty = 0");
        pop_check();                                                // level 1 - exactly on the new threshold
        check_flags("threshold 1, level 1, almost_empty = 1");
        pop_check();
        fifo_bus.almost_empty_threshold = FIFO_AE_THR_RST;          // back to the reset value
        check_flags("empty again");

        // ... the next tests will go here ...

        $display("\n=== %s (%0d errors) ===", errors ? "TEST FAILED" : "TEST PASSED", errors);
        $finish;
    end



endmodule