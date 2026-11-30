create_clock -name clk -period 20.000 [get_ports clk]

set in_ports {rst inv s_req s_we s_addr[*] s_wdata[*] s_be[*] m_rdata[*] m_ready}

set_input_delay  -clock clk 2.0 [get_ports $in_ports]
set_output_delay -clock clk 2.0 [all_outputs]