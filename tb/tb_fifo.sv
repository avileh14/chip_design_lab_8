`timescale 1ns / 1ps

//tb_fifo - self-checking testbench for seq_tx_img_fifo (the sequencer TX image FIFO)
//The testbench plays the sequencer (push 3 ROM words with wr_en, pop pixels with rd_en)
//and fifo_rgf (the almost_full / almost_empty thresholds).
//Reference model: a list of pixels - every pushed word adds its 4 pixels {Rk,Gk,Bk} (k = 0..3),
//every pop is compared with the oldest pixel in the list (the FIFO is show-ahead).
//The list is a fixed array with read / write counters and not a queue, so the TB can dump waves in TraceSim (SPV).
//FIFO_DEPTH = 8, the FIFO holds 8 pixels (4-bit pointers: 3 address bits + a wrap bit), thresholds after reset 6 / 2.
//Tests:
//   1  reset (after power-up and in the middle)       6  almost_empty (threshold 2 and 1)
//   2  write while full - overflow, word dropped        7  normal traffic, random data
//   3  read while empty - underflow, pointer kept      8  write and read in the same clock
//   4  burst stopped by full, resumes after a read     9  pointer wrap 7 -> 0
//   5  almost_full (threshold 6 and 4)                10  wr_en while full with a pixel waiting in the buffer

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

//reference model: the pixels that should be in the FIFO, oldest first.
//a fixed array used as a circular list: model_wr counts pushed pixels, model_rd counts popped pixels,
//the number of pixels in the model is model_wr - model_rd (the TB never has more than 9 pixels in it)
    localparam int MODEL_DEPTH = 16;
    logic [FIFO_WIDTH-1:0] model_mem [0:MODEL_DEPTH-1];
    int model_wr = 0, model_rd = 0;

    function automatic int model_size();
        return model_wr - model_rd;
    endfunction

    function automatic void model_push(input logic [FIFO_WIDTH-1:0] px);
        if (model_size() == MODEL_DEPTH) begin
            $display("  FAIL  model full - MODEL_DEPTH is too small");
            errors++;
        end
        model_mem[model_wr % MODEL_DEPTH] = px;
        model_wr++;
    endfunction

    function automatic logic [FIFO_WIDTH-1:0] model_pop();
        logic [FIFO_WIDTH-1:0] px;
        px = model_mem[model_rd % MODEL_DEPTH];
        model_rd++;
        return px;
    endfunction

    function automatic void model_clear();
        model_rd = model_wr;
    endfunction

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
        #1_000_000;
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
                model_push({r[PUSH_WIDTH-1 - k*BYTE -: BYTE],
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
            expected_px = model_pop();  // the next pixel the FIFO should give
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
        n = model_size();
        check($sformatf("%s: level %0d expected %0d", where, fifo_bus.level, n), fifo_bus.level === n);
        check($sformatf("%s: empty %0d expected %0d", where, fifo_bus.empty, n == 0), fifo_bus.empty === (n == 0));
        check($sformatf("%s: full %0d expected %0d", where, fifo_bus.full, n == FIFO_DEPTH), fifo_bus.full === (n === FIFO_DEPTH));
        check($sformatf("%s: almost_empty %0d expected %0d", where, fifo_bus.almost_empty, n <= fifo_bus.almost_empty_threshold),
            fifo_bus.almost_empty === (n <= fifo_bus.almost_empty_threshold));
        check($sformatf("%s: almost_full %0d expected %0d", where, fifo_bus.almost_full, n >= fifo_bus.almost_full_threshold),
            fifo_bus.almost_full === (n >= fifo_bus.almost_full_threshold));    
    endtask

//push one word and pop one pixel in the same clock (wr_en and rd_en together), then 3 clocks as in push_word.
//read: only if the FIFO is not empty (else underflow).
//write: only if the FIFO is not full - full does not look at a read in the same clock,
//so a write to a full FIFO is dropped (overflow) even when a pixel is read in that clock
    task automatic push_and_pop(input logic [PUSH_WIDTH-1:0] r, g, b);
        logic [FIFO_WIDTH-1:0] expected_px;
        logic accepted;
        @(negedge clk);
        accepted = !fifo_bus.full;                                  // a read in the same clock does not make room for this write
        if (!fifo_bus.empty) begin
            expected_px = model_pop();
            check($sformatf("push+pop: got %h expected %h", fifo_bus.pop_px, expected_px),
                  fifo_bus.pop_px === expected_px);
        end
        fifo_bus.red_push_px   = r;
        fifo_bus.green_push_px = g;
        fifo_bus.blue_push_px  = b;
        fifo_bus.wr_en         = 1;
        fifo_bus.rd_en         = 1;
        if (accepted)
            for (int k = 0; k < PUSH_BYTES_NUM; k++)
                model_push({r[PUSH_WIDTH-1 - k*BYTE -: BYTE],
                                   g[PUSH_WIDTH-1 - k*BYTE -: BYTE],
                                   b[PUSH_WIDTH-1 - k*BYTE -: BYTE]});
        @(negedge clk);
        fifo_bus.wr_en = 0;
        fifo_bus.rd_en = 0;
        repeat (PUSH_BYTES_NUM-1) @(negedge clk);                   // wait for pixels 1..3
    endtask

    //reset in the middle of a test: inputs back to idle (and thresholds to their reset values),
    //the model is emptied because the FIFO is empty after reset, rst_n is low for 3 clocks
    task automatic do_reset();
        @(negedge clk);
        rst_n = 0;
        init_inputs();
        model_clear();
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
        push_word(32'hD0D1_D2D3, 32'hE0E1_E2E3, 32'hF0F1_F2F3);    // 4 more: 8 pixels, full
        check_flags("full");                                        // 8 pixels: full = 1, almost_full = 1
        begin
            int ov_before;
            ov_before = overflow_cnt;
            push_word(32'h1111_1111, 32'h2222_2222, 32'h3333_3333); // FIFO full: this word must be dropped
            check($sformatf("overflow pulses: %0d expected 1", overflow_cnt - ov_before), overflow_cnt - ov_before == 1);
        end
        check_flags("after the dropped word");                      // still 8, nothing changed
        repeat (8) pop_check();                                     // the 8 pixels come out in order, not the dropped word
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
        push_word(32'hD0D1_D2D3, 32'hE0E1_E2E3, 32'hF0F1_F2F3);    // 8 pixels, full
        repeat (3) pop_check();                                     // level 5
        push_word(32'h0405_0607, 32'h1415_1617, 32'h2425_2627);    // 3 fit (= 8, full), the 4th waits in the buffer
        repeat (10) @(negedge clk);                                 // the 4th pixel waits - the state must stay the same
        check($sformatf("waiting: level %0d expected 8", fifo_bus.level), fifo_bus.level === 8);
        check("waiting: full is 1", fifo_bus.full === 1);
        check($sformatf("waiting: model %0d expected 9", model_size()), model_size() == 9);
        pop_check();                                                // one pixel out - the waiting pixel is written
        repeat (2) @(negedge clk);
        check_flags("full, nothing waits in the buffer");           // 8 pixels: full = 1, almost_full = 1
        repeat (8) pop_check();                                     // all pixels in order, including the one that waited
        check_flags("empty again");

//test 5: almost_full - on exactly when level >= threshold (reset value 6), off below it,
//and it follows a new threshold written by the "PC" (fifo_rgf)
        $display("Test 5: almost_full");
        do_reset();
        push_word(32'h0001_0203, 32'h1011_1213, 32'h2021_2223);    // level 4
        check_flags("level 4, almost_full = 0");
        push_word(32'h3031_3233, 32'h4041_4243, 32'h5051_5253);    // level 8, full
        check_flags("level 8, almost_full = 1");
        pop_check();                                                // level 7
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

//test 7: normal traffic - random words, pushes and pops mixed in a random order (like the sequencer
//and the TX), every pixel is checked against the model. push only when at most 3 pixels are inside,
//so a word always fits completely (no overflow on purpose here). the pointers wrap many times
        $display("Test 7: normal traffic, random data");
        do_reset();
        for (int i = 0; i < 300; i++) begin
            if (model_size() <= 3 && (model_size() == 0 || $urandom_range(0, 1)))
                push_word($urandom, $urandom, $urandom);
            else
                pop_check();
        end
        check_flags("after the random traffic");
        while (model_size() > 0) pop_check();
        check_flags("empty again");
        check($sformatf("no overflow / underflow in normal traffic (%0d / %0d)", overflow_cnt, underflow_cnt),
              overflow_cnt == 1 && underflow_cnt == 1);          // the only pulses so far are from tests 2 and 3

//test 8: write and read in the same clock - no priority, both happen (if the FIFO is not full / not empty)
        $display("Test 8: write and read in the same clock");
//8a: normal level - one pixel out, one word in
        do_reset();
        push_word(32'h0102_0304, 32'h1112_1314, 32'h2122_2324);    // level 4
        push_and_pop(32'h3132_3334, 32'h4142_4344, 32'h5152_5354); // -1 +4
        check_flags("8a: level 4 - 1 + 4 = 7");
        while (model_size() > 0) pop_check();
        check_flags("8a: empty again");
//8b: full - full does not look at the read in the same clock: the pixel is read, the word is dropped (overflow)
        push_word(32'h6162_6364, 32'h7172_7374, 32'h8182_8384);
        push_word(32'h9192_9394, 32'hA1A2_A3A4, 32'hB1B2_B3B4);    // 8 pixels, full
        begin
            int ov_before;
            ov_before = overflow_cnt;
            push_and_pop(32'hC1C2_C3C4, 32'hD1D2_D3D4, 32'hE1E2_E3E4); // full: one pixel out, the word is dropped
            check($sformatf("8b: full + write + read: overflow pulses %0d expected 1", overflow_cnt - ov_before),
                  overflow_cnt - ov_before == 1);
        end
        check_flags("8b: level 7, the word was dropped");
        while (model_size() > 0) pop_check();                     // the 7 pixels in order
        check_flags("8b: empty again");
//8c: empty - the read is blocked (underflow), the write is accepted
        begin
            int uf_before;
            uf_before = underflow_cnt;
            push_and_pop(32'h9192_9394, 32'hA1A2_A3A4, 32'hB1B2_B3B4);
            check($sformatf("8c: empty + write + read: underflow pulses %0d expected 1", underflow_cnt - uf_before),
                  underflow_cnt - uf_before == 1);
        end
        check_flags("8c: level 4, the read did not take the new pixel");
        repeat (4) pop_check();
        check_flags("8c: empty again");

//test 9: pointer wrap 7 -> 0 - write pointer behind the read pointer as a number, level is still right
        $display("Test 9: pointer wrap");
        do_reset();
        push_word(32'h0A0B_0C0D, 32'h1A1B_1C1D, 32'h2A2B_2C2D);    // wr = 4
        repeat (4) pop_check();                                     // rd = 4
        repeat (3) @(negedge clk);
        push_word(32'h3A3B_3C3D, 32'h4A4B_4C4D, 32'h5A5B_5C5D);    // wr = 8: address 0, wrap bit 1
        check($sformatf("9: write pointer wrapped (wr address %0d < rd address %0d, wrap bits %b / %b)",
                        dut.wr_pointer[FIFO_ADDR-1:0], dut.rd_pointer_q[FIFO_ADDR-1:0],
                        dut.wr_pointer[FIFO_ADDR], dut.rd_pointer_q[FIFO_ADDR]),
              dut.wr_pointer[FIFO_ADDR-1:0] < dut.rd_pointer_q[FIFO_ADDR-1:0] &&
              dut.wr_pointer[FIFO_ADDR] != dut.rd_pointer_q[FIFO_ADDR]);
        check_flags("9: level 4 after the wrap");
        repeat (3) pop_check();                                     // rd = 7
        push_word(32'h6A6B_6C6D, 32'h7A7B_7C7D, 32'h8A8B_8C8D);    // wr address 4, level 1 + 4 = 5
        check_flags("9: level 5, wr address 4 / rd address 7");
        repeat (5) pop_check();                                     // rd address 7 -> 0 -> 4
        check_flags("9: empty again");

//test 10: wr_en while the FIFO is full AND a pixel still waits in the buffer.
//the word is dropped and overflow pulses. NOTE (not an error): buffer_reg_q is loaded on every wr_en,
//so the pixel that waits in the buffer is replaced by a pixel of the dropped word.
//the sequencer never pushes while full (push_ok includes !full), so this cannot happen in the system -
//the test documents the behavior (decision of the FIFO owner) and prints a NOTE instead of a FAIL
        $display("Test 10: wr_en while full with a pixel waiting in the buffer");
        do_reset();
        push_word(32'hA0A1_A2A3, 32'hB0B1_B2B3, 32'hC0C1_C2C3);    // word A: 4 pixels
        push_word(32'hD0D1_D2D3, 32'hE0E1_E2E3, 32'hF0F1_F2F3);    // word B: 8 pixels, full
        repeat (3) pop_check();                                     // level 5
        push_word(32'h0405_0607, 32'h1415_1617, 32'h2425_2627);    // word C: 3 pixels in (full), pixel C3 waits
        check("full with a pixel waiting", fifo_bus.full === 1 && model_size() == 9);
        begin
            int ov_before;
            ov_before = overflow_cnt;
            push_word(32'h1111_1111, 32'h2222_2222, 32'h3333_3333); // word D while full: must be dropped completely
            check($sformatf("overflow pulses: %0d expected 1", overflow_cnt - ov_before), overflow_cnt - ov_before == 1);
        end
        repeat (8) pop_check();                                     // A3, B0..B3, C0..C2
        begin                                                       // the 9th pixel: C3, or a pixel of the dropped word D
            logic [FIFO_WIDTH-1:0] c3;
            @(negedge clk);
            c3 = model_pop();
            if (fifo_bus.pop_px === c3)
                $display("  NOTE  the waiting pixel was kept (%h)", c3);
            else
                $display("  NOTE  known behavior: the waiting pixel %h was replaced by %h of the dropped word", c3, fifo_bus.pop_px);
            fifo_bus.rd_en = 1;
            @(negedge clk);
            fifo_bus.rd_en = 0;
        end
        check_flags("empty again");

        $display("\n=== %s (%0d errors) ===", errors ? "TEST FAILED" : "TEST PASSED", errors);
        $finish;
    end



endmodule