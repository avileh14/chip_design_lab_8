`timescale 1ns / 1ps

// this is a testbench for both the sequencer and the message composer

module tb_sequencer;


logic clk, rst_n;


sequencer dut (
    .clk(clk), .rst_n(rst_n)
);

initial begin

end
endmodule