.PHONY: all sim test lint synth clean

all: sim

sim:
	mkdir -p verification/test_vectors
	python3 python/generate_vectors.py
	iverilog -g2012 -o sim.vvp rtl/pe/*.sv rtl/array/*.sv rtl/memory/*.sv rtl/control/*.sv rtl/axi/*.sv rtl/top/*.sv tb/accelerator_tb.sv
	vvp sim.vvp
	python3 python/compare_results.py

test:
	iverilog -g2012 -o pe_tb.vvp rtl/pe/*.sv tb/pe_tb.sv && vvp pe_tb.vvp && rm -f pe_tb.vvp
	iverilog -g2012 -o systolic_array_2x2_tb.vvp rtl/pe/*.sv rtl/array/systolic_array_2x2.sv tb/systolic_array_2x2_tb.sv && vvp systolic_array_2x2_tb.vvp && rm -f systolic_array_2x2_tb.vvp
	iverilog -g2012 -o systolic_array_tb.vvp rtl/pe/*.sv rtl/array/systolic_array.sv tb/systolic_array_tb.sv && vvp systolic_array_tb.vvp && rm -f systolic_array_tb.vvp
	iverilog -g2012 -o ping_pong_tb.vvp rtl/memory/*.sv tb/ping_pong_tb.sv && vvp ping_pong_tb.vvp && rm -f ping_pong_tb.vvp
	iverilog -g2012 -o axi_stream_tb.vvp rtl/axi/*.sv tb/axi_stream_tb.sv && vvp axi_stream_tb.vvp && rm -f axi_stream_tb.vvp
	iverilog -g2012 -o array_feeder_tb.vvp rtl/control/array_feeder.sv tb/array_feeder_tb.sv && vvp array_feeder_tb.vvp && rm -f array_feeder_tb.vvp

synth:
	yosys -c synth/synth.tcl

lint:
	verilator --lint-only --top-module systolic_accelerator_top -Wall rtl/pe/*.sv rtl/array/*.sv rtl/memory/*.sv rtl/control/*.sv rtl/axi/*.sv rtl/top/*.sv

clean:
	rm -rf verification/test_vectors sim.vvp accelerator.vcd synth_netlist.v openroad/*.odb openroad/*.def obj_dir obj_dir_* coverage.dat
