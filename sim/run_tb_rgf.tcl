# Lab 8 - xsim simulation of tb_rgf (addr_xbar + the four register files), figures 7-9 of the report.
# Vivado GUI, project lab_8 open:  Tools -> Run Tcl Script... -> this file
source [file join [file dirname [info script]] lab8_sim_common.tcl]
sim_start tb_rgf

set R {
    {div "clock and reset"}
    {/tb_rgf/clk   bin}
    {/tb_rgf/rst_n bin}
    {div "register bus"}
    {/tb_rgf/wen   bin}
    {/tb_rgf/ren   bin}
    {/tb_rgf/addr  hex}
    {/tb_rgf/wdata hex}
    {/tb_rgf/rdata hex}
    {div "address decoder"}
    {/tb_rgf/u_addr_xbar/slave_sel bin}
    {/tb_rgf/invalid_addr_evt bin}
    {/tb_rgf/ro_wr_evt        bin}
    {/tb_rgf/u_sys_rgf/sys_status_reg hex}
}
set RT {
    {div "test bench"}
    {/tb_rgf/n_checked unsigned}
    {/tb_rgf/n_errors  unsigned}
}
set RI [concat $R {
    {div "image register file"}
    {/tb_rgf/img_idle     bin}
    {/tb_rgf/img_complete bin}
    {/tb_rgf/u_img_rgf/complete_q bin}
    {/tb_rgf/u_img_rgf/start_ok   bin}
    {/tb_rgf/start_img    bin}
} $RT]

figure fig07_rgf_reset_values [concat $R $RT] {
    {M1_reset 20} {M2_first_rd 25} {M3_version 245}
} 0 262

figure fig08_rgf_illegal_access [concat $R $RT] {
    {M1_rd_014 1085} {M2_status_1 1105} {M3_cleared 1405} {M4_wr_030 1425} {M5_status_3 1465}
} 1070 1482

figure fig09_rgf_sticky_start $RI {
    {M1_complete 1920} {M2_rd_clear 1935} {M3_complete 2100} {M4_blocked 2115} {M5_rd_clear 2135} {M6_start 2155}
} 1895 2185

sim_run_and_save tb_rgf
