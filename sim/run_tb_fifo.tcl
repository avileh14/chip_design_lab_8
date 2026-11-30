# Lab 8 - xsim simulation of tb_fifo (the FIFO alone), figures 1-3 of the report.
# Vivado GUI, project lab_8 open:  Tools -> Run Tcl Script... -> this file
source [file join [file dirname [info script]] lab8_sim_common.tcl]
sim_start tb_fifo

set F {
    {div "clock and reset"}
    {/tb_fifo/clk   bin}
    {/tb_fifo/rst_n bin}
    {div "write (4 pixels)"}
    {/tb_fifo/fifo_bus/wr_en         bin}
    {/tb_fifo/fifo_bus/red_push_px   hex}
    {/tb_fifo/fifo_bus/green_push_px hex}
    {/tb_fifo/fifo_bus/blue_push_px  hex}
    {/tb_fifo/dut/inner_wr_en        bin}
    {/tb_fifo/dut/wr_pointer         unsigned}
    {div "read (1 pixel)"}
    {/tb_fifo/fifo_bus/rd_en  bin}
    {/tb_fifo/dut/rd_pointer  unsigned}
    {/tb_fifo/fifo_bus/pop_px hex}
    {div "level and flags"}
    {/tb_fifo/fifo_bus/level        unsigned}
    {/tb_fifo/fifo_bus/empty        bin}
    {/tb_fifo/fifo_bus/almost_empty bin}
    {/tb_fifo/fifo_bus/almost_full  bin}
    {/tb_fifo/fifo_bus/full         bin}
}
set FE [concat $F {
    {div "error pulses"}
    {/tb_fifo/fifo_bus/overflow  bin}
    {/tb_fifo/fifo_bus/underflow bin}
}]
set FT [concat $F {
    {div "thresholds"}
    {/tb_fifo/fifo_bus/almost_full_threshold  unsigned}
    {/tb_fifo/fifo_bus/almost_empty_threshold unsigned}
}]

figure fig01_fifo_push_pop $F {
    {M1_push 560} {M2_4_in 595} {M3_pop 610} {M4_empty 675}
} 545 695

figure fig02_fifo_full_empty $FE {
    {M1_full 255} {M2_overflow 270} {M3_pop 325} {M4_empty 465} {M5_underflow 540}
} 155 560

figure fig03_fifo_thresholds $FT {
    {M1_af 1345} {M2_thr4 1540} {M3_af 1585} {M4_thr1 1850} {M5_ae 1955}
} 1265 1995

sim_run_and_save tb_fifo
