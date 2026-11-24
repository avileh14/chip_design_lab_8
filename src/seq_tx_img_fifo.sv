`timescale 1ns/1ps

module seq_tx_img_fifo 
    import pkg_sys::*; (

    input clk, rst_n,
    fifo_if.fifo seq_bus,
    fifo_if.fifo_params params_bus
);

logic [FIFO_WIDTH:0][0:COLOR_NUM-2] buffer_reg;            // {R1,G1,B1},{R2,G2,B2},{R3,G3,B3}
logic [$clog2(COLOR_NUM)-1:0] buffer_line;
logic inner_wr_en;
logic [FIFO_WIDTH-1:0] mem [0:FIFO_DEPTH-1];
logic [FIFO_ADDR-1:0] wr_pointer, rd_pointer, rd_pointer_q;


always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        wr_pointer <= '0;
        rd_pointer_q <= '0;
        buffer_reg <= '0;
        buffer_line <= '0;
        inner_wr_en <= '0;
    end
    else begin
        rd_pointer_q <= rd_pointer;
        inner_wr_en <= (seq_bus.wr_en || buffer_line > '0);
        if (seq_bus.wr_en) buffer_reg <= {seq_bus.red_push_px, seq_bus.green_push_px, seq_bus.blue_push_px};
        if (inner_wr_en) begin
        mem [wr_pointer] <= buffer_reg[buffer_line];
            wr_pointer <= wr_pointer + 1;
        end
    end    
end

always_comb begin 
    seq_bus.pop_px = mem [rd_pointer_q];          // instant read from memory
    if (seq_bus.rd_en) begin
       rd_pointer = rd_pointer_q + 1;
    end
    //empty and full indicators generated instantly
    seq_bus.empty = (rd_pointer_q == wr_pointer); 
    seq_bus.full = (rd_pointer == wr_pointer + 1);
    seq_bus.almost_empty = (wr_pointer - rd_pointer_q >= params_bus.almost_empty_threshold);
    seq_bus.almost_full = (rd_pointer_q - wr_pointer >= params_bus.almost_full_threshold);
end
endmodule