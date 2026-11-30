# Lab 8 - common procedures for the xsim simulation scripts.
# Used by run_tb_fifo.tcl, run_tb_sequencer.tcl, run_tb_rgf.tcl, run_tb_chip_top.tcl.
# Run from the Vivado GUI with the project lab_8 open:  Tools -> Run Tcl Script...
#
# Every figure of the report is one wave configuration (one tab in the wave window),
# saved as sim/wcfg/<figure>.wcfg with its signals, dividers, markers and zoom.

set SIM_DIR  [file normalize [file dirname [info script]]]
set WCFG_DIR [file join $SIM_DIR wcfg]
set LOG_DIR  [file join $SIM_DIR logs]
file mkdir $WCFG_DIR
file mkdir $LOG_DIR

# figures defined for the current test bench: list of {name signals markers t0 t1}
set FIGS {}

# define one figure
#   name    : figure / wave configuration name
#   signals : list of items, each item is
#               {div <text>}                       a divider line
#               {<path> <radix>}   a signal, radix = bin / hex / unsigned / ascii / default (enum names)
#   markers : list of {<marker name> <time in ns>}
#   t0, t1  : the time window of the figure, ns
proc figure {name signals markers t0 t1} {
    global FIGS
    lappend FIGS [list $name $signals $markers $t0 $t1]
}

# start the simulation of test bench <tb> at time 0, nothing is run yet
proc sim_start {tb} {
    global FIGS
    set FIGS {}
    catch {close_sim -force -quiet}
    set_property top     $tb             [get_filesets sim_1]
    set_property top_lib xil_defaultlib  [get_filesets sim_1]
    set_property -name {xsim.simulate.runtime}         -value {0ns}   -objects [get_filesets sim_1]
    set_property -name {xsim.simulate.log_all_signals} -value {false} -objects [get_filesets sim_1]
    update_compile_order -fileset sim_1
    launch_simulation
    # the default wave window (all the signals of the top level) is not needed
    catch {close_wave_config -force [current_wave_config]}
}

# build the wave configurations of all the figures (before the run, so that only these signals are logged)
proc build_figures {} {
    global FIGS
    foreach f $FIGS {
        lassign $f name signals markers t0 t1
        create_wave_config $name
        foreach s $signals {
            if {[lindex $s 0] eq "div"} {
                add_wave_divider [lindex $s 1]
                continue
            }
            set path  [lindex $s 0]
            set radix [lindex $s 1]
            if {[catch {
                if {$radix eq "default"} {
                    add_wave $path
                } else {
                    add_wave -radix $radix $path
                }
            } msg]} {
                note "WARNING: $name: cannot add $path ($msg)"
            }
        }
        foreach m $markers {
            add_wave_marker -name [lindex $m 0] [lindex $m 1] ns
        }
    }
}

# 1234567 -> 1,234,567
proc commify {n} {
    while {[regsub {^([0-9]+)([0-9]{3})} $n {\1,\2} n]} {}
    return $n
}

# write the zoom window into a saved .wcfg file (there is no Tcl command for the zoom)
# the times are written in the same unit that Vivado used in the file
proc patch_zoom {file t0 t1} {
    set fh [open $file r];  set txt [read $fh];  close $fh
    if {![regexp {<ZoomStartTime time="([^"]*)"} $txt -> orig0]} { return "no zoom field" }
    regexp {<ZoomEndTime time="([^"]*)"} $txt -> orig1
    if {[regexp {^[0-9]+fs$} $orig0]} {
        set a "[expr {wide($t0 * 1000000)}]fs"
        set b "[expr {wide($t1 * 1000000)}]fs"
    } elseif {[regexp {^[0-9]+ps$} $orig0]} {
        set a "[expr {wide($t0 * 1000)}]ps"
        set b "[expr {wide($t1 * 1000)}]ps"
    } elseif {[regexp {^[0-9]+$} $orig0]} {
        set a [expr {wide($t0 * 1000)}]
        set b [expr {wide($t1 * 1000)}]
    } else {
        # Vivado 2026.1 writes "11,589,994 ps"
        set a "[commify [expr {wide($t0 * 1000)}]] ps"
        set b "[commify [expr {wide($t1 * 1000)}]] ps"
    }
    regsub {(<ZoomStartTime time=")[^"]*(")} $txt "\\1${a}\\2" txt
    regsub {(<ZoomEndTime time=")[^"]*(")}   $txt "\\1${b}\\2" txt
    regsub {(<Cursor1Time time=")[^"]*(")}   $txt "\\1${a}\\2" txt
    set fh [open $file w];  puts -nonewline $fh $txt;  close $fh
    return "was $orig0 .. $orig1, now $a .. $b"
}

# save every figure to sim/wcfg/<name>.wcfg, set its zoom and open it again
# (save_wave_config renames the wave configuration to the file name, so it is closed as the current one)
proc save_figures {} {
    global FIGS WCFG_DIR
    foreach f $FIGS {
        lassign $f name signals markers t0 t1
        set file [file join $WCFG_DIR $name.wcfg]
        if {[catch {
            current_wave_config $name
            save_wave_config $file
            # the saved zoom is honoured for the default layout; the figures of the report are captured with the
            # wave window maximized, which shows 1/0.6 of the saved span, so 0.6 of the span is saved
            set n [patch_zoom $file $t0 [expr {$t0 + 0.6 * ($t1 - $t0)}]]
            close_wave_config -force [current_wave_config]
            open_wave_config $file
            note "$name: saved, zoom $n"
        } msg]} {
            note "WARNING: $name: $msg"
        }
    }
}

# message to the Tcl console and to sim/logs/script.log
proc note {txt} {
    global LOG_DIR
    puts "LAB8: $txt"
    set fh [open [file join $LOG_DIR script.log] a]
    puts $fh "[clock format [clock seconds] -format %H:%M:%S]  $txt"
    close $fh
}

# run to $finish, save the figures and copy the simulator log to sim/logs
proc sim_run_and_save {tb} {
    global LOG_DIR
    build_figures
    note "running $tb ..."
    run all
    note "$tb finished at [current_time]"
    save_figures
    set log [file join [get_property DIRECTORY [current_project]] \
             [current_project].sim sim_1 behav xsim simulate.log]
    if {[file exists $log]} {
        file copy -force $log [file join $LOG_DIR ${tb}_xsim.log]
        note "log copied to sim/logs/${tb}_xsim.log"
    } else {
        note "WARNING: $log not found"
    }
    note "$tb done"
}
