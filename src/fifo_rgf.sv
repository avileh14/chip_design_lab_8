`timescale 1ns/1ps
//FIFO RGF - sequencer TX image FIFO register file
//0x000C FIFO_CFG    (RW)       : [FIFO_THR_W-1:0] almost_full_thr  [16+FIFO_THR_W-1:16] almost_empty_thr
//0x0010 FIFO_STATUS (RO + R0C) : [FIFO_LVL_W-1:0] level  [16] full  [17] empty  [18] almost_full
//                                [19] almost_empty (RO)  [20] overflow  [21] underflow (sticky, cleared on read)

module fifo_rgf 
    import pkg_rgf::*;
(
    input logic clk,
    input logic rst_n,
    input logic [FIFO_LVL_W-1:0] fifo_level,    
    input logic fifo_full,                      
    input logic fifo_empty,                     
    input logic fifo_almost_full,               
    input logic fifo_almost_empty,              
    input logic fifo_overflow,                  
    input logic fifo_underflow,                 
    
    fifo_if.fifo_rgf fifo_bus,
    rgf_bus_if.rw_r0c_slave bus             //interface with addr_xbar
);    

    fifo_cfg_reg_t fifo_cfg_reg;            //FIFO_CFG as the PC reads it
    fifo_cfg_reg_t fifo_cfg_wdata;          //bus.wdata split into the FIFO_CFG fields
    fifo_status_reg_t fifo_status_reg;      //FIFO_STATUS as the PC reads it
    logic [FIFO_THR_W-1:0] almost_full_thr_q;
    logic [FIFO_THR_W-1:0] almost_empty_thr_q;
    logic overflow_q, underflow_q;           
    logic fifo_cfg_sel, fifo_status_sel;
    logic status_rd;

    assign fifo_bus.almost_full_threshold  = almost_full_thr_q;
    assign fifo_bus.almost_empty_threshold = almost_empty_thr_q;

//address decoder
    always_comb begin: reg_addr_dec
        fifo_cfg_sel = '0;
        fifo_status_sel = '0;
        unique case (bus.addr)
            FIFO_CFG: fifo_cfg_sel = '1;
            FIFO_STATUS: fifo_status_sel = '1;
            default: ;
        endcase    
    end

    assign status_rd = bus.rd_en && fifo_status_sel;

//register values as the PC reads them (rsvd bits read 0) 
    assign fifo_cfg_reg = '{rsvd1: '0, almost_empty_thr: almost_empty_thr_q,
                            rsvd0: '0, almost_full_thr:  almost_full_thr_q};

    assign fifo_status_reg = '{rsvd1: '0, underflow_q: underflow_q, overflow_q: overflow_q,
                               almost_empty: fifo_almost_empty, almost_full: fifo_almost_full,
                               empty: fifo_empty, full: fifo_full,
                               rsvd0: '0, level: fifo_level};

    assign fifo_cfg_wdata = fifo_cfg_reg_t'(bus.wdata);

//read mux
    always_comb begin: reg_read
        bus.rdata = '0;
        if(!bus.wr_en) begin
            unique case (1'b1)
                fifo_cfg_sel: bus.rdata = fifo_cfg_reg;
                fifo_status_sel: bus.rdata = fifo_status_reg;
                default: ;
            endcase
        end
    end

//FIFO_CFG
    always_ff @(posedge clk or negedge rst_n) begin: fifo_cfg_wr
        if(!rst_n) begin
            almost_full_thr_q <= FIFO_AF_THR_RST;
            almost_empty_thr_q <= FIFO_AE_THR_RST;
        end
        else if(bus.wr_en && fifo_cfg_sel) begin
            almost_full_thr_q <= fifo_cfg_wdata.almost_full_thr;
            almost_empty_thr_q <= fifo_cfg_wdata.almost_empty_thr;
        end
    end

//FIFO_STATUS
    always_ff @(posedge clk or negedge rst_n) begin: fifo_status_wr 
        if(!rst_n) begin
            overflow_q  <= 1'b0;
            underflow_q <= 1'b0;
        end
        else begin
            overflow_q  <= (overflow_q  && !status_rd) || fifo_overflow;
            underflow_q <= (underflow_q && !status_rd) || fifo_underflow;
        end    
    end

endmodule





