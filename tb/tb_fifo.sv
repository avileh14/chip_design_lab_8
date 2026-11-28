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
        @(negedge clk);
        if (!fifo_bus.empty) begin
            // 1. take the expected pixel from the head of the model
            logic [FIFO_WIDTH-1:0] expected_px = model_q.pop_front();
            // 2. compare it with fifo_bus.pop_px (use check)
            check("pop pixel", expected_px == fifo_bus.pop_px);
        end
        fifo_bus.rd_en = 1;
        @(negedge clk);
        fifo_bus.rd_en = 0;
    endtask

//main test sequence
    initial begin
        init_inputs();                  // idle inputs before reset is released
        #20 rst_n = 1;                  // release reset

        // ... the tests will go here ...

        $display("\n=== %s (%0d errors) ===", errors ? "TEST FAILED" : "TEST PASSED", errors);
        $finish;
    end

endmodule