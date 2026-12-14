open_checkpoint build/synth/L4_holdfix/post_route.dcp
report_timing -from [all_registers] -to [all_registers] -delay_type min -max_paths 10 -file build/synth/L4_holdfix/hold_internal.rpt
report_timing -from [all_inputs] -delay_type min -max_paths 10 -file build/synth/L4_holdfix/hold_input.rpt
report_timing -to [all_outputs] -delay_type min -max_paths 10 -file build/synth/L4_holdfix/hold_output.rpt
exit
