# Lab 8 - xsim simulation of tb_sequencer (sequencer + FIFO + register files), figures 4-6b of the report.
# Vivado GUI, project lab_8 open:  Tools -> Run Tcl Script... -> this file
source [file join [file dirname [info script]] lab8_sim_common.tcl]
sim_start tb_sequencer

figure fig04_seq_image_start {
    {div "clock and reset"}
    {/tb_sequencer/clk   bin}
    {/tb_sequencer/rst_n bin}
    {div "PC request"}
    {/tb_sequencer/req_wen  bin}
    {/tb_sequencer/req_addr hex}
    {/tb_sequencer/seq_busy bin}
    {div "image"}
    {/tb_sequencer/start_img bin}
    {/tb_sequencer/img_idle  bin}
    {/tb_sequencer/img_row   unsigned}
    {/tb_sequencer/img_col   unsigned}
    {div "ROM to FIFO"}
    {/tb_sequencer/rom_addr             unsigned}
    {/tb_sequencer/dut/pushing          bin}
    {/tb_sequencer/dut/pause            bin}
    {/tb_sequencer/fifo_bus/wr_en       bin}
    {/tb_sequencer/fifo_bus/level       unsigned}
    {/tb_sequencer/fifo_bus/almost_full  bin}
    {/tb_sequencer/fifo_bus/almost_empty bin}
    {/tb_sequencer/fifo_bus/full        bin}
    {div "FIFO to TX"}
    {/tb_sequencer/fifo_bus/rd_en bin}
    {/tb_sequencer/tx_valid       bin}
    {/tb_sequencer/tx_msg         hex}
    {/tb_sequencer/msg_done       bin}
} {
    {M1_start 625} {M2_pause 755} {M3_resume 1055} {M4_pause 1155}
} 590 1250

figure fig05_seq_read_mid_image {
    {div "clock"}
    {/tb_sequencer/clk bin}
    {div "PC request"}
    {/tb_sequencer/req_ren  bin}
    {/tb_sequencer/req_addr hex}
    {/tb_sequencer/seq_busy bin}
    {/tb_sequencer/dut/rsp_pending bin}
    {div "image"}
    {/tb_sequencer/img_col unsigned}
    {div "ROM to FIFO"}
    {/tb_sequencer/dut/pause      bin}
    {/tb_sequencer/fifo_bus/wr_en bin}
    {/tb_sequencer/fifo_bus/level unsigned}
    {div "FIFO to TX"}
    {/tb_sequencer/fifo_bus/rd_en bin}
    {/tb_sequencer/dut/tx_busy    bin}
    {/tb_sequencer/tx_valid       bin}
    {/tb_sequencer/tx_msg         hex}
    {/tb_sequencer/msg_done       bin}
    {div "test bench"}
    {/tb_sequencer/response_count unsigned}
    {/tb_sequencer/pixel_count    unsigned}
} {
    {M1_rd_004 2622650} {M2_rd_010 2622720} {M3_rd_000 2622800}
} 2622600 2622880

figure fig06_seq_image_end {
    {div "clock and reset"}
    {/tb_sequencer/clk   bin}
    {/tb_sequencer/rst_n bin}
    {div "PC request"}
    {/tb_sequencer/req_wen  bin}
    {/tb_sequencer/req_addr hex}
    {div "image"}
    {/tb_sequencer/start_img    bin}
    {/tb_sequencer/img_idle     bin}
    {/tb_sequencer/img_complete bin}
    {/tb_sequencer/img_row      unsigned}
    {/tb_sequencer/img_col      unsigned}
    {div "ROM to FIFO"}
    {/tb_sequencer/rom_addr       unsigned}
    {/tb_sequencer/dut/pushing    bin}
    {/tb_sequencer/fifo_bus/wr_en bin}
    {/tb_sequencer/fifo_bus/level unsigned}
    {/tb_sequencer/fifo_bus/empty bin}
    {div "FIFO to TX"}
    {/tb_sequencer/fifo_bus/rd_en bin}
    {/tb_sequencer/tx_valid       bin}
    {/tb_sequencer/tx_msg         hex}
    {/tb_sequencer/msg_done       bin}
    {div "test bench"}
    {/tb_sequencer/pixel_count unsigned}
} {
    {M1_last_px 2622085} {M2_complete 2622105} {M3_start 2622145} {M4_first_px 2622205}
} 2621950 2622270

figure fig06b_seq_flow_control {
    {div "clock"}
    {/tb_sequencer/clk bin}
    {div "image"}
    {/tb_sequencer/start_img bin}
    {/tb_sequencer/img_col   unsigned}
    {div "ROM to FIFO"}
    {/tb_sequencer/rom_addr              unsigned}
    {/tb_sequencer/dut/pushing           bin}
    {/tb_sequencer/dut/pause             bin}
    {/tb_sequencer/fifo_bus/wr_en        bin}
    {/tb_sequencer/fifo_bus/level        unsigned}
    {/tb_sequencer/fifo_bus/almost_full  bin}
    {/tb_sequencer/fifo_bus/almost_empty bin}
    {/tb_sequencer/fifo_bus/full         bin}
    {/tb_sequencer/fifo_bus/empty        bin}
    {div "FIFO to TX (slow: 50 clocks per message)"}
    {/tb_sequencer/fifo_bus/rd_en bin}
    {/tb_sequencer/tx_valid       bin}
    {/tb_sequencer/msg_done       bin}
    {div "test bench"}
    {/tb_sequencer/pause_events  unsigned}
    {/tb_sequencer/resume_events unsigned}
} {
    {M1_start 5243825} {M2_pause 5243945} {M3_resume 5246545} {M4_full 5246605} {M5_resume 5250785}
} 5243700 5251300

sim_run_and_save tb_sequencer

# values at the end of the run, for the log
foreach s {response_count pixel_count pause_events resume_events sim_cycles} {
    catch {note "end of run: $s = [get_value -radix unsigned /tb_sequencer/$s]"}
}
