`timescale 1ns/1ps

interface fifo_if
    import pkg_sys::*;
();

logic [PUSH_WIDTH-1:0] red_push_px, green_push_px, blue_push_px;
logic [FIFO_WIDTH-1:0] pop_px;
logic wr_en, rd_en;
logic [$clog2(FIFO_DEPTH)-1:0] level;
logic almost_full, full, almost_empty, empty, overflow, underflow;
logic [$clog2(FIFO_DEPTH)-1:0] almost_full_threshold, almost_empty_threshold; 
logic cfg;                                                                      // needs an update depending on the size of the rgf

modport fifo (
    input wr_en, rd_en, red_push_px, green_push_px, blue_push_px,
    output pop_px, almost_full, full, almost_empty, empty, overflow, underflow
);

modport sequencer (
    output wr_en, rd_en, red_push_px, green_push_px, blue_push_px,
    input pop_px, almost_full, full, almost_empty, empty, overflow, underflow
);

modport fifo_params (
    input almost_full_threshold, almost_empty_threshold,
    output level, full, empty, almost_full, almost_empty, overflow, underflow
);

modport fifo_rgf (
    output almost_full_threshold, almost_empty_threshold,
    input level, full, empty, almost_full, almost_empty, overflow, underflow
);

endinterface