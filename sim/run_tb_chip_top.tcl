# Lab 8 - xsim simulation of tb_chip_top (the whole chip through its pins), figures 10-14 of the report.
# Vivado GUI, project lab_8 open:  Tools -> Run Tcl Script... -> this file
# The run is 421 ms of simulated time (42 million clocks): it takes about two minutes.
# The clock is not in the wave window on purpose, it would make the waveform database very large.
source [file join [file dirname [info script]] lab8_sim_common.tcl]
sim_start tb_chip_top

figure fig10_top_read_command {
    {div "chip pins"}
    {/tb_chip_top/uart_rxd bin}
    {/tb_chip_top/uart_rts bin}
    {/tb_chip_top/uart_txd bin}
    {/tb_chip_top/uart_cts bin}
    {div "RX: byte, parser, request"}
    {/tb_chip_top/dut/rx_ready bin}
    {/tb_chip_top/dut/rx_byte  ascii}
    {/tb_chip_top/dut/u_parser/current_state default}
    {/tb_chip_top/dut/req_ren  bin}
    {/tb_chip_top/dut/req_addr hex}
    {/tb_chip_top/dut/seq_busy bin}
    {div "TX: message, tx_fsm"}
    {/tb_chip_top/dut/tx_valid bin}
    {/tb_chip_top/dut/tx_msg   hex}
    {/tb_chip_top/dut/u_tx_fsm/curr_st  default}
    {/tb_chip_top/dut/u_tx_fsm/byte_idx unsigned}
    {/tb_chip_top/dut/msg_done bin}
    {div "test bench (the PC)"}
    {/tb_chip_top/response_count unsigned}
    {/tb_chip_top/rsp_addr hex}
    {/tb_chip_top/rsp_data hex}
    {/tb_chip_top/n_errors unsigned}
} {
    {M1_command 9745} {M2_response 35765}
} 0 37500

figure fig11_top_write_read_back {
    {div "chip pins"}
    {/tb_chip_top/uart_rxd bin}
    {/tb_chip_top/uart_rts bin}
    {/tb_chip_top/uart_txd bin}
    {div "RX: byte, parser, request"}
    {/tb_chip_top/dut/rx_ready bin}
    {/tb_chip_top/dut/rx_byte  hex}
    {/tb_chip_top/dut/u_parser/current_state default}
    {/tb_chip_top/dut/req_wen   bin}
    {/tb_chip_top/dut/req_ren   bin}
    {/tb_chip_top/dut/req_addr  hex}
    {/tb_chip_top/dut/req_wdata hex}
    {/tb_chip_top/dut/seq_busy  bin}
    {/tb_chip_top/dut/u_fifo_rgf/fifo_cfg_reg hex}
    {div "TX: message, tx_fsm"}
    {/tb_chip_top/dut/tx_valid bin}
    {/tb_chip_top/dut/tx_msg   hex}
    {/tb_chip_top/dut/u_tx_fsm/curr_st default}
    {/tb_chip_top/dut/msg_done bin}
    {div "test bench (the PC)"}
    {/tb_chip_top/response_count unsigned}
    {/tb_chip_top/rsp_addr hex}
    {/tb_chip_top/rsp_data hex}
    {/tb_chip_top/n_errors unsigned}
} {
    {M1_write 454385} {M2_read 464090} {M3_response 490105}
} 428000 492500

figure fig12_top_image_start {
    {div "chip pins"}
    {/tb_chip_top/uart_rxd bin}
    {/tb_chip_top/uart_txd bin}
    {div "image"}
    {/tb_chip_top/dut/req_wen   bin}
    {/tb_chip_top/dut/start_img bin}
    {/tb_chip_top/dut/img_idle  bin}
    {/tb_chip_top/dut/img_row   unsigned}
    {/tb_chip_top/dut/img_col   unsigned}
    {div "ROM to FIFO"}
    {/tb_chip_top/dut/rom_addr unsigned}
    {/tb_chip_top/dut/u_sequencer/pause bin}
    {/tb_chip_top/dut/fifo_bus/wr_en bin}
    {/tb_chip_top/dut/fifo_bus/level unsigned}
    {div "FIFO to TX"}
    {/tb_chip_top/dut/fifo_bus/rd_en bin}
    {/tb_chip_top/dut/tx_valid bin}
    {/tb_chip_top/dut/tx_msg   hex}
    {/tb_chip_top/dut/u_tx_fsm/curr_st default}
    {/tb_chip_top/dut/msg_done bin}
    {div "test bench (the PC)"}
    {/tb_chip_top/pixel_count unsigned}
    {/tb_chip_top/n_errors    unsigned}
} {
    {M1_start 781525} {M2_pixel_1 807595} {M3_pixel_2 833705}
} 756000 836000

figure fig13_top_cts {
    {div "chip pins"}
    {/tb_chip_top/uart_rxd bin}
    {/tb_chip_top/uart_rts bin}
    {/tb_chip_top/uart_txd bin}
    {/tb_chip_top/uart_cts bin}
    {div "TX"}
    {/tb_chip_top/dut/cts_s    bin}
    {/tb_chip_top/dut/u_tx_fsm/curr_st default}
    {/tb_chip_top/dut/tx_valid bin}
    {/tb_chip_top/dut/msg_done bin}
    {div "FIFO"}
    {/tb_chip_top/dut/u_sequencer/pause bin}
    {/tb_chip_top/dut/fifo_bus/level unsigned}
    {/tb_chip_top/dut/fifo_bus/rd_en bin}
    {div "PC request"}
    {/tb_chip_top/dut/req_ren  bin}
    {/tb_chip_top/dut/seq_busy bin}
    {div "test bench (the PC)"}
    {/tb_chip_top/pixel_count    unsigned}
    {/tb_chip_top/response_count unsigned}
    {/tb_chip_top/n_errors       unsigned}
} {
    {M1_cts_1 2556975} {M2_read 2771370} {M3_cts_0 2848165} {M4_response 2900275}
} 2520000 2915000

figure fig14_top_whole_run {
    {div "chip pins"}
    {/tb_chip_top/cpu_resetn bin}
    {/tb_chip_top/uart_rts   bin}
    {/tb_chip_top/uart_cts   bin}
    {div "control"}
    {/tb_chip_top/dut/enable    bin}
    {/tb_chip_top/dut/sw_rst    bin}
    {/tb_chip_top/dut/rst_n     bin}
    {/tb_chip_top/dut/start_img bin}
    {/tb_chip_top/dut/img_idle  bin}
    {/tb_chip_top/dut/img_row   unsigned}
    {div "test bench (the PC)"}
    {/tb_chip_top/n_cmd          unsigned}
    {/tb_chip_top/response_count unsigned}
    {/tb_chip_top/pixel_count    unsigned}
    {/tb_chip_top/n_pix_errors   unsigned}
    {/tb_chip_top/n_errors       unsigned}
} {
    {M1_start 781525} {M2_enable 3030325} {M3_px_16000 419594275} {M4_sw_rst 419619885}
} 0 421100000

sim_run_and_save tb_chip_top
