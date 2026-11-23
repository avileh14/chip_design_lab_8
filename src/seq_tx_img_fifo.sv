`timescale 1ns/1ps

module seq_tx_img_fifo 
    import pkg_sys::*; (
    input clk, rst_n,
    fifo_if.fifo seq_bus,
    fifo_if.fifo_params params_bus
);

logic [FIFO_WIDTH-1:0] mem [FIFO_DEPTH-1:0];
logic [$clog2(FIFO_DEPTH)-1:0] wr_pointer, rd_pointer, rd_pointer_q;


always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        wr_pointer <= '0;
        rd_pointer <= 'd1;
    end
    else begin
        rd_pointer_q <=rd_pointer;
        if (seq_bus.wr_en) begin
            mem [wr_pointer] <= seq_bus.push_px;
            wr_pointer <= wr_pointer + 1;
        end
    end    
end

always_comb begin : read_decoder
    seq_bus.pop_px = mem [rd_pointer_q];
    if (seq_bus.rd_en) begin
       rd_pointer = rd_pointer_q + 1;
    end
end
endmodule