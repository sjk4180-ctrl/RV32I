`timescale 1ns / 1ps

// rv32i_top testbench
// accum_sum_code.mem 실행 후 RAM에 저장된 sum 값(기대값 55)을 확인합니다.
// 저장소 최상위 폴더에서 실행하세요. (ROM이 ./rtl/accum_sum_code.mem을 읽습니다)

module tb_rv32i_top;

	logic clk, rst_n;

	rv32i_top dut (
		.clk	(clk),
		.rst_n	(rst_n)
	);

	always #5 clk = ~clk;

	// main()의 sum 변수 위치: s0(0x1000_0200) - 0x18 = 0x1000_01E8 -> dmem[122]
	localparam int SUM_IDX = 32'h1E8 >> 2;
	localparam int HALT_PC = 32'h4C;	// while(1); 무한 루프 주소

	initial begin
		clk   = 0;
		rst_n = 0;
		repeat (3) @(posedge clk);
		rst_n = 1;

		fork
			begin
				wait (dut.instr_addr == HALT_PC);
				repeat (10) @(posedge clk);
			end
			begin
				repeat (20000) @(posedge clk);
				$display("[TIMEOUT] HALT 주소에 도달하지 못했습니다.");
			end
		join_any

		$display("sum = %0d (0x%08h)", dut.U_APB_BRAM.dmem[SUM_IDX], dut.U_APB_BRAM.dmem[SUM_IDX]);
		if (dut.U_APB_BRAM.dmem[SUM_IDX] == 32'd55)
			$display("[PASS] 1 ~ 10 누적합 = 55");
		else
			$display("[FAIL] 기대값 55");
		$finish;
	end

	initial begin
		$dumpfile("tb_rv32i_top.vcd");
		$dumpvars(0, tb_rv32i_top);
	end

endmodule
