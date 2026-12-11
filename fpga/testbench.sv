// spi_ram_model.v -- crude behavioral single-line SPI SRAM model, for
// testing qspi_shared_engine / mem.v against something that actually
// behaves like a chip (auto-incrementing address, real CMD/ADDR/DATA
// phases) instead of a plain logic-analyzer style bit checker.
//
// NOT a substitute for testing against a real vendor behavioral model
// or real hardware -- this only implements exactly the subset of the
// 0x03/0x02 protocol this project's engine actually uses.

`default_nettype none
`timescale 1ns/1ps

module spi_ram_model (
    input  wire cs_n,
    input  wire sck,
    input  wire mosi,
    output reg  miso
);

    // 14-bit addressing (16384 bytes) -- comfortably covers real flash
    // images built through PagedAsm (e.g. the PS/2 ASCII translation
    // table's ~12.3KB image, or the ST7789 driver's ~7.3KB simulation-
    // sized image), not just the small hand-written test programs the
    // original 256-byte model was sized for. Only the low bits of
    // `addr` actually get indexed either way (real flash chips are
    // much bigger than either size), so widening this is a pure
    // capacity change, not a protocol change.
    reg [7:0] mem [0:16383];
    integer i;
    initial for (i = 0; i < 16384; i = i + 1) mem[i] = 8'h00;

    reg [2:0]  bitcnt;
    reg [1:0]  phase;      // 0=cmd, 1=addr, 2=data
    reg [1:0]  addr_byte;  // which of the 3 address bytes we're on
    reg [23:0] addr;
    reg        we;
    reg [7:0]  shift_in;
    reg [7:0]  cur_out;

    // Combinational view of what `addr` is ABOUT to become once this
    // cycle's nonblocking assign to it lands -- needed so the very
    // same cycle that finishes shifting in the 3rd address byte can
    // already index `mem[]` with the complete address instead of a
    // one-byte-stale one (the actual `addr <=` update is nonblocking
    // and only visible starting next cycle).
    wire [23:0] next_addr = {addr[15:0], shift_in[6:0], mosi};

    localparam PHASE_CMD  = 2'd0;
    localparam PHASE_ADDR = 2'd1;
    localparam PHASE_DATA = 2'd2;

    // Sample MOSI on the rising edge (SPI mode 0), same edge the real
    // master's own sampling happens on -- both sides read the line at
    // the same instant, which is fine since MOSI/MISO are separate wires.
    always @(posedge sck or posedge cs_n) begin
        if (cs_n) begin
            phase     <= PHASE_CMD;
            bitcnt    <= 3'd0;
            addr_byte <= 2'd0;
        end else begin
            shift_in <= {shift_in[6:0], mosi};
            if (bitcnt == 3'd7) begin
                bitcnt <= 3'd0;
                case (phase)
                    PHASE_CMD: begin
                        we    <= ({shift_in[6:0], mosi} == 8'h02);
                        phase <= PHASE_ADDR;
                    end
                    PHASE_ADDR: begin
                        addr <= next_addr;
                        if (addr_byte == 2'd2) begin
                            phase   <= PHASE_DATA;
                            cur_out <= mem[next_addr[13:0]]; // low 14 bits of the address just formed
                        end
                        addr_byte <= addr_byte + 2'd1;
                    end
                    default: begin // PHASE_DATA
                        if (we) mem[addr[13:0]] <= {shift_in[6:0], mosi};
                        addr    <= addr + 24'd1;
                        cur_out <= mem[addr[13:0] + 14'd1];
                    end
                endcase
            end else begin
                bitcnt <= bitcnt + 3'd1;
            end
        end
    end

    // Drive MISO on the falling edge, ahead of the next rising/sample
    // edge -- mirrors exactly how this project's own master drives MOSI.
    always @(negedge sck or posedge cs_n) begin
        if (cs_n) begin
            miso <= 1'b0;
        end else if (phase == PHASE_DATA && !we) begin
            miso <= cur_out[3'd7 - bitcnt];
        end else begin
            miso <= 1'b0;
        end
    end

endmodule

`timescale 1ns/1ps

// tb_boot_timeout.v -- end-to-end check of the boot ROM's timeout ->
// automatic flash fallback (feature #2 in the AgilA32<-AgilA8 porting
// roadmap): confirms an UNATTENDED chip (no host ever asserts START)
// eventually gives up on MAIN_LOOP, sets FLASH_MODE itself, and starts
// executing from external flash -- and confirms a host that DOES
// respond before the timeout elapses still gets a normal bootload,
// unaffected by the new fallback path.
//
// Scaffolding lifted from tb_flash_handoff.v (same dual CS0/CS1
// slave-mux setup, same flash_canary.hex image -- see that file for
// why PSRAM (CS1) has to be attached even when a test doesn't care
// about it) and from tb_check.v's scenario 3 (same tiny RAM bootload
// program, same host-response timing).
//
// Unlike tb_flash_handoff.v's stub-bootload path, no bootload happens
// at all in Part 1 here -- the boot ROM itself writes FLASH_MODE and
// jumps to RAM_BASE (== LOAD_BASE) directly from ROM addresses, which
// (per mem.v's FLASH_MODE comment and build_boot_rom.py's own note on
// why this is safe from boot ROM) lands cleanly on flash byte 0, not
// byte 4 the way the handoff-stub path does. flash_canary.hex's byte-0
// NOP just executes harmlessly here instead of staying dead.

module tb;
    reg clk = 0;
    reg rst_n;
    reg [7:0] ui_in;
    wire [7:0] uo_out;
    wire [7:0] uio_out;
    wire [7:0] uio_oe;

    always #5 clk = ~clk;

    wire cs0  = uio_out[0]; // flash
    wire cs1  = uio_out[6]; // psram
    wire sck  = uio_out[3];
    wire mosi = uio_out[1];
    wire miso_flash, miso_psram;

    wire miso_bus = (!cs0) ? miso_flash : (!cs1) ? miso_psram : 1'b0;
    wire [7:0] uio_in = {5'b0, miso_bus, 2'b0};
`ifdef RANDOM_INIT
  // power-on test (make standalone-tests RANDOM_INIT=<seed>): random contents in every flip-flop 1 ns after time 0
  integer ri_seed;
  initial begin
    ri_seed = `RANDOM_INIT;
    #1;
`define RI_INST dut
    
  end
`endif

    tt_um_agila32 dut (
        .ui_in   (ui_in),
        .uo_out  (uo_out),
        .uio_in  (uio_in),
        .uio_out (uio_out),
        .uio_oe  (uio_oe),
        .ena     (1'b1),
        .clk     (clk),
        .rst_n   (rst_n)
    );

    spi_ram_model u_flash (
        .cs_n (cs0),
        .sck  (sck),
        .mosi (mosi),
        .miso (miso_flash)
    );

    spi_ram_model u_psram (
        .cs_n (cs1),
        .sck  (sck),
        .mosi (mosi),
        .miso (miso_psram)
    );

    // Same tiny canary program tb_flash_handoff.v uses (see
    // tools/build_flash_canary.py): byte 0 is a NOP, harmless whether
    // it's dead (handoff-stub path) or actually fetched (this path).
    reg [7:0] canary [0:15];
    integer ci;
    initial begin
        canary[0]=8'h13; canary[1]=8'h00; canary[2]=8'h00; canary[3]=8'h00; canary[4]=8'h93; canary[5]=8'h02; canary[6]=8'ha0; canary[7]=8'h02; canary[8]=8'h23; canary[9]=8'h28; canary[10]=8'h50; canary[11]=8'h0e; canary[12]=8'h6f; canary[13]=8'h00; canary[14]=8'h00; canary[15]=8'h00;
        for (ci = 0; ci < 16; ci = ci + 1) u_flash.mem[ci] = canary[ci];
    end

    task automatic reset_dut;
        begin
            ui_in = 0; rst_n = 0;
            repeat (10) @(posedge clk);
            rst_n = 1;
            // QSPI_CTRL resets to the slow default (2'd3) on every rst_n
            // deassertion; this testbench's fixed cycle budgets predate
            // that register and assume the engine's original fixed-fast
            // timing, so deposit req_div_sel=0 right after each reset --
            // standing in for "hardware whose real SPI timing has already
            // been confirmed safe" (see CHANGES_feature3.md).
            dut.u_mem.qspi_div_sel = 2'd0;
        end
    endtask

    task automatic send_bit(input b);
        begin
            ui_in[0] = b; ui_in[1] = 0;
            repeat (200) @(posedge clk);
            ui_in[1] = 1;
            repeat (200) @(posedge clk);
            ui_in[1] = 0;
            repeat (200) @(posedge clk);
        end
    endtask

    task automatic send_byte(input [7:0] b);
        integer bi;
        begin
            for (bi = 7; bi >= 0; bi = bi - 1) send_bit(b[bi]);
        end
    endtask

    integer cyc;
    reg saw_early_cs0;
    reg pass1, pass2, pass3;

    initial begin
        $dumpfile("dump.vcd");
        $dumpvars(0, tb);

        // ---- Part 1: nobody bootloads. START stays low forever, so
        //      MAIN_LOOP should eventually give up on its own, set
        //      FLASH_MODE, and fall into the canary at flash byte 0.
        //      Measured (see build_boot_rom.py's TIMEOUT_SHIFT comment
        //      and this test's own dev notes): flash_mode goes high
        //      around cycle ~32467 with TIMEOUT_SHIFT=9, canary result
        //      visible on uo_out by ~32900. 60000 cycles is comfortable
        //      margin without waiting so long the suite gets slow. ----
        ui_in = 0;
        saw_early_cs0 = 1'b0;
        reset_dut();
        for (cyc = 0; cyc < 20000; cyc = cyc + 1) begin
            @(posedge clk);
            // CS0 (flash) must stay deasserted for a good long while --
            // MAIN_LOOP has no business touching flash before it's
            // actually given up. 20000 cycles is well under the
            // measured ~32467-cycle fallback point, so seeing cs0 low
            // (asserted) any time in this window would mean the
            // timeout fired far too early.
            if (!cs0) saw_early_cs0 = 1'b1;
        end
        repeat (40000) @(posedge clk); // clear the ~32467-cycle fallback point with margin

        pass1 = !saw_early_cs0;
        if (pass1)
            $display("PASS boot_timeout part1a: flash (CS0) stays untouched through the first 20000 cycles of MAIN_LOOP");
        else
            $display("FAIL boot_timeout part1a: flash (CS0) was asserted well before the timeout should have fired");

        pass2 = (dut.u_mem.flash_mode === 1'b1);
        if (pass2)
            $display("PASS boot_timeout part1b: FLASH_MODE latched by the boot ROM itself after the timeout, no bootload involved");
        else
            $display("FAIL boot_timeout part1b: expected flash_mode=1 after timeout, got %b", dut.u_mem.flash_mode);

        pass3 = (uo_out === 8'h2A);
        if (pass3)
            $display("PASS boot_timeout part1c: uo_out=0x%02x -- unattended chip fell through to flash and ran the canary", uo_out);
        else
            $display("FAIL boot_timeout part1c: expected uo_out=0x2a (canary ran from flash), got uo_out=0x%02x", uo_out);

        // ---- Part 2: a host DOES respond, well before the ~32467-
        //      cycle timeout -- confirm the fallback logic doesn't
        //      preempt or otherwise disturb a normal bootload. Same
        //      5-instruction program and timing as tb_check.v's
        //      scenario 3 (addi x1,5; addi x2,7; add x3,x1,x2;
        //      sw x3,0xF0(x0); jal x0,0). ----
        reset_dut();
        repeat (200) @(posedge clk);
        ui_in[2] = 1; // START, far ahead of the timeout
        repeat (20) @(posedge clk);
        send_byte(8'd20); // length: 5 instructions * 4 bytes
        send_byte(8'h93); send_byte(8'h00); send_byte(8'h50); send_byte(8'h00); // addi x1,x0,5
        send_byte(8'h13); send_byte(8'h01); send_byte(8'h70); send_byte(8'h00); // addi x2,x0,7
        send_byte(8'hb3); send_byte(8'h81); send_byte(8'h20); send_byte(8'h00); // add x3,x1,x2
        send_byte(8'h23); send_byte(8'h28); send_byte(8'h30); send_byte(8'h0e); // sw x3,0xF0(x0)
        send_byte(8'h6f); send_byte(8'h00); send_byte(8'h00); send_byte(8'h00); // jal x0,0 (spin)

        repeat (30000) @(posedge clk);

        if ((uo_out[3:0] === 4'd12) && (dut.u_mem.flash_mode === 1'b0))
            $display("PASS boot_timeout part2: a prompt host still gets a normal RAM bootload (uo_out[3:0]=12), flash_mode never set");
        else
            $display("FAIL boot_timeout part2: expected uo_out[3:0]=12 and flash_mode=0, got uo_out=0x%02x flash_mode=%b", uo_out, dut.u_mem.flash_mode);

        $finish;
    end

    initial begin
        // Part 1 alone burns ~600,000ns (60000 cycles at 10ns/cycle)
        // waiting out the boot-ROM timeout; Part 2's 20-byte bootload
        // over the 3-phase/200-cycle-per-phase DATA/CLOCK handshake
        // adds close to another 1,000,000ns on top of that. 2,500,000ns
        // clears both parts with comfortable margin.
        #2500000;
        $display("TIMEOUT");
        $finish;
    end
endmodule
