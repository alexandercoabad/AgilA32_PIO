// rv32i_defs.vh -- shared opcode/funct encodings for the AgilA32 core
// Included by rv32i_core.v

`ifndef RV32I_DEFS_VH
`define RV32I_DEFS_VH

// Opcodes (bits [6:0] of the instruction)
`define OP_LUI     7'b0110111
`define OP_AUIPC   7'b0010111
`define OP_JAL     7'b1101111
`define OP_JALR    7'b1100111
`define OP_BRANCH  7'b1100011
`define OP_LOAD    7'b0000011
`define OP_STORE   7'b0100011
`define OP_IMM     7'b0010011
`define OP_REG     7'b0110011
`define OP_SYSTEM  7'b1110011  // ECALL/FENCE still NOP; EBREAK halts -- see
                                // ST_HALTED below and rv32i_core.v's EXEC stage

// FSM states
`define ST_FETCH      3'd0
`define ST_FETCH_WAIT 3'd5   // holds while mem_ready is low (external fetch)
`define ST_DECODE     3'd1
`define ST_EXEC       3'd2
`define ST_MEM        3'd3
`define ST_MEM_WAIT   3'd6   // holds while mem_ready is low (external load/store)
`define ST_WB         3'd4
`define ST_HALTED     3'd7   // EBREAK landed here; stays until rst_n -- see
                              // rv32i_core.v's `halted` output, ported from
                              // AgilA8's a8_core.v S_HALTED/`halted` pattern

`endif

// ==== tt_um_agila32.v ====
// tt_um_agila32.v -- Tiny Tapeout top level
//
// Pin mapping (v3, CS2/RAM B added):
//   ui_in[7:0]  -> memory-mapped input register at address 0xF4 (switches)
//   uo_out[7:0] -> memory-mapped output register at address 0xF0 (LEDs)
//   uio[0] -> QSPI Pmod CS0  (flash -- backs the 0xB4-0xDF program
//              window when a bootloaded program sets FLASH_MODE; see
//              mem.v's header. Never asserted by the boot ROM itself.)
//   uio[1] -> QSPI Pmod SD0/MOSI
//   uio[2] -> QSPI Pmod SD1/MISO (input)
//   uio[3] -> QSPI Pmod SCK
//   uio[4] -> held high (SD2, unused in single-line mode)
//   uio[5] -> held high (SD3, unused in single-line mode)
//   uio[6] -> QSPI Pmod CS1  (PSRAM "RAM A", backs mem.v's 0xE0-0xEF window
//              by default)
//   uio[7] -> QSPI Pmod CS2  (PSRAM "RAM B", backs that SAME 0xE0-0xEF
//              window instead once a program sets PSRAM_BANK (0xF1) --
//              see mem.v's header. Reachable with no board modification:
//              on the stock Pmod, CS2 is already wired to this second
//              PSRAM chip.)
//
// uo_out[7] is muxed three ways by PIN_MUX (0xFA, bits[1:0]) -- see
// mem.v's header: 00 = LED_OUT[7] (default), 01 = the Timer/PWM
// peripheral's PWM waveform, 10 = the core's `halted` status (ported
// from AgilA8's GPIO_DIR[7] halted-status mux; goes high once EBREAK
// parks the core in ST_HALTED -- see rv32i_core.v). uo_out[6:0] always
// shows LED_OUT[6:0].
//
// PIO (v4): two RP2040-compatible PIO state machines sit on the CPU bus at
// 0xFF (PIO_IDX) / 0xFE (PIO_DATA). PIO pins 0-7 = uo_out[0..7] (input side:
// ui_in[0..7]); PIO pins 8-9 = uio[4], uio[5]. A pin is only taken from the
// CPU/LED/QSPI logic once its PIN_OWN bit is set, so reset behaviour and
// every earlier feature are unchanged. See docs/info.md, "PIO".
//
// `ena` is ignored (always active) per TT convention for simple designs.

`default_nettype none

module tt_um_agila32 (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

    wire [7:0]  mem_addr;
    wire [31:0] mem_wdata;
    wire [1:0]  mem_size;
    wire        mem_we;
    wire        mem_valid;
    wire        mem_ready;
    wire [31:0] mem_rdata;
    wire [7:0]  led_out;

    wire        qspi_cs0, qspi_cs1, qspi_cs2, qspi_sck, qspi_mosi, qspi_miso;
    wire        pwm_out, halted;
    wire [1:0]  pin_mux;

    // PIO block (tap on the CPU bus at 0xFE/0xFF -- see pio.v)
    wire [31:0] mem_rdata_mem;
    wire [31:0] pio_rdata;
    wire        pio_sel;
    wire [9:0]  pio_pin_out, pio_pin_dir, pio_pin_own;
    // Only pins 8/9 (uio4/uio5) have an output-enable; dir[7:0] is unused here.
    wire _unused_pio_dir = &{1'b0, pio_pin_dir[7:0]};

    rv32i_core u_core (
        .clk       (clk),
        .rst_n     (rst_n),
        .mem_addr  (mem_addr),
        .mem_wdata (mem_wdata),
        .mem_size  (mem_size),
        .mem_we    (mem_we),
        .mem_valid (mem_valid),
        .mem_ready (mem_ready),
        .mem_rdata (mem_rdata),
        .halted    (halted)
    );

    mem u_mem (
        .clk      (clk),
        .rst_n    (rst_n),
        .addr     (mem_addr),
        .wdata    (mem_wdata),
        .size     (mem_size),
        .we       (mem_we),
        .valid    (mem_valid),
        .ready    (mem_ready),
        .rdata    (mem_rdata_mem),
        .gpio_in  (ui_in),
        .gpio_out (led_out),
        .qspi_cs0 (qspi_cs0),
        .qspi_cs1 (qspi_cs1),
        .qspi_cs2 (qspi_cs2),
        .qspi_sck (qspi_sck),
        .qspi_mosi(qspi_mosi),
        .qspi_miso(qspi_miso),
        .pwm_out    (pwm_out),
        .pin_mux_out(pin_mux)
    );

    pio #(.N_SM(2), .FIFO_LOG2(2)) u_pio (
        .clk      (clk),
        .rst_n    (rst_n),
        .valid    (mem_valid),
        .we       (mem_we),
        .addr     (mem_addr),
        .wdata    (mem_wdata),
        .rdata    (pio_rdata),
        .sel      (pio_sel),
        .pins_raw ({uio_in[5:4], ui_in}),
        .pin_out  (pio_pin_out),
        .pin_dir  (pio_pin_dir),
        .pin_own  (pio_pin_own)
    );

    // 0xFE / 0xFF belong to PIO; everything else is answered by mem.v.
    assign mem_rdata = pio_sel ? pio_rdata : mem_rdata_mem;

    // PIN_MUX select for uo_out[7]: 2'b01 = PWM, 2'b10 = halted status,
    // anything else (2'b00 default, or reserved 2'b11) falls back to
    // LED_OUT[7].
    wire uo7_mux = (pin_mux == 2'b01) ? pwm_out :
                   (pin_mux == 2'b10) ? halted  :
                                        led_out[7];

    wire [7:0] uo_cpu = {uo7_mux, led_out[6:0]};

    // A pin whose PIN_OWN bit is set is driven by PIO instead of the
    // CPU/LED logic (PIO pins 0-7 = uo_out[0..7]).
    assign uo_out = (uo_cpu & ~pio_pin_own[7:0]) | (pio_pin_out[7:0] & pio_pin_own[7:0]);

    // uio[2] (MISO) is the only bidirectional pin actually used as an
    // input; everything else this project drives is an output.
    assign qspi_miso = uio_in[2];

    // uio[4]/uio[5] (QSPI SD2/SD3, otherwise held high) become PIO pins
    // 8 and 9 once owned: true bidirectional / open-drain capable, with
    // the PIO pindir bit as the real output enable.
    wire uio4_out = pio_pin_own[8] ? pio_pin_out[8] : 1'b1;
    wire uio5_out = pio_pin_own[9] ? pio_pin_out[9] : 1'b1;
    wire uio4_oe  = pio_pin_own[8] ? pio_pin_dir[8] : 1'b1;
    wire uio5_oe  = pio_pin_own[9] ? pio_pin_dir[9] : 1'b1;

    assign uio_out = {qspi_cs2,   // uio[7]
                       qspi_cs1,  // uio[6]
                       uio5_out,  // uio[5] SD3 / PIO pin 9
                       uio4_out,  // uio[4] SD2 / PIO pin 8
                       qspi_sck,  // uio[3]
                       1'b0,      // uio[2] MISO -- input, value here is don't-care (oe=0 below)
                       qspi_mosi, // uio[1]
                       qspi_cs0}; // uio[0]

    assign uio_oe  = {2'b11, uio5_oe, uio4_oe, 1'b1, 1'b0, 2'b11}; // all outputs except uio[2] (MISO, input); uio[4:5] follow PIO when owned

    // Silence unused-signal lint warnings without affecting synthesis
    wire _unused = &{ena, uio_in[7:6], uio_in[3], uio_in[1:0], 1'b0};

endmodule

// ==== rv32i_core.v ====
// rv32i_core.v -- minimal multi-cycle RV32I core for Tiny Tapeout
//
// Implements the full RV32I base integer ISA. FENCE/ECALL still decode
// as NOPs (no trap support in this version), but EBREAK now actually
// halts the core: it parks the FSM in ST_HALTED (no further fetches,
// no memory activity) until the next reset, and a `halted` output goes
// high for as long as the core stays there. This mirrors AgilA8's
// a8_core.v S_HALTED state/`halted` output -- ported here as a genuine
// EBREAK trap rather than AgilA8's dedicated HALT opcode, since this
// core doesn't have a spare opcode to dedicate the way AgilA8's 16
// -instruction encoding did.
//
// Multi-cycle FSM: FETCH -> FETCH_WAIT -> DECODE -> EXEC -> MEM ->
// MEM_WAIT -> WB -> FETCH. Every instruction now takes 7 clock cycles
// (up from 5) even when every access is on-chip -- the *_WAIT states
// exist to let mem_ready stay low for multiple cycles during an
// external QSPI access, and that costs one extra cycle even for the
// on-chip case where mem_ready is already high the moment the state
// is entered. If you're relying on exact cycle-count timing anywhere
// (e.g. a testbench, or the default demo program's LED-count rate),
// re-check it against this new count.

`default_nettype none


module rv32i_core (
    input  wire        clk,
    input  wire        rst_n,

    // memory-mapped bus (see mem.v for the address map)
    output reg  [7:0]  mem_addr,
    output reg  [31:0] mem_wdata,
    output reg  [1:0]  mem_size,
    output reg         mem_we,
    output reg         mem_valid,  // held high for the duration of a real access
    input  wire        mem_ready,  // pulses/holds high once the access completes
                                   // (mem.v ties this high whenever no external
                                   // transaction is outstanding, so on-chip
                                   // accesses see exactly the same 1-cycle
                                   // response as before)
    input  wire [31:0] mem_rdata,

    // High for as long as the core is parked in ST_HALTED (reached only
    // via EBREAK -- see header above). Ported from AgilA8's `halted`
    // signal; consumed by the top level to drive PIN_MUX's halted-status
    // output mode (see mem.v's PIN_MUX register).
    output wire        halted
);

    reg [2:0]  state;
    reg [7:0]  pc;
    reg [31:0] ir;          // latched instruction
    reg [31:0] alu_result;
    reg [7:0]  next_pc;

    // ------------------------------------------------------------
    // Register file (x0 hardwired to 0). `mem2reg` + `ifndef
    // SYNTHESIS` here for the same lint-warning reasons as
    // mem.v's ram_words -- see the comment there.
    // ------------------------------------------------------------
    (* mem2reg *) reg [31:0] regs [1:31];
    integer i;
`ifndef SYNTHESIS
    initial for (i = 1; i <= 31; i = i + 1) regs[i] = 32'h0;
`endif

    wire [4:0] rd    = ir[11:7];
    wire [4:0] rs1   = ir[19:15];
    wire [4:0] rs2   = ir[24:20];
    wire [2:0] funct3 = ir[14:12];
    // Only bit 5 of funct7 (ADD/SUB, SRL/SRA disambiguation) is ever
    // used, so extract just that bit rather than all 7 -- avoids an
    // UNUSEDSIGNAL warning on the other 6.
    wire funct7_b5 = ir[30];
    wire [6:0] opcode = ir[6:0];

    // EBREAK = OP_SYSTEM, funct3=000, imm[11:0]=0x001 (rd/rs1 both 0 per
    // spec, but not checked here -- any OP_SYSTEM word with this exact
    // funct3/imm12 halts, matching how real EBREAK decoders work).
    // ECALL (imm12=0x000) and FENCE (a different opcode entirely) still
    // fall through to the default NOP behavior below.
    wire is_ebreak = (opcode == `OP_SYSTEM) && (funct3 == 3'b000) &&
                      (ir[31:20] == 12'h001);

    assign halted = (state == `ST_HALTED);

    wire [31:0] rs1_val = (rs1 == 5'd0) ? 32'h0 : regs[rs1];
    wire [31:0] rs2_val = (rs2 == 5'd0) ? 32'h0 : regs[rs2];

    // ------------------------------------------------------------
    // Immediate decode (sign-extended)
    // ------------------------------------------------------------
    wire [31:0] imm_i = {{20{ir[31]}}, ir[31:20]};
    wire [31:0] imm_s = {{20{ir[31]}}, ir[31:25], ir[11:7]};
    wire [31:0] imm_u = {ir[31:12], 12'b0};
    // imm_b/imm_j only ever get used through their low 8 bits (PC is
    // 8-bit here), so build just those 8 bits directly instead of the
    // full 32-bit sign-extended immediate -- avoids an UNUSEDSIGNAL
    // warning on bits[31:8], which were computed but never read.
    // Equivalent to the standard B-type imm[7:0] = {imm[10:5][2:0],
    // imm[4:1], 1'b0} and J-type imm[7:0] = {imm[10:1][7:1], 1'b0}
    // slices of the full RISC-V immediates.
    wire [7:0] imm_b = {ir[27], ir[26], ir[25], ir[11], ir[10], ir[9], ir[8], 1'b0};
    wire [7:0] imm_j = {ir[27], ir[26], ir[25], ir[24], ir[23], ir[22], ir[21], 1'b0};

    // ------------------------------------------------------------
    // ALU
    // ------------------------------------------------------------
    reg [31:0] alu_a, alu_b;
    reg [3:0]  alu_op;   // 0=add 1=sub 2=sll 3=slt 4=sltu 5=xor 6=srl 7=sra 8=or 9=and
    reg [31:0] alu_y;

    always @(*) begin
        case (alu_op)
            4'd0: alu_y = alu_a + alu_b;
            4'd1: alu_y = alu_a - alu_b;
            4'd2: alu_y = alu_a << alu_b[4:0];
            4'd3: alu_y = ($signed(alu_a) < $signed(alu_b)) ? 32'd1 : 32'd0;
            4'd4: alu_y = (alu_a < alu_b) ? 32'd1 : 32'd0;
            4'd5: alu_y = alu_a ^ alu_b;
            4'd6: alu_y = alu_a >> alu_b[4:0];
            4'd7: alu_y = $signed(alu_a) >>> alu_b[4:0];
            4'd8: alu_y = alu_a | alu_b;
            4'd9: alu_y = alu_a & alu_b;
            default: alu_y = 32'h0;
        endcase
    end

    // Decode ALU operands/op combinationally from the latched instruction
    always @(*) begin
        alu_a = rs1_val;
        alu_b = rs2_val;
        alu_op = 4'd0;
        case (opcode)
            `OP_IMM: begin
                alu_b = imm_i;
                case (funct3)
                    3'b000: alu_op = 4'd0; // ADDI
                    3'b010: alu_op = 4'd3; // SLTI
                    3'b011: alu_op = 4'd4; // SLTIU
                    3'b100: alu_op = 4'd5; // XORI
                    3'b110: alu_op = 4'd8; // ORI
                    3'b111: alu_op = 4'd9; // ANDI
                    3'b001: alu_op = 4'd2; // SLLI
                    3'b101: alu_op = funct7_b5 ? 4'd7 : 4'd6; // SRAI/SRLI
                    default: alu_op = 4'd0;
                endcase
            end
            `OP_REG: begin
                case (funct3)
                    3'b000: alu_op = funct7_b5 ? 4'd1 : 4'd0; // SUB/ADD
                    3'b001: alu_op = 4'd2; // SLL
                    3'b010: alu_op = 4'd3; // SLT
                    3'b011: alu_op = 4'd4; // SLTU
                    3'b100: alu_op = 4'd5; // XOR
                    3'b101: alu_op = funct7_b5 ? 4'd7 : 4'd6; // SRA/SRL
                    3'b110: alu_op = 4'd8; // OR
                    3'b111: alu_op = 4'd9; // AND
                    default: alu_op = 4'd0;
                endcase
            end
            `OP_LOAD, `OP_STORE: begin
                alu_a = rs1_val;
                alu_b = (opcode == `OP_LOAD) ? imm_i : imm_s;
                alu_op = 4'd0; // address = base + offset
            end
            `OP_BRANCH: begin
                alu_a = rs1_val;
                alu_b = rs2_val;
                alu_op = 4'd1; // subtract, used for eq/lt comparisons below
            end
            default: begin
                alu_a = rs1_val;
                alu_b = rs2_val;
                alu_op = 4'd0;
            end
        endcase
    end

    // Branch condition evaluation (uses rs1_val/rs2_val directly)
    reg branch_cond;
    always @(*) begin
        case (funct3)
            3'b000: branch_cond = (rs1_val == rs2_val);                       // BEQ
            3'b001: branch_cond = (rs1_val != rs2_val);                       // BNE
            3'b100: branch_cond = ($signed(rs1_val) <  $signed(rs2_val));     // BLT
            3'b101: branch_cond = ($signed(rs1_val) >= $signed(rs2_val));     // BGE
            3'b110: branch_cond = (rs1_val < rs2_val);                        // BLTU
            3'b111: branch_cond = (rs1_val >= rs2_val);                       // BGEU
            default: branch_cond = 1'b0;
        endcase
    end

    // ------------------------------------------------------------
    // Main FSM
    // ------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= `ST_FETCH;
            pc       <= 8'h00;
            ir       <= 32'h0;
            mem_we   <= 1'b0;
            mem_addr <= 8'h0;
            mem_size <= 2'd2;
            mem_wdata<= 32'h0;
            mem_valid<= 1'b0;
        end else begin
            case (state)
                `ST_FETCH: begin
                    mem_addr <= pc;
                    mem_we   <= 1'b0;
                    mem_size <= 2'd2;
                    mem_valid<= 1'b1;
                    state    <= `ST_FETCH_WAIT;
                end

                `ST_FETCH_WAIT: begin
                    if (mem_ready) begin
                        mem_valid <= 1'b0;
                        state     <= `ST_DECODE;
                    end
                end

                `ST_DECODE: begin
                    ir    <= mem_rdata;   // latch fetched instruction
                    state <= `ST_EXEC;
                end

                `ST_EXEC: begin
                    if (is_ebreak) begin
                        // Park here for good -- no memory access, no
                        // writeback, no further fetches until rst_n.
                        mem_we    <= 1'b0;
                        mem_valid <= 1'b0;
                        state     <= `ST_HALTED;
                    end else begin
                        alu_result <= alu_y;
                        case (opcode)
                            `OP_JAL:    next_pc <= pc + imm_j;
                            `OP_JALR:   next_pc <= (rs1_val[7:0] + imm_i[7:0]) & 8'hFE;
                            `OP_BRANCH: next_pc <= branch_cond ? (pc + imm_b) : (pc + 8'd4);
                            default:    next_pc <= pc + 8'd4;
                        endcase
                        state <= `ST_MEM;
                    end
                end

                `ST_MEM: begin
                    case (opcode)
                        `OP_LOAD: begin
                            mem_addr <= alu_y[7:0];
                            mem_we   <= 1'b0;
                            mem_size <= (funct3[1:0] == 2'b00) ? 2'd0 :
                                        (funct3[1:0] == 2'b01) ? 2'd1 : 2'd2;
                            mem_valid<= 1'b1;
                        end
                        `OP_STORE: begin
                            mem_addr  <= alu_y[7:0];
                            mem_wdata <= rs2_val;
                            mem_we    <= 1'b1;
                            mem_size  <= (funct3[1:0] == 2'b00) ? 2'd0 :
                                         (funct3[1:0] == 2'b01) ? 2'd1 : 2'd2;
                            mem_valid <= 1'b1;
                        end
                        default: begin
                            mem_we    <= 1'b0;
                            mem_valid <= 1'b0;  // no real access this instruction
                        end
                    endcase
                    state <= `ST_MEM_WAIT;
                end

                `ST_MEM_WAIT: begin
                    if (mem_ready) begin
                        mem_valid <= 1'b0;
                        mem_we    <= 1'b0;
                        state     <= `ST_WB;
                    end
                end

                `ST_WB: begin
                    mem_we <= 1'b0;
                    if (rd != 5'd0) begin
                        case (opcode)
                            `OP_LUI:   regs[rd] <= imm_u;
                            `OP_AUIPC: regs[rd] <= {24'b0, pc} + imm_u;
                            `OP_JAL:   regs[rd] <= {24'b0, pc} + 32'd4;
                            `OP_JALR:  regs[rd] <= {24'b0, pc} + 32'd4;
                            `OP_LOAD: begin
                                case (funct3)
                                    3'b000: regs[rd] <= {{24{mem_rdata[7]}},  mem_rdata[7:0]};   // LB
                                    3'b001: regs[rd] <= {{16{mem_rdata[15]}}, mem_rdata[15:0]};  // LH
                                    3'b010: regs[rd] <= mem_rdata;                               // LW
                                    3'b100: regs[rd] <= {24'b0, mem_rdata[7:0]};                  // LBU
                                    3'b101: regs[rd] <= {16'b0, mem_rdata[15:0]};                 // LHU
                                    default: regs[rd] <= mem_rdata;
                                endcase
                            end
                            `OP_IMM, `OP_REG: regs[rd] <= alu_result;
                            default: ; // BRANCH/STORE/SYSTEM don't write rd
                        endcase
                    end
                    pc    <= next_pc;
                    state <= `ST_FETCH;
                end

                `ST_HALTED: begin
                    // Stay halted until reset -- matches AgilA8's
                    // S_HALTED behavior. No memory activity, no state
                    // exit other than rst_n.
                    mem_valid <= 1'b0;
                    mem_we    <= 1'b0;
                    state     <= `ST_HALTED;
                end

                default: state <= `ST_FETCH;
            endcase
        end
    end

endmodule

// ==== mem.v ====
// mem.v -- byte-addressable memory for AgilA32
//
// Address map (8-bit address space, 256 bytes total):
//   0x00 - 0xAF : BOOT ROM (176 bytes / 44 instructions) -- combinational,
//                   fixed logic at synthesis time, always present with or
//                   without any Pmod/host attached. Holds the self-test +
//                   demo/listen loop + bootloader -- see
//                   tools/build_boot_rom.py and "Reprogrammability" below.
//                   Safe to rely on at power-up on real silicon since it
//                   is NOT flip-flop state.
//   0xB0 - 0xDF : RAM (48 bytes) -- flip-flops, undefined at power-on on
//                   real silicon. Split into two sub-ranges:
//                     0xB0-0xB3 : always on-chip scratch, never affected
//                                 by FLASH_MODE. The boot ROM doesn't use
//                                 these itself; free for whatever gets
//                                 bootloaded (e.g. its own stack).
//                     0xB4-0xDF : the bootloader's load target (44 bytes).
//                                 The CPU's own fetch/data window once a
//                                 program is running there -- same bytes
//                                 serve both roles, no Harvard split
//                                 needed. When FLASH_MODE (0xF8) has been
//                                 set, reads of *this* sub-range are
//                                 transparently sourced from external
//                                 flash (CS0) instead -- see below. Writes
//                                 to it while FLASH_MODE is set are
//                                 dropped (real NOR flash can't be
//                                 written with a plain 0x02 command the
//                                 way PSRAM can).
//   0xE0 - 0xEF : RAM (16 bytes) -- external PSRAM on the Tiny Tapeout
//                   QSPI Pmod, via qspi_shared_engine. Backed by chip
//                   "RAM A" (CS1) by default, or chip "RAM B" (CS2)
//                   instead once PSRAM_BANK (0xF1) is set -- only one
//                   chip is reachable at a time through this one
//                   16-byte window, same idea as FLASH_MODE picking
//                   which chip backs the 0xB4-0xDF window. Reads/writes
//                   here take multiple clock cycles (the core stalls on
//                   `ready` until the SPI transaction completes)
//                   instead of the single-cycle response everything
//                   else on this bus gets. This is also what the boot
//                   ROM's own power-on self-test probes (write 0xA5,
//                   read back, compare) to light uo_out[7] when no Pmod
//                   is attached -- the self-test runs before any
//                   program has touched PSRAM_BANK, so it always probes
//                   RAM A. Unaffected by FLASH_MODE -- always PSRAM.
//   0xF0        : LED_OUT   (memory-mapped, write-only, drives uo_out)
//   0xF1        : PSRAM_BANK (memory-mapped, read/write, resets to 0) --
//                   bit 0 selects which PSRAM chip the 0xE0-0xEF window
//                   above is backed by: 0 = RAM A (CS1, the reset
//                   default -- matches every previous revision's
//                   behavior), 1 = RAM B (CS2). RAM B uses the exact
//                   same 0x03 READ / 0x02 WRITE command protocol as RAM
//                   A; on the stock Tiny Tapeout QSPI Pmod, CS2 is
//                   already wired to a second, populated PSRAM chip, so
//                   no board modification is needed to reach it (unlike
//                   AgilA8's CS2, which is a generic-purpose SPI
//                   front-end and needs a trace cut on the Pmod before
//                   it can reach anything other than that same chip).
//                   Bits [7:1] are unused/reserved, read as 0.
//   0xF4        : SW_IN     (memory-mapped, read-only, reflects ui_in --
//                   also the bootloader's DATA/CLOCK/START input)
//   0xF2        : TIMER_LO  (memory-mapped, read-only) -- low byte of a
//                   free-running 16-bit counter, ported from AgilA8's
//                   a8_peripherals.v (same bit layout/behavior).
//   0xF3        : TIMER_HI  (memory-mapped, read-only) -- high byte of
//                   the same counter.
//   0xF5        : TIMER_CTRL (memory-mapped, read/write, resets to 0) --
//                   bit0 = enable (counts up once per clock while set),
//                   bit1 = write-1-to-reset the counter to 0 (write-only,
//                   always reads back 0). Bits [7:2] unused, read as 0.
//   0xF6        : TIMER_FLAG (memory-mapped, read/write, resets to 0) --
//                   bit0 = overflow (sticky, set when the counter wraps
//                   0xFFFF -> 0x0000); any write to this address clears
//                   it, regardless of the written value (matches
//                   AgilA8's TIMER_FLAG). Bits [7:1] unused, read as 0.
//   0xF7        : PWM_DUTY  (memory-mapped, read/write, resets to 0) --
//                   8-bit duty cycle out of a free-running 256-cycle
//                   period; 0xFF is special-cased always-on, same as
//                   AgilA8's PWM_DUTY.
//   0xF9        : PWM_CTRL  (memory-mapped, read/write, resets to 0) --
//                   bit0 = enable. Bits [7:1] unused, read as 0.
//   0xFA        : PIN_MUX   (memory-mapped, read/write, resets to 0) --
//                   bits[1:0] select what drives uo_out[7]: 2'b00 =
//                   LED_OUT[7] (the reset default -- matches every
//                   revision before PWM existed), 2'b01 = the PWM
//                   waveform, 2'b10 = the core's `halted` status
//                   (high for as long as the core is parked after an
//                   EBREAK -- see rv32i_core.v), ported from AgilA8's
//                   GPIO_DIR[7] halted-status mux. 2'b11 is reserved
//                   and currently falls back to LED_OUT[7]. uo_out
//                   [6:0] always shows LED_OUT[6:0] regardless. Bits
//                   [7:2] unused, read as 0. Existing code that only
//                   ever wrote 0 or 1 here keeps working unchanged --
//                   those values still mean LED and PWM respectively.
//   0xF8        : FLASH_MODE (memory-mapped, write-only, write-any-value-
//                   to-set -- see "Reprogrammability" below)
//   0xFB        : QSPI_CTRL  (memory-mapped, read/write, resets to 2'd3) --
//                   bits[1:0] select the SCK clock divider for
//                   qspi_shared_engine's flash/PSRAM transactions: 2'd0 =
//                   sys_clk/2 (fastest -- this engine's original, only-
//                   ever speed before this register existed), 2'd1 =
//                   sys_clk/8, 2'd2 = sys_clk/32, 2'd3 = sys_clk/128
//                   (slowest, the reset default), ported from AgilA8's
//                   SPI_CTRL clock-divider field. Sampled by the engine
//                   once per transaction at accept time, so a runtime
//                   write never corrupts a transfer already in flight --
//                   see qspi_shared_engine.v's header for the full
//                   rationale. Bits [7:2] unused, read as 0. The boot
//                   ROM never touches this register, same as FLASH_MODE/
//                   FLASH_PAGE/PSRAM_BANK -- it's left at the slow, safe
//                   reset default for whatever gets bootloaded (or runs
//                   from flash) to speed up once a real device's timing
//                   is confirmed safe.
//   0xFC        : FLASH_PAGE (memory-mapped, read/write, resets to 0) --
//                   selects which WINDOW_BYTES-sized slice of the flash
//                   chip's own larger address space the LOAD_BASE window
//                   currently maps to. See "Bank-switched flash
//                   execution" further down for what this is for and why
//                   it needs care to use correctly -- don't write it from
//                   hand-assembled code without reading that section.
//   0xFD        : SPI_DATA   (memory-mapped, read/write) -- generic SPI
//                   peripheral, ported from AgilA8's spi_ctrl.v. Writing
//                   a byte here clocks it out MOSI-first (CS2, no cmd/
//                   addr framing at all -- byte-only, not word/half:
//                   see "Generic SPI peripheral" below) and simultaneously
//                   captures whatever MISO returns during those same 8
//                   clocks; reading it back (no write) returns that
//                   captured byte immediately, without re-triggering any
//                   hardware transfer -- exactly AgilA8's spi_ctrl "plain
//                   read returns the last transfer's byte" behavior.
//                   Resets to 0x00 (nothing has been clocked in yet).
//
// Word accesses (LW/SW) must be 4-byte aligned. Byte/half accesses
// (LB/LH/SB/SH) are supported at any address within a region, including
// a half-word that straddles a word boundary within on-chip RAM or ROM.
//
// ---------------------------------------------------------------------
// Reprogrammability
// ---------------------------------------------------------------------
// 0x00-0xAF used to hold a fixed demo *application* program, baked in as
// synthesized combinational logic -- permanent the instant the chip was
// taped out. It now holds a fixed boot ROM instead (see
// tools/build_boot_rom.py), following the same pattern AgilA8's
// boot_rom/shared_ram split uses, adapted to this core's single unified
// 8-bit address space (PC and mem_addr are the same bus here, so a
// loaded program is immediately both writable AND fetchable at the same
// address -- no separate IMEM/DMEM aliasing trick needed the way
// AgilA8's shared_ram requires).
//
// On every reset the boot ROM runs first, from 0x00. It self-tests the
// external PSRAM window (write/read/compare, result latched into
// uo_out[7]), then enters an indefinite demo/listen loop -- blinking a
// counter into uo_out[3:0] while polling ui_in[2] (START) every
// iteration, forever, not just in a bounded post-reset window. Once
// START is seen, it bit-bangs a length-prefixed program over ui_in[0:2]
// (DATA/CLOCK/START -- see build_boot_rom.py's docstring for the exact
// wire protocol) into the 0xB4-0xDF RAM window using plain SB
// instructions, then jumps to 0xB4 to run it -- no special hardware
// write port, just software issuing ordinary stores.
//
// The boot ROM itself never touches FLASH_MODE. It's there for a
// bootloaded program to opt into: writing FLASH_MODE (0xF8, write-any-
// value-to-set) makes the *same* 0xB4-0xDF window resolve to external
// flash (CS0) instead of on-chip RAM from then on, so a chip with a
// flashed QSPI Pmod attached can be set up (once, by something you
// bootload) to boot straight from flash on subsequent power-cycles
// without the host re-pushing anything over the wire. Reflashing that
// chip afterward is a normal SPI flash write, not a new tapeout.
//
// This is a single-cycle combinational read / synchronous write memory
// for the on-chip regions; the external windows (0xB4-0xDF in
// FLASH_MODE, and 0xE0-0xEF always) hand off to qspi_shared_engine and
// stall the core on `ready` for as many cycles as the SPI transaction
// needs.

`default_nettype none

module mem #(
    parameter ROM_BYTES      = 176,
    parameter RAM_BASE       = 8'hB0,
    parameter RAM_BYTES      = 48,
    parameter LOAD_BASE      = 8'hB4,   // start of the FLASH_MODE-redirectable sub-range
    parameter EXT_PSRAM_BASE = 8'hE0,
    parameter EXT_PSRAM_BYTES= 16
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire [7:0]  addr,       // byte address
    input  wire [31:0] wdata,
    input  wire [1:0]  size,       // 0=byte, 1=half, 2=word
    input  wire        we,
    input  wire        valid,      // held high by the core for the whole access
    output wire        ready,      // 1 whenever no external transaction is
                                   // in flight -- on-chip accesses always
                                   // see this high immediately (same 1-cycle
                                   // timing as before this port existed)
    output reg  [31:0] rdata,

    input  wire [7:0]  gpio_in,    // ui_in, mapped at 0xF4 -- also the
                                   // bootloader's bit-bang input
    output reg  [7:0]  gpio_out,   // uo_out, mapped at 0xF0

    // Tiny Tapeout QSPI Pmod pins (single-line mode). CS0/flash backs
    // the FLASH_MODE-redirected 0xB4-0xDF window; CS1/psram (RAM A)
    // backs the 0xE0-0xEF window by default (and is what the boot
    // ROM's self-test probes); CS2/psram (RAM B) backs that SAME
    // 0xE0-0xEF window instead, whenever PSRAM_BANK (0xF1) is set --
    // see PSRAM_BANK below.
    output wire        qspi_cs0,   // flash CS
    output wire        qspi_cs1,   // psram "RAM A" CS
    output wire        qspi_cs2,   // psram "RAM B" CS
    output wire        qspi_sck,
    output wire        qspi_mosi,
    input  wire        qspi_miso,

    // Timer/PWM peripherals, ported from AgilA8's a8_peripherals.v --
    // see header above for the register map. pwm_out/pin_mux_out are
    // muxed onto uo_out[7] by the top level (along with the core's
    // `halted` signal, wired directly core-to-top), gated by PIN_MUX
    // (0xFA).
    output wire        pwm_out,
    output wire [1:0]  pin_mux_out
);

    // ---------------------------------------------------------------
    // Boot ROM: fixed self-test + demo/listen loop + bootloader, one
    // 32-bit WORD per case arm (addr[7:2]-indexed), little-endian.
    // Generated by tools/build_boot_rom.py -- regenerate that and
    // re-copy its output here if the boot ROM routine changes; don't
    // hand-edit the case statement.
    //
    // Indexed by word, not byte: a case-statement-in-a-function like
    // this is the standard portable way to describe fixed combinational
    // ROM for ASIC synthesis (a `reg` array with an `initial` isn't
    // reliably synthesizable as permanent logic the way it is for FPGA
    // BRAM), but each instantiation of the case costs real area, and an
    // earlier version instantiated it 4 TIMES per access -- once per
    // byte lane, via `rom_byte(addr)`, `rom_byte(addr+1)`, etc, each
    // with its own adder and its own full ~176-entry decode. Reading
    // one 32-bit word per lookup instead of one byte cuts the case to
    // 1/4 the arms (176 bytes -> 44 words) *and* cuts the number of
    // instantiations from 4 down to 2 (below), which is roughly an
    // order-of-magnitude reduction in the comparator/mux logic this
    // ROM synthesizes to -- confirmed with a generic yosys synth run.
    // ---------------------------------------------------------------
    function [31:0] rom_word_at;
        input [5:0] widx;
        begin
            case (widx)
                6'd0: rom_word_at = 32'h0a500113;
                6'd1: rom_word_at = 32'h0e200023;
                6'd2: rom_word_at = 32'h0e004303;
                6'd3: rom_word_at = 32'h00000413;
                6'd4: rom_word_at = 32'h00230463;
                6'd5: rom_word_at = 32'h08000413;
                6'd6: rom_word_at = 32'h00000493;
                6'd7: rom_word_at = 32'h0f402103;
                6'd8: rom_word_at = 32'h00417113;
                6'd9: rom_word_at = 32'h02011263;
                6'd10: rom_word_at = 32'h00148493;
                6'd11: rom_word_at = 32'h00f4f193;
                6'd12: rom_word_at = 32'h00346133;
                6'd13: rom_word_at = 32'h0e202823;
                6'd14: rom_word_at = 32'h0094d193;
                6'd15: rom_word_at = 32'hfe0180e3;
                6'd16: rom_word_at = 32'h0e002c23;
                6'd17: rom_word_at = 32'h0280006f;
                6'd18: rom_word_at = 32'h028000ef;
                6'd19: rom_word_at = 32'h00030233;
                6'd20: rom_word_at = 32'h0b400293;
                6'd21: rom_word_at = 32'h00020c63;
                6'd22: rom_word_at = 32'h018000ef;
                6'd23: rom_word_at = 32'h00628023;
                6'd24: rom_word_at = 32'h00128293;
                6'd25: rom_word_at = 32'hfff20213;
                6'd26: rom_word_at = 32'hfedff06f;
                6'd27: rom_word_at = 32'h0480006f;
                6'd28: rom_word_at = 32'h00000313;
                6'd29: rom_word_at = 32'h00000393;
                6'd30: rom_word_at = 32'h0f402103;
                6'd31: rom_word_at = 32'h00217193;
                6'd32: rom_word_at = 32'hfe018ce3;
                6'd33: rom_word_at = 32'h00117113;
                6'd34: rom_word_at = 32'h00131313;
                6'd35: rom_word_at = 32'h00010463;
                6'd36: rom_word_at = 32'h00136313;
                6'd37: rom_word_at = 32'h0f402103;
                6'd38: rom_word_at = 32'h00217113;
                6'd39: rom_word_at = 32'hfe011ce3;
                6'd40: rom_word_at = 32'h00138393;
                6'd41: rom_word_at = 32'h00800193;
                6'd42: rom_word_at = 32'hfc33c8e3;
                6'd43: rom_word_at = 32'h00008067;

                default: rom_word_at = 32'h0; // unused ROM space, never fetched
            endcase
        end
    endfunction

    // Byte/half accesses can straddle a word boundary at any address
    // (per the header: "Byte/half accesses are supported at any
    // address within a region"), so fetch the word containing `addr`
    // plus the next word, and byte-select the needed 4 bytes out of
    // that 64-bit pair with a dynamic part-select -- equivalent to the
    // old per-byte-call result for every alignment, but built from just
    // two word lookups instead of four byte lookups.
    wire [31:0] rom_w0   = rom_word_at(addr[7:2]);
    wire [31:0] rom_w1   = rom_word_at(addr[7:2] + 6'd1);
    wire [63:0] rom_pair = {rom_w1, rom_w0};
    wire [31:0] rom_word = rom_pair[(addr[1:0] * 8) +: 32];

    // ---------------------------------------------------------------
    // RAM: RAM_BYTES bytes (default 48) at RAM_BASE (default 0xB0),
    // flip-flop backed. 0xB0-0xB3 is plain scratch; LOAD_BASE-and-up
    // (0xB4-0xDF) is the bootloader's load target AND, once running,
    // the CPU's own fetch/data window -- unless FLASH_MODE has
    // redirected reads of that sub-range to external flash (below).
    //
    // Stored as RAM_BYTES/4 32-bit WORDS, not RAM_BYTES individual
    // bytes -- an earlier version used a flat `reg [7:0] ram [0:47]`
    // byte array and read/wrote it through 4 independently-addressed
    // lanes (ram_addr, +1, +2, +3) every access, each a full dynamic
    // 48-entry array reference. Unlike the ROM fix above (a read-only
    // *constant* lookup, where logic optimization can collapse a lot
    // of the redundancy across lanes), a RAM read/write mux selects
    // among *variable* register values, which doesn't compress the
    // same way -- isolating just this module's old read+write logic
    // in a generic yosys synth measured ~3.3k cells (2.3k of them
    // muxes) for what's logically a 48-byte register file, bigger
    // than the ROM's own footprint. Storing words and reading/writing
    // through the same two-word dynamic part-select trick as the ROM
    // (below) cuts the array depth 4x (48 -> 12) and the number of
    // per-access dynamic array references from 4 down to 1 or 2.
    //
    // Word writes (SW) are handled as a single aligned word store, per
    // the header's documented "word accesses must be 4-byte aligned"
    // contract. Byte/half writes (SB/SH) are still supported at any
    // address, including a half-word that straddles a word boundary
    // (ram_byte_off==3) -- split explicitly into the two words it
    // touches rather than relying on 4 independent byte lanes.
    // ---------------------------------------------------------------
    localparam NWORDS = RAM_BYTES / 4;

    // `mem2reg` tells Yosys up front to treat this as individual
    // flip-flops rather than attempting memory inference first and
    // then falling back -- avoids a "Replacing memory \ram_words with
    // list of registers" lint warning for what was always going to
    // end up as plain DFFs anyway at this size (11 words).
    (* mem2reg *) reg [31:0] ram_words [0:NWORDS-1];
    integer i;

    // `ifndef SYNTHESIS` (which Yosys and other synthesis tools define
    // automatically) is the portable, standards-compliant replacement
    // for the old `synthesis translate_off/on` pragma pair -- same
    // "simulation-only" effect, no lint warning about it.
`ifndef SYNTHESIS
    initial for (i = 0; i < NWORDS; i = i + 1) ram_words[i] = 32'h0;
`endif

    // NWORDS is 12, so a 4-bit index is exactly what's needed (covers
    // 0-15); ram_addr is always < RAM_BYTES(48) whenever these are
    // actually used (gated by in_ram/in_ram_range downstream), so
    // this never actually indexes past entry 11 in practice -- narrows
    // away a WIDTHTRUNC warning (array[11:0] only needs a 4-bit index)
    // along with the UNUSEDSIGNAL warning a wider index's unused top
    // bits would otherwise produce.
    wire [3:0]  ram_widx0    = ram_addr[5:2];
    wire [3:0]  ram_widx1    = ram_addr[5:2] + 4'd1;
    wire [1:0]  ram_byte_off = ram_addr[1:0];
    wire [63:0] ram_pair     = {ram_words[ram_widx1], ram_words[ram_widx0]};

    // ---------------------------------------------------------------
    // FLASH_MODE: write-any-value-to-set, no readback, sticky until
    // reset. Never touched by the boot ROM itself -- opt-in for
    // whatever gets bootloaded (see header).
    //
    // FLASH_PAGE: 8-bit page number, write-any-value-SETS-it (unlike
    // FLASH_MODE, the actual written value matters here), readable,
    // resets to 0, sticky until changed or reset. Selects which
    // WINDOW_BYTES-sized slice of the flash chip's own (much larger)
    // address space the fixed LOAD_BASE-sized chip-address window
    // currently maps to -- see "Bank-switched flash execution" below
    // for why this exists and how a program actually uses it. Reset
    // value 0 means an un-paged program (one that never touches
    // FLASH_PAGE) sees exactly the same page-0-only behavior as
    // before this register existed -- fully backward compatible.
    // ---------------------------------------------------------------
    reg       flash_mode;
    reg [7:0] flash_page;

    // PSRAM_BANK: plain read/write register, resets to 0 (RAM A) -- see
    // header. Only bit 0 is meaningful; kept as a full byte register
    // (rather than a bare 1-bit reg) so the read path can return it the
    // same way every other byte-wide register here does.
    reg       psram_bank;

    // QSPI_CTRL: plain read/write register, resets to 2'd3 (the
    // slowest of the four settings, sys_clk/128) -- see "Variable SPI
    // clock divider" below. Only bits[1:0] are meaningful.
    reg [1:0] qspi_div_sel;

    // SPI_DATA's persistent last-received-byte latch -- see "Generic
    // SPI peripheral" below for why this exists (a plain read must
    // return this without re-triggering any hardware transfer, ported
    // from AgilA8's spi_ctrl.v/a8_peripherals.v spi_last_rx). Latched
    // straight from ext_rdata whenever a SPI_DATA *write* transaction
    // (the only kind that actually reaches the engine -- see
    // in_spi_write below) completes.
    reg [7:0] spi_last_rx;

    // ---------------------------------------------------------------
    // Timer + PWM, ported from AgilA8's a8_peripherals.v (same bit
    // layout/behavior, see header above for the register map). Both
    // are plain free-running counters with no interaction with the
    // ext-memory/`ready` machinery -- they're read/written the same
    // single-cycle way FLASH_MODE/FLASH_PAGE/PSRAM_BANK already are.
    // ---------------------------------------------------------------
    reg [15:0] timer_cnt;
    reg        timer_enable;
    reg        timer_overflow;

    reg [7:0]  pwm_counter;
    reg [7:0]  pwm_duty;
    reg        pwm_enable;
    reg [1:0]  pin_mux;    // 00=LED_OUT[7], 01=pwm_out, 10=halted, 11=reserved(LED)

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            timer_cnt      <= 16'h0000;
            timer_enable   <= 1'b0;
            timer_overflow <= 1'b0;
        end else begin
            if (valid && we && addr == 8'hF5) begin
                timer_enable <= wdata[0];
                if (wdata[1])
                    timer_cnt <= 16'h0000;
            end else if (timer_enable) begin
                timer_cnt <= timer_cnt + 16'd1;
                if (timer_cnt == 16'hFFFF)
                    timer_overflow <= 1'b1;
            end

            if (valid && we && addr == 8'hF6)
                timer_overflow <= 1'b0;   // write-any-value-to-clear
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pwm_counter <= 8'h00;
            pwm_duty    <= 8'h00;
            pwm_enable  <= 1'b0;
            pin_mux     <= 2'b00;
        end else begin
            pwm_counter <= pwm_counter + 8'd1;

            if (valid && we && addr == 8'hF7)
                pwm_duty <= wdata[7:0];
            if (valid && we && addr == 8'hF9)
                pwm_enable <= wdata[0];
            if (valid && we && addr == 8'hFA)
                pin_mux <= wdata[1:0];
        end
    end

    assign pwm_out = pwm_enable &&
                      ((pwm_duty == 8'hFF) || (pwm_counter < pwm_duty));
    assign pin_mux_out = pin_mux;

    wire in_rom        = (addr < ROM_BYTES);
    wire in_ram_range  = (addr >= RAM_BASE) && (addr < (RAM_BASE + RAM_BYTES));
    wire in_load_range = (addr >= LOAD_BASE) && (addr < (RAM_BASE + RAM_BYTES));
    wire in_ext_flash  = flash_mode && in_load_range;
    wire in_ram        = in_ram_range && !in_ext_flash;
    // Only the low 6 bits of (addr - RAM_BASE) are ever consumed
    // below (ram_widx0/1 need bits[5:2], ram_byte_off needs bits[1:0]).
    // Compute the full 8-bit subtraction first, then take an explicit
    // 6-bit slice of it -- the explicit slice (vs. an implicit
    // width-mismatched assignment) avoids a WIDTHTRUNC warning here
    // while the narrower final wire avoids an UNUSEDSIGNAL warning on
    // bits nothing reads. The 8-bit intermediate itself is
    // intentionally wider than what's consumed (correct wraparound
    // for out-of-range addr needs a full mod-256 subtract, not
    // mod-64), so its own top 2 bits are deliberately unused --
    // suppressed explicitly rather than narrowing the subtraction
    // itself and getting the wrong wraparound.
    /* verilator lint_off UNUSEDSIGNAL */
    wire [7:0] ram_addr_full = addr - RAM_BASE;
    /* verilator lint_on UNUSEDSIGNAL */
    wire [5:0] ram_addr = ram_addr_full[5:0];

    // ---------------------------------------------------------------
    // External windows via qspi_shared_engine: the LOAD_BASE sub-range
    // when FLASH_MODE is set (CS0/flash), the PSRAM window (CS1/psram)
    // always, and SPI_DATA writes (CS2, generic peripheral -- see
    // "Generic SPI peripheral" below). Only one is ever selected for a
    // given access, and the CPU only ever has one access outstanding
    // at a time (mem_valid is never asserted for two different
    // addresses in the same cycle), so a single shared request bus is
    // safe -- same reasoning qspi_shared_engine's own header
    // documents.
    // ---------------------------------------------------------------
    wire in_ext_psram = (addr >= EXT_PSRAM_BASE) && (addr < (EXT_PSRAM_BASE + EXT_PSRAM_BYTES));
    // Only a WRITE to SPI_DATA reaches the engine -- a plain read
    // returns spi_last_rx directly (see the read path below), no
    // hardware transfer, matching AgilA8's spi_ctrl.v exactly. `we`
    // here is `valid`-independent by design (same pattern in_ext_flash
    // already uses above); in_ext itself is only ever consulted where
    // `valid` also gates it (ext_req_valid, ready), same as always.
    wire in_spi_write = (addr == 8'hFD) && we;
    wire in_ext       = in_ext_flash || in_ext_psram || in_spi_write;

    // 0=generic SPI(CS2) 1=flash(CS0) 2=psram RAM A(CS1) 3=psram RAM
    // B(CS2) -- PSRAM_BANK picks between the last two; flash and
    // SPI_DATA always win their own slots since in_ext_flash,
    // in_spi_write, and in_ext_psram are mutually exclusive by address
    // range/decode (see in_ram/in_ext_flash above and in_spi_write's
    // own addr==0xFD check).
    wire [1:0]  req_dev  = in_ext_flash ? 2'd1 : in_spi_write ? 2'd0 : (psram_bank ? 2'd3 : 2'd2);

    // ---------------------------------------------------------------
    // Bank-switched flash execution
    // ---------------------------------------------------------------
    // The chip-address window that FLASH_MODE redirects is fixed --
    // LOAD_BASE through (RAM_BASE+RAM_BYTES-1), WINDOW_BYTES wide --
    // and always will be; that's baked into the 8-bit unified address
    // bus and isn't changing. But the flash CHIP behind it has its own
    // much larger 24-bit address space, and FLASH_PAGE lets a running
    // program pick which WINDOW_BYTES-sized slice of *that* currently
    // shows up at the fixed chip-address window: ext_addr becomes
    // flash_page*WINDOW_BYTES + (addr-LOAD_BASE) instead of just
    // (addr-LOAD_BASE). WINDOW_BYTES*256 pages = up to ~11KB of flash
    // reachable this way with an 8-bit page register, comfortably past
    // what a single 44-byte window could ever run on its own.
    //
    // This does NOT make flash a flat linear address space the CPU can
    // just walk through, though -- switching pages only changes what's
    // fetched from the SAME fixed chip addresses going forward; PC
    // still physically increments through LOAD_BASE..(RAM_BASE+
    // RAM_BYTES-1) and then off the end into the PSRAM window
    // regardless of FLASH_PAGE. A page-switch has to end with an
    // explicit jump back to LOAD_BASE, not just fall through -- and
    // that jump runs into the exact same same-cycle-redirect hazard
    // documented in tools/build_flash_handoff_stub.py's "Why flash
    // byte 0 is dead": FLASH_PAGE takes effect for the very next
    // fetch, which is wherever in the (now new) page the jump
    // instruction itself happens to be sitting -- not fetched from
    // where the programmer wrote it in the OLD page. tools/
    // asm_pineapple.py's PagedAsm handles this by reserving the
    // window's last word as an identical "JAL LOAD_BASE" in every
    // single page, so it doesn't matter which page's copy of that word
    // actually ends up executing after a switch -- see that class's
    // own docstring for the full page layout. Don't hand-roll paged
    // flash programs without it.
    localparam WINDOW_BYTES = (RAM_BASE + RAM_BYTES) - LOAD_BASE;

    // ---------------------------------------------------------------
    // Generic SPI peripheral
    // ---------------------------------------------------------------
    // Ported from AgilA8's spi_ctrl.v/qspi_shared_engine.v CS2 owner --
    // a raw 8-bit SPI transfer with no command/address framing at all,
    // for talking to whatever non-flash/PSRAM SPI device a board
    // happens to have wired to CS2 (an ADC, another MCU, an LCD
    // controller not already covered by a dedicated driver, etc).
    // SPI_DATA (0xFD) is the whole interface: an SB write clocks that
    // byte out MOSI-first and captures MISO's response in the same 8
    // clocks into spi_last_rx; an LBU read of the same address returns
    // spi_last_rx immediately, without clocking anything -- so a
    // multi-byte exchange with a real device is a sequence of SB-then-
    // LBU pairs, not one write followed by however many free reads the
    // device might want to offer.
    //
    // Shares CS2 with PSRAM "RAM B" (see PSRAM_BANK above) -- NOT a
    // separate pin. The stock Tiny Tapeout QSPI Pmod wires CS2 straight
    // to a second, populated PSRAM chip; reaching a *different* device
    // on that pin needs the same board-level trace cut AgilA8's own
    // CS2 has always required (there's no spare CS-capable pin on the
    // board otherwise -- see qspi_shared_engine.v's header for the
    // full reasoning). A program should only ever use one of
    // PSRAM_BANK=1 or SPI_DATA, never both, depending on what's
    // actually populated on its particular board -- this RTL doesn't
    // arbitrate between them, the same way it never has for AgilA8's
    // CS2 either.
    //

    wire [23:0] flash_page_base = flash_page * WINDOW_BYTES; // constant multiply, synthesizes as a couple of adders
    // Generic SPI (in_spi_write): req_addr is unused by the engine for
    // req_dev==2'd0 (no cmd/addr framing at all -- see
    // qspi_shared_engine.v's ST_IDLE), so any well-defined value is
    // fine here; 24'h0 keeps this an honest "don't-care, not garbage".
    wire [23:0] ext_addr = in_ext_flash
        ? (flash_page_base + {16'h0, (addr - LOAD_BASE)})
        : in_spi_write
            ? 24'h0
            : {16'h0, (addr - EXT_PSRAM_BASE)};

    // Flash is read-only from this port -- real NOR flash needs an
    // erase/program sequence a plain 0x02 command can't provide, so
    // writes to the FLASH_MODE-redirected sub-range are dropped (see
    // the write path below), and the request to the engine is never
    // issued as a write for that case either.
    wire        ext_req_we    = we && !in_ext_flash;
    wire        ext_req_valid = valid && in_ext;
    wire [31:0] ext_rdata;
    wire        ext_ready;

    // 1 whenever no genuine external transaction is outstanding this
    // cycle -- preserves the original single-cycle response for every
    // on-chip address, and only ever actually waits on ext_ready when
    // this access is both `valid` and inside an external window.
    assign ready = ext_req_valid ? ext_ready : 1'b1;

    qspi_shared_engine u_qspi (
        .clk       (clk),
        .rst_n     (rst_n),
        .req_valid (ext_req_valid),
        .req_we    (ext_req_we),
        .req_dev   (req_dev),
        .req_addr  (ext_addr),
        .req_wdata (wdata),
        .req_size  (size),
        .req_div_sel (qspi_div_sel),
        .req_rdata (ext_rdata),
        .req_ready (ext_ready),
        .pin_cs0   (qspi_cs0),
        .pin_cs1   (qspi_cs1),
        .pin_cs2   (qspi_cs2),
        .pin_sck   (qspi_sck),
        .pin_mosi  (qspi_mosi),
        .pin_miso  (qspi_miso)
    );

    // ---------------------------------------------------------------
    // Read path
    // ---------------------------------------------------------------
    always @(*) begin
        if (in_rom) begin
            rdata = rom_word;
        end else if (in_ram) begin
            rdata = ram_pair[(ram_byte_off * 8) +: 32];
        end else if (in_ext) begin
            rdata = ext_rdata; // only meaningful once `ready` has pulsed -- see header
        end else if (addr == 8'hF0) begin
            rdata = {24'b0, gpio_out};
        end else if (addr == 8'hF1) begin
            rdata = {31'b0, psram_bank};
        end else if (addr == 8'hF2) begin
            rdata = {24'b0, timer_cnt[7:0]};
        end else if (addr == 8'hF3) begin
            rdata = {24'b0, timer_cnt[15:8]};
        end else if (addr == 8'hF4) begin
            rdata = {24'b0, gpio_in};
        end else if (addr == 8'hF5) begin
            rdata = {30'b0, 1'b0, timer_enable};
        end else if (addr == 8'hF6) begin
            rdata = {31'b0, timer_overflow};
        end else if (addr == 8'hF7) begin
            rdata = {24'b0, pwm_duty};
        end else if (addr == 8'hF9) begin
            rdata = {31'b0, pwm_enable};
        end else if (addr == 8'hFA) begin
            rdata = {30'b0, pin_mux};
        end else if (addr == 8'hFB) begin
            rdata = {30'b0, qspi_div_sel};
        end else if (addr == 8'hFC) begin
            rdata = {24'b0, flash_page};
        end else if (addr == 8'hFD) begin
            // Plain read (we=0, so in_spi_write/in_ext are both false
            // for this access -- the `in_ext` branch above never fires
            // for a SPI_DATA read): return the last byte a SPI_DATA
            // WRITE actually clocked in, no hardware transfer, same
            // single-cycle response every other register on this bus
            // gets. See spi_last_rx's declaration and latch for why.
            rdata = {24'b0, spi_last_rx};
        end else begin
            rdata = 32'h0;
        end
    end

    // ---------------------------------------------------------------
    // Write path (synchronous)
    // ---------------------------------------------------------------
    // spi_last_rx used to be updated by a second, sibling top-level
    // `if (rst_n && ext_ready && in_spi_write) ...` statement placed
    // AFTER this block's main `if (!rst_n) ... else if (we) ...`
    // chain, rather than nested inside it. That's valid Verilog and
    // simulates correctly (confirmed against the standalone
    // testbenches before this fix), but it made this whole process
    // unsynthesizable: Yosys's proc_dff pass errored with "Multiple
    // edge sensitive events found for this signal", reported against
    // `gpio_out` specifically (the first signal driven in this
    // process, in source order) even though the actual structural
    // ambiguity came from spi_last_rx's second, disconnected top-level
    // `if`. Reproduced and confirmed fixed with
    // `yosys -p "read_verilog -sv mem.v; hierarchy -top mem; proc"`.
    // Nesting spi_last_rx's update inside the SAME `else` branch as
    // everything else (as a sibling `if`, not a second top-level one)
    // gives Yosys a single unified sync tree for the whole process,
    // which resolves it -- and also means `rst_n &&` in the guard is
    // now redundant (the `else` branch already only runs when
    // rst_n==1) and has been dropped.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gpio_out   <= 8'h00;
            flash_mode <= 1'b0;
            flash_page <= 8'h00;
            psram_bank <= 1'b0;   // reset default = RAM A, matches every
                                   // pre-CS2 revision's behavior
            qspi_div_sel <= 2'd3; // reset default = slowest (sys_clk/128),
                                   // matches AgilA8's own reset-safe default
            spi_last_rx  <= 8'h00;
        end else begin
            if (we) begin
                if (in_ram_range && !in_ext_flash) begin
                    case (size)
                        2'd0: begin // SB -- always fits in one word, no crossing possible
                            ram_words[ram_widx0][(ram_byte_off * 8) +: 8] <= wdata[7:0];
                        end
                        2'd1: begin // SH -- may straddle a word boundary
                            if (ram_byte_off == 2'd3) begin
                                ram_words[ram_widx0][31:24] <= wdata[7:0];
                                ram_words[ram_widx1][7:0]   <= wdata[15:8];
                            end else begin
                                ram_words[ram_widx0][(ram_byte_off * 8) +: 16] <= wdata[15:0];
                            end
                        end
                        default: begin // SW -- documented to be 4-byte aligned
                            ram_words[ram_widx0] <= wdata;
                        end
                    endcase
                end else if (addr == 8'hF0) begin
                    gpio_out <= wdata[7:0];
                end else if (addr == 8'hF1) begin
                    psram_bank <= wdata[0];   // 0=RAM A(CS1) 1=RAM B(CS2)
                end else if (addr == 8'hF8) begin
                    flash_mode <= 1'b1;   // write-any-value-to-set, sticky until reset
                end else if (addr == 8'hFB) begin
                    qspi_div_sel <= wdata[1:0];
                end else if (addr == 8'hFC) begin
                    flash_page <= wdata[7:0];   // the written value IS the new page, unlike FLASH_MODE
                end
                // 0xFD (SPI_DATA) is deliberately NOT handled in this
                // if/else-if chain -- unlike every other register here,
                // a SPI_DATA write doesn't complete this same cycle; it
                // goes through in_spi_write/qspi_shared_engine instead
                // (see the instantiation above) and takes multiple cycles,
                // same as any other external transaction. See spi_last_rx's
                // latch just below.
            end

            // spi_last_rx: updated independently of the `we`-gated chain
            // above, because it fires on ext_ready, which pulses several
            // cycles AFTER the store that requested it, not on the same
            // edge `we` was sampled. `in_spi_write` is still correctly
            // asserted on that later cycle -- addr/we/valid are all held
            // constant by the core's own wait-state protocol (see
            // rv32i_core.v's ST_MEM_WAIT) for the whole transaction, only
            // clearing the SAME cycle `ready` (here, `ext_ready`) pulses,
            // not before -- see qspi_shared_engine.v's ST_POST comment
            // for the matching reasoning on the engine's own side of
            // this race.
            if (ext_ready && in_spi_write)
                spi_last_rx <= ext_rdata[7:0];
        end
    end

endmodule

// ==== qspi_shared_engine.v ====
// qspi_shared_engine.v -- minimal single-line SPI master shared between
// external flash (CS0), PSRAM "RAM A" (CS1), PSRAM "RAM B" (CS2), and a
// generic SPI peripheral (also CS2) on the Tiny Tapeout QSPI Pmod.
//
// RAM B uses the exact same 0x03/0x02 command protocol as RAM A -- on
// the stock QSPI Pmod board, CS2 is already wired directly to a second,
// populated PSRAM chip (see mole99/qspi-pmod), so unlike AgilA8's CS2
// (a generic-purpose SPI front-end that needs a board trace cut before
// it can reach anything other than that chip), no board modification
// is needed here at all -- RAM B is reachable out of the box, with the
// same read/write command set RAM A already uses. mem.v picks which of
// RAM A/RAM B backs its one external PSRAM window via req_dev.
//
// GENERIC SPI PERIPHERAL, ALSO ON CS2: ported from AgilA8's third SPI
// front-end (its own spi_ctrl.v / qspi_shared_engine.v CS2 owner) --
// req_dev==2'd0 (previously unused/reserved), a raw 8-bit byte shifted
// out MOSI-first with no command/address framing at all, unlike flash/
// PSRAM/RAM B's fixed 0x02/0x03 protocol. This is the SAME physical
// CS2 pin RAM B uses, not a separate one -- there is no spare CS-
// capable pin on the stock QSPI Pmod (confirmed against the board's
// own schematic docs: uio[4]/uio[5] (SD2/SD3) are the flash chip's
// WP/HOLD lines, not general-purpose pins; the only way to free a CS
// line is the board's own documented per-chip trace-cut, same
// mechanism AgilA8's CS2 already depends on). So CS2 here is
// mutually exclusive between RAM B and this generic peripheral at the
// BOARD level, decided by which physical device is actually wired
// there (the stock RAM B chip, unmodified; or an external device,
// after cutting RAM B's trace) -- not something this RTL arbitrates,
// exactly like AgilA8's own CS2 was always board-modification-gated.
// A program should only ever use PSRAM_BANK=1 (RAM B) or the generic
// peripheral (SPI_DATA, mem.v's 0xFD), never both, depending on what's
// actually populated on its particular board.
//
// Deliberately uses only plain single-line SPI (standard 0x03 READ /
// 0x02 WRITE commands, 24-bit address), NOT flash's continuous-read
// mode or PSRAM's QPI mode -- both need an extra mode-byte/setup
// sequence that's easy to get subtly wrong without real hardware to
// verify against. Same reasoning AgilA8's shared engine uses.
//
// One requester at a time only: req_valid must be held high for the
// whole transaction and mem.v must guarantee only one device is ever
// selected (see mem.v's req_dev decode) -- there's no arbitration
// logic here because the CPU's own FSM only ever has one outstanding
// access.
//
// SCK is generated at clk/2 (500 kHz at a 1 MHz system clock, 12 MHz at 24 MHz, well
// inside both chips' timing budget), SPI mode 0: MOSI changes on the
// SCK falling edge (held stable through the whole low half), MISO is
// sampled on the SCK rising edge.
//
// *** THIS HAS NOT BEEN VALIDATED AGAINST A REAL FLASH/PSRAM        ***
// *** BEHAVIORAL MODEL YET. Simulate against one (see AgilA8's      ***
// *** test/ directory for the kind of testbench this needs) before  ***
// *** trusting this for tapeout.                                    ***
//
// Variable SPI clock divider, ported from AgilA8's SPI_CTRL clock-
// divider field (sys_clk/2, /8, /32, /128) -- in AgilA8 that field only
// ever gated its own standalone generic SPI peripheral (CS2), never
// flash/PSRAM, which always ran at a fixed HALF_PERIOD_CYCLES=1
// regardless of it. AgilA32 unifies this instead: mem.v's QSPI_CTRL
// register (0xFB) gates every front-end through this ONE shared
// engine -- flash, PSRAM, and now the generic SPI peripheral too --
// rather than giving the generic peripheral a second, separate divider
// field the way AgilA8's own CTRL register did (redundant now that
// this engine's timing is already unified across every owner; see
// mem.v's SPI_DATA register comment for the resulting one-register,
// not two-register, design). QSPI_CTRL resets to 2'd3 (the slowest
// setting, sys_clk/128), matching AgilA8's own reset-safe default, and
// is left there by the boot ROM -- exactly like FLASH_MODE, the boot
// ROM itself never touches QSPI_CTRL either; it's there for whatever
// gets bootloaded (or runs from flash) to speed up once a real
// device's timing is confirmed safe at the slow, safe default.
// `req_div_sel` at 2'd0 reproduces the exact fixed-fast timing this
// engine always ran at before this register existed (bit-for-bit
// identical cycle count per transaction, confirmed in
// test/tb_qspi_clkdiv.v), so nothing downstream needs to change to
// keep running exactly as fast as before -- it just isn't the reset
// default anymore.
//
// Byte-order convention: bytes are transferred in ADDRESS order (the
// byte at req_addr goes out first, then req_addr+1, etc.), matching
// how a real flash/PSRAM auto-increments its own address on
// consecutive clocked bytes after the address phase. Combined with
// this project's little-endian convention (wdata[7:0]/rdata[7:0] is
// always the byte at the lowest address), the first byte transferred
// is wdata[7:0] on a write and becomes rdata[7:0] on a read. Because
// the command+address phase is a fixed 32 bits but the data phase is
// variable width (8/16/32 bits), the data bytes must sit at the TOP
// of the data field (immediately after the address bits), not at a
// fixed low position -- see build_preload() below, this is the exact
// bug this version fixes relative to an earlier draft. (Doesn't apply
// to the generic SPI peripheral -- that front-end has no command/
// address phase at all, just a single raw byte.)

`default_nettype none

module qspi_shared_engine (
    input  wire        clk,
    input  wire        rst_n,

    // request interface (mem.v side)
    input  wire        req_valid,   // held high for the whole transaction
    input  wire        req_we,      // 0 = read, 1 = write
    input  wire [1:0]  req_dev,     // 2'd0 = generic SPI peripheral (CS2, raw
                                     // byte, no cmd/addr framing), 2'd1 =
                                     // flash (CS0), 2'd2 = psram RAM A (CS1),
                                     // 2'd3 = psram RAM B (CS2)
    input  wire [23:0] req_addr,    // byte address within the selected device
    input  wire [31:0] req_wdata,
    input  wire [1:0]  req_size,    // 0=byte 1=half 2=word (same as mem.v's `size`)
    input  wire [1:0]  req_div_sel, // clock divider -- see "Variable SPI clock
                                     // divider" below. Sampled once per
                                     // transaction (ST_IDLE, at accept time),
                                     // so a runtime change never corrupts a
                                     // transfer already in flight.
    output reg  [31:0] req_rdata,
    output reg         req_ready,   // pulses high for exactly 1 cycle when done

    // Pmod pins (subset used in single-line mode)
    output reg         pin_cs0,     // flash CS, active low
    output reg         pin_cs1,     // psram "RAM A" CS, active low
    output reg         pin_cs2,     // psram "RAM B" CS, active low
    output reg         pin_sck,
    output reg         pin_mosi,    // SD0, engine-driven
    input  wire        pin_miso     // SD1, engine-sampled
);

    localparam [7:0] CMD_READ  = 8'h03;
    localparam [7:0] CMD_WRITE = 8'h02;

    // Builds the full 64-bit shift preload: {CMD(8), ADDR(24), DATA(32)}.
    // Only the top (32 + nbytes*8) bits of this ever actually get
    // shifted out, so the data field is packed against the top of its
    // 32-bit region (right after the address), not against the bottom.
    // NOT used for the generic SPI peripheral (req_dev==2'd0) -- that
    // front-end has no cmd/addr phase at all, see ST_IDLE below, which
    // left-justifies the raw byte into sreg's top 8 bits directly
    // instead of calling this function.
    // Declared `automatic` deliberately: Yosys's proc_dff pass turns a
    // plain (non-automatic) function's locals into module-scope static
    // regs, and calling such a function only on ONE side of a ternary
    // inside a clocked non-blocking assignment (see ST_IDLE's `sreg <=
    // (req_dev==2'd0) ? ... : build_preload(...)` below, added by the
    // generic-SPI-peripheral change) makes it ambiguous, per call site,
    // whether that static storage should behave as a register or as
    // plain combinational logic -- Yosys reports this as "Multiple edge
    // sensitive events found for this signal" on the function's `addr`
    // input specifically (reproduced with `yosys -p "... proc"` against
    // this file). `automatic` gives the function's locals per-call
    // (stack-like) storage instead of shared static storage, which
    // removes the ambiguity Yosys was tripping on. half_period_for()
    // below doesn't need this -- it's always called unconditionally (no
    // ternary), never from a branch, which apparently sidesteps the
    // issue -- but it's marked `automatic` too for consistency, so neither
    // function's synthesizability depends on how/where it happens to be
    // called from in the future.
    function automatic [63:0] build_preload;
        input        we;
        input [1:0]  size;
        input [23:0] addr;
        input [31:0] wd;
        reg [31:0] data_field;
        begin
            if (!we) begin
                data_field = 32'h0; // don't-care during a read's data phase
            end else begin
                case (size)
                    2'd0:    data_field = {wd[7:0], 24'h0};
                    2'd1:    data_field = {wd[7:0], wd[15:8], 16'h0};
                    default: data_field = {wd[7:0], wd[15:8], wd[23:16], wd[31:24]};
                endcase
            end
            build_preload = {(we ? CMD_WRITE : CMD_READ), addr, data_field};
        end
    endfunction

    // total bits in this transaction: 8 (cmd) + 24 (addr) + data bits
    reg  [6:0] nbits_total;
    reg  [6:0] bits_done;

    // half_period_for(): req_div_sel -> half-SCK-period length in clk
    // cycles. Same 1/4/16/64 encoding AgilA8's own spi_half_period
    // uses (see that module's qspi_shared_engine.v) -- full SCK period
    // is 2x this, so 1/4/16/64 here means SCK = clk/2, clk/8, clk/32,
    // clk/128, exactly the four settings named in the porting roadmap.
    function automatic [7:0] half_period_for;
        input [1:0] sel;
        begin
            case (sel)
                2'd0:    half_period_for = 8'd1;  // fastest -- this
                                                    // engine's original,
                                                    // only-ever speed
                                                    // before this register
                2'd1:    half_period_for = 8'd4;
                2'd2:    half_period_for = 8'd16;
                default: half_period_for = 8'd64; // slowest, reset default
            endcase
        end
    endfunction

    // Latched once per transaction (ST_IDLE, at accept time) into
    // half_period_r -- see req_div_sel's port comment above for why:
    // a runtime QSPI_CTRL write mid-transfer must not change the
    // timing of a transfer already in flight. div_cnt counts clk
    // cycles within the current half-phase; a half-phase (LO or HI)
    // ends when div_cnt reaches half_period_r-1.
    reg [7:0] half_period_r;
    reg [7:0] div_cnt;

    // One big shift register: MSB shifted out on pin_mosi, new bit
    // from pin_miso shifted in at the bottom every bit. After the
    // whole transaction, the low `data_bits` bits hold whatever was
    // clocked in during the data phase (cmd/addr bits have been
    // shifted fully out the top by then).
    reg [63:0] sreg;
    reg [5:0]  data_bits; // nbytes*8 for this transfer

    localparam ST_IDLE     = 3'd0;
    localparam ST_SHIFT_LO = 3'd1; // SCK low half of a bit period
    localparam ST_SHIFT_HI = 3'd2; // SCK high half (sample + shift)
    localparam ST_DONE     = 3'd3;
    localparam ST_POST     = 3'd4; // one-cycle buffer after DONE, before IDLE
                                    // re-checks req_valid -- without this,
                                    // req_ready becomes visible on the exact
                                    // same edge the engine re-enters IDLE, so
                                    // a consumer that hasn't dropped req_valid
                                    // by then causes an immediate spurious
                                    // re-trigger with stale address/data.
                                    // Caught by test/tb_mem_ext.v.

    // Computed unconditionally, combinationally, every cycle -- calling
    // build_preload() itself must never be conditional (e.g. inside a
    // ternary feeding a non-blocking assignment), even after marking it
    // `automatic` above: Yosys's proc_dff pass still errors identically
    // ("Multiple edge sensitive events found for this signal" on the
    // function's own `addr` local), reproduced and confirmed with
    // `yosys -p "... proc"` even with `automatic` in place. Only the
    // SELECTION between this wire and the generic-SPI raw byte may be
    // conditional (see ST_IDLE below) -- exactly mirroring how
    // half_period_for() already gets called unconditionally every
    // ST_IDLE pass and has never hit this error.
    wire [63:0] preload_value = build_preload(req_we, req_size, req_addr, req_wdata);

    reg [2:0] state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= ST_IDLE;
            pin_cs0   <= 1'b1;
            pin_cs1   <= 1'b1;
            pin_cs2   <= 1'b1;
            pin_sck   <= 1'b0;
            pin_mosi  <= 1'b1;
            req_ready <= 1'b0;
            req_rdata <= 32'h0;
            sreg      <= 64'h0;
            half_period_r <= 8'd1;
            div_cnt       <= 8'd0;
        end else begin
            req_ready <= 1'b0; // default: single-cycle pulse only

            case (state)
                ST_IDLE: begin
                    pin_sck <= 1'b0;
                    if (req_valid) begin
                        pin_cs0 <= (req_dev == 2'd1) ? 1'b0 : 1'b1;
                        pin_cs1 <= (req_dev == 2'd2) ? 1'b0 : 1'b1;
                        // RAM B and the generic SPI peripheral share the
                        // same physical CS2 pin (see header) -- either
                        // req_dev asserts it, mutually exclusive by which
                        // device is actually wired there, not by this mux.
                        pin_cs2 <= (req_dev == 2'd3 || req_dev == 2'd0) ? 1'b0 : 1'b1;

                        // Generic SPI (req_dev==2'd0): always exactly one
                        // raw byte, no cmd/addr framing, req_size ignored
                        // (mem.v documents SPI_DATA as byte-only -- see
                        // that register's comment). Every other req_dev:
                        // unchanged 32-bit cmd+addr phase plus req_size-
                        // wide data phase.
                        data_bits   <= (req_dev == 2'd0) ? 6'd8 :
                                       (req_size == 2'd0) ? 6'd8  :
                                       (req_size == 2'd1) ? 6'd16 : 6'd32;
                        nbits_total <= (req_dev == 2'd0) ? 7'd8 : 7'd32 +
                                       ((req_size == 2'd0) ? 7'd8  :
                                        (req_size == 2'd1) ? 7'd16 : 7'd32);
                        bits_done   <= 7'd0;

                        // Generic SPI: left-justify the raw byte into
                        // sreg's top 8 bits directly (same left-justify-
                        // the-payload technique the header describes for
                        // build_preload's data field, just with no cmd/
                        // addr phase in front of it at all) -- nbits_total
                        // = 8 means only these top 8 bits ever get shifted
                        // out, whatever ends up in the rest of sreg is
                        // don't-care.
                        sreg  <= (req_dev == 2'd0) ? {req_wdata[7:0], 56'h0}
                                                    : preload_value;
                        half_period_r <= half_period_for(req_div_sel);
                        div_cnt       <= 8'd0;
                        state <= ST_SHIFT_LO;
                        // pin_mosi is intentionally NOT set here -- ST_SHIFT_LO
                        // (below) sets it from sreg[63] on its very first pass
                        // too, using the preload just written above, so the
                        // first bit gets exactly the same settle time before
                        // its rising edge as every subsequent bit.
                    end
                end

                // Each of ST_SHIFT_LO/ST_SHIFT_HI now lasts half_period_r
                // clk cycles (latched above), not always exactly 1 -- div_cnt
                // counts up through the phase and the phase-ending action
                // (set MOSI / sample MISO+advance) fires on its LAST cycle,
                // not its first, so the signal has already been held stable
                // for the full half-period by the time the opposite edge
                // arrives -- same margin reasoning as the original single-
                // cycle version's own comments, just generalized to more
                // than 1 cycle per phase. At half_period_r=1 (req_div_sel=0)
                // div_cnt's first (and only) value is already its last,
                // so both phases collapse back to exactly 1 cycle each --
                // bit-for-bit the same timing as this engine had before this
                // register existed.
                ST_SHIFT_LO: begin
                    pin_sck  <= 1'b0;
                    if (div_cnt == 8'd0)
                        // Set up MOSI here (SCK low half) so it's stable for a
                        // full half-period before the next rising edge -- doing
                        // this in ST_SHIFT_HI instead (as an earlier version of
                        // this file did) changes MOSI on the SAME edge SCK rises,
                        // a same-edge race that shifts every bit one position
                        // early. Caught by test/tb_qspi_engine.v's bitstream check.
                        pin_mosi <= sreg[63];
                    if (div_cnt == half_period_r - 8'd1) begin
                        div_cnt <= 8'd0;
                        state   <= ST_SHIFT_HI;
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_SHIFT_HI: begin
                    pin_sck <= 1'b1;
                    if (div_cnt == half_period_r - 8'd1) begin
                        sreg    <= {sreg[62:0], pin_miso};
                        div_cnt <= 8'd0;
                        if (bits_done + 7'd1 == nbits_total) begin
                            state <= ST_DONE;
                        end else begin
                            bits_done <= bits_done + 7'd1;
                            state     <= ST_SHIFT_LO;
                        end
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_DONE: begin
                    pin_cs0 <= 1'b1;
                    pin_cs1 <= 1'b1;
                    pin_cs2 <= 1'b1;
                    pin_sck <= 1'b0;
                    // Low `data_bits` bits of sreg = data phase content, in
                    // address order (first byte transferred ends up most
                    // significant within this field). Reverse byte order
                    // here to land back in rdata[7:0]-is-lowest-address form.
                    case (data_bits)
                        6'd8:    req_rdata <= {24'h0, sreg[7:0]};
                        6'd16:   req_rdata <= {16'h0, sreg[7:0], sreg[15:8]};
                        default: req_rdata <= {sreg[7:0], sreg[15:8], sreg[23:16], sreg[31:24]};
                    endcase
                    req_ready <= 1'b1;
                    state     <= ST_POST;
                end

                ST_POST: begin
                    // req_ready has now been visible for a full cycle;
                    // safe to check req_valid again starting next cycle.
                    state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule

// ==== pio.v ====
// pio.v -- programmable I/O block: N state machines sharing one instruction
// memory, plus the host register interface, FIFOs, pin muxing and IRQ flags.
//
// The RV32I host reaches all of this through TWO memory-mapped bytes (the
// CPU's 8-bit address space is otherwise full):
//
//   0xFF  PIO_IDX   (R/W)  bits[6:0] = register index, bit 7 = auto-increment
//   0xFE  PIO_DATA  (R/W)  32-bit access to the register selected by PIO_IDX
//
// Use LW/SW (or SH/LH for 16-bit instruction words) on 0xFE. The core has no
// alignment trap and mem.v-style decoding is by exact address, so a word
// access at 0xFE works even though it is not 4-byte aligned. With the
// auto-increment bit set, every PIO_DATA access steps PIO_IDX by one, so a
// whole program can be streamed into instruction memory with back-to-back
// stores and no index writes in between.
//
// Register index map (PIO_IDX[6:0]):
//   0x00 CTRL      [3:0] SM_ENABLE   [7:4] SM_RESTART (W1, self-clearing)
//                  [11:8] CLKDIV_RESTART (W1)   [15:12] FIFO_CLEAR (W1)
//   0x01 IRQ       [7:0] flags; write 1s to clear
//   0x02 IRQ_FORCE [7:0] write 1s to set flags
//   0x03 FSTAT     RXFULL[3:0] RXEMPTY[11:8] TXFULL[19:16] TXEMPTY[27:24]
//   0x04 PIN_OWN   [9:0] 1 = pin is driven by PIO instead of the CPU/LED logic
//   0x05 SYNC_BYP  [9:0] 1 = bypass the 2-flop input synchroniser for that pin
//   0x06 PINS_IN   [9:0] (read) input pins as the state machines see them
//   0x07 PINS_OUT  (read) [9:0] output values, [25:16] output enables
//   0x08 INFO      (read) [3:0] N_SM  [15:8] IMEM_DEPTH  [23:16] FIFO_DEPTH  [31:24] version
//   0x20-0x3F      instruction memory word 0..31 (16-bit)
//   0x40 + 0x10*n  state machine n registers:
//        +0 CLKDIV    [31:16] int, [15:8] frac (RP2040 layout)
//        +1 EXECCTRL  RP2040 layout: STATUS_N[3:0] STATUS_SEL[4] WRAP_BOTTOM[11:7]
//                     WRAP_TOP[16:12] JMP_PIN[27:24] SIDE_PINDIR[29] SIDE_EN[30]
//                     [31] (read) = a host-forced instruction is still pending
//        +2 SHIFTCTRL AUTOPUSH[16] AUTOPULL[17] IN_SHIFTDIR[18] OUT_SHIFTDIR[19]
//                     PUSH_THRESH[24:20] PULL_THRESH[29:25]
//        +3 PINCTRL   OUT_BASE[3:0] SET_BASE[8:5] SIDESET_BASE[13:10]
//                     IN_BASE[18:15] OUT_COUNT[23:20] SET_COUNT[28:26]
//                     SIDESET_COUNT[31:29]
//        +4 INSTR     (write) execute this 16-bit instruction now
//        +5 ADDR      (read) current program counter
//        +6 TXF       (write) push a word into the TX FIFO
//        +7 RXF       (read) pop a word from the RX FIFO (0 if empty)
//        +8 FLEVEL    (read) TX level[3:0], RX level[7:4]
//
// PIO pin space (4-bit pin numbers, only 0-9 are connected):
//   pin 0-7 : OUT -> uo_out[n] (push-pull, direction ignored)   IN <- ui_in[n]
//   pin 8-9 : true bidirectional pad uio[4], uio[5] (open-drain capable: the
//             PINDIR bit is the real output enable)               IN <- uio_in
// A pin is only driven by PIO once its PIN_OWN bit is set.
//
// Bus-timing notes (see rv32i_core.v): a store presents valid&&we for exactly
// one cycle, so writes take effect on that edge. A load presents valid for one
// cycle but the core samples rdata one cycle *later* (write-back), so the
// side effects of a read (RXF pop, auto-increment) are deliberately delayed
// one cycle (`rd_pend`) so rdata is still the pre-pop value when sampled.

`default_nettype none

module pio #(
    parameter N_SM       = 2,         // 1..4 state machines
    parameter FIFO_LOG2  = 2          // FIFO depth = 2**FIFO_LOG2 words
) (
    input  wire        clk,
    input  wire        rst_n,

    // CPU bus (tapped directly off the core)
    input  wire        valid,
    input  wire        we,
    input  wire [7:0]  addr,
    input  wire [31:0] wdata,
    output reg  [31:0] rdata,
    output wire        sel,           // addr is 0xFE or 0xFF -> use `rdata`

    // pads
    input  wire [9:0]  pins_raw,      // {uio_in[5:4], ui_in[7:0]}
    output wire [9:0]  pin_out,
    output wire [9:0]  pin_dir,
    output wire [9:0]  pin_own
);

    localparam IMEM_DEPTH = 32;
    localparam FDEPTH     = (1 << FIFO_LOG2);
    localparam [7:0] INFO_NSM  = N_SM;
    localparam [7:0] INFO_FD   = FDEPTH;
    localparam [7:0] INFO_IMEM = IMEM_DEPTH;

    // ------------------------------------------------------------------
    // Bus decode
    // ------------------------------------------------------------------
    wire sel_data = (addr == 8'hFE);
    wire sel_idx  = (addr == 8'hFF);
    assign sel    = sel_data | sel_idx;

    wire wr_data = valid &&  we && sel_data;
    wire wr_idx  = valid &&  we && sel_idx;
    wire rd_data = valid && !we && sel_data;

    reg [6:0] idx;
    reg       autoinc;
    reg       rd_pend;

    wire idx_glob = (idx[6:5] == 2'b00);
    wire idx_imem = (idx[6:5] == 2'b01);
    wire idx_sm   = idx[6];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            idx     <= 7'h00;
            autoinc <= 1'b0;
            rd_pend <= 1'b0;
        end else begin
            rd_pend <= rd_data;
            if (wr_idx) begin
                idx     <= wdata[6:0];
                autoinc <= wdata[7];
            end else if (autoinc && (wr_data || rd_pend)) begin
                idx <= idx + 7'd1;
            end
        end
    end

    // ------------------------------------------------------------------
    // Instruction memory (shared). No reset: contents are host-loaded.
    // ------------------------------------------------------------------
    (* mem2reg *) reg [15:0] imem [0:IMEM_DEPTH-1];
`ifndef SYNTHESIS
    integer ii;
    initial for (ii = 0; ii < IMEM_DEPTH; ii = ii + 1) imem[ii] = 16'h0000; // jmp 0
`endif
    always @(posedge clk) begin
        if (wr_data && idx_imem) imem[idx[4:0]] <= wdata[15:0];
    end

    // ------------------------------------------------------------------
    // Global registers
    // ------------------------------------------------------------------
    reg [3:0] sm_en;
    reg [3:0] restart_q, clkdiv_restart_q, fifo_clear_q;
    // Bits [3:2] are only consumed when N_SM > 2 (default N_SM = 2).
    wire _unused_hi_ctrl = &{1'b0, restart_q[3:2], clkdiv_restart_q[3:2], fifo_clear_q[3:2]};
    reg [9:0] own_q, bypass_q;
    reg [7:0] irq_q;

    wire wr_glob = wr_data && idx_glob;
    wire g_ctrl  = wr_glob && (idx[3:0] == 4'h0);
    wire g_irq   = wr_glob && (idx[3:0] == 4'h1);
    wire g_irqf  = wr_glob && (idx[3:0] == 4'h2);
    wire g_own   = wr_glob && (idx[3:0] == 4'h4);
    wire g_byp   = wr_glob && (idx[3:0] == 4'h5);

    wire [7:0] irq_set_all, irq_clr_all;   // OR of the SMs' requests (below)

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sm_en            <= 4'h0;
            restart_q        <= 4'h0;
            clkdiv_restart_q <= 4'h0;
            fifo_clear_q     <= 4'h0;
            own_q            <= 10'h0;
            bypass_q         <= 10'h0;
            irq_q            <= 8'h0;
        end else begin
            // one-cycle pulses
            restart_q        <= g_ctrl ? wdata[7:4]   : 4'h0;
            clkdiv_restart_q <= g_ctrl ? wdata[11:8]  : 4'h0;
            fifo_clear_q     <= g_ctrl ? wdata[15:12] : 4'h0;
            if (g_ctrl) sm_en <= wdata[3:0];
            if (g_own)  own_q <= wdata[9:0];
            if (g_byp)  bypass_q <= wdata[9:0];
            irq_q <= (irq_q & ~(irq_clr_all | (g_irq ? wdata[7:0] : 8'h0)))
                     | irq_set_all | (g_irqf ? wdata[7:0] : 8'h0);
        end
    end

    // ------------------------------------------------------------------
    // Input synchronisers (2 flops per pin, per-pin bypass)
    // ------------------------------------------------------------------
    reg [9:0] pin_out_q, pin_dir_q;   // pad output value / output-enable state
    reg [9:0] sync1, sync2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync1 <= 10'h0;
            sync2 <= 10'h0;
        end else begin
            sync1 <= pins_raw;
            sync2 <= sync1;
        end
    end
    wire [9:0]  pins_eff = (pins_raw & bypass_q) | (sync2 & ~bypass_q);
    wire [15:0] pins_in  = {6'b0, pins_eff};

    // ------------------------------------------------------------------
    // State machines
    // ------------------------------------------------------------------
    wire [N_SM*16-1:0] o_mask_v, o_val_v, d_mask_v, d_val_v;
    wire [N_SM*8-1:0]  irq_set_v, irq_clr_v;
    wire [N_SM*32-1:0] sm_rdata_v;
    wire [N_SM-1:0]    tx_empty_v, tx_full_v, rx_empty_v, rx_full_v;

    genvar g;
    generate
        for (g = 0; g < N_SM; g = g + 1) begin : sm_gen
            // ---- per-SM configuration registers ----
            reg [23:0] clkdiv;
            reg [3:0]  status_n;
            reg        status_sel;
            reg [4:0]  wrap_bot, wrap_top;
            reg [3:0]  jmp_pin;
            reg        side_pindir, side_en;
            reg        autopush, autopull, in_shiftdir, out_shiftdir;
            reg [4:0]  push_thresh, pull_thresh;
            reg [3:0]  out_base, set_base, side_base, in_base, out_count;
            reg [2:0]  set_count, side_count;
            reg        force_valid;
            reg [15:0] force_instr;

            wire mine   = idx_sm && (idx[5:4] == g);
            wire wr_sm  = wr_data && mine;
            wire [3:0] r = idx[3:0];

            wire force_done;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    clkdiv       <= 24'h000100;          // 1.0
                    status_n     <= 4'd0;
                    status_sel   <= 1'b0;
                    wrap_bot     <= 5'd0;
                    wrap_top     <= 5'd31;
                    jmp_pin      <= 4'd0;
                    side_pindir  <= 1'b0;
                    side_en      <= 1'b0;
                    autopush     <= 1'b0;
                    autopull     <= 1'b0;
                    in_shiftdir  <= 1'b1;
                    out_shiftdir <= 1'b1;
                    push_thresh  <= 5'd0;
                    pull_thresh  <= 5'd0;
                    out_base     <= 4'd0;
                    set_base     <= 4'd0;
                    side_base    <= 4'd0;
                    in_base      <= 4'd0;
                    out_count    <= 4'd0;
                    set_count    <= 3'd5;
                    side_count   <= 3'd0;
                    force_valid  <= 1'b0;
                    force_instr  <= 16'h0;
                end else begin
                    if (force_done) force_valid <= 1'b0;
                    if (wr_sm) begin
                        case (r)
                            4'h0: clkdiv <= wdata[31:8];
                            4'h1: begin
                                status_n    <= wdata[3:0];
                                status_sel  <= wdata[4];
                                wrap_bot    <= wdata[11:7];
                                wrap_top    <= wdata[16:12];
                                jmp_pin     <= wdata[27:24];
                                side_pindir <= wdata[29];
                                side_en     <= wdata[30];
                            end
                            4'h2: begin
                                autopush     <= wdata[16];
                                autopull     <= wdata[17];
                                in_shiftdir  <= wdata[18];
                                out_shiftdir <= wdata[19];
                                push_thresh  <= wdata[24:20];
                                pull_thresh  <= wdata[29:25];
                            end
                            4'h3: begin
                                out_base   <= wdata[3:0];
                                set_base   <= wdata[8:5];
                                side_base  <= wdata[13:10];
                                in_base    <= wdata[18:15];
                                out_count  <= wdata[23:20];
                                set_count  <= wdata[28:26];
                                side_count <= wdata[31:29];
                            end
                            4'h4: begin
                                force_valid <= 1'b1;      // wins over force_done
                                force_instr <= wdata[15:0];
                            end
                            default: ;
                        endcase
                    end
                end
            end

            // ---- FIFOs ----
            wire        tx_pop, rx_push;
            wire [31:0] rx_wdata, tx_rdata, rx_rdata;
            wire [FIFO_LOG2:0] tx_level, rx_level;
            wire        tx_empty, tx_full, rx_empty, rx_full;
            wire [2:0]  tx_level3 = tx_level;   // FIFO_LOG2 <= 2
            wire [2:0]  rx_level3 = rx_level;

            wire tx_host_push = wr_sm && (r == 4'h6);
            wire rx_host_pop  = rd_pend && mine && (r == 4'h7);

            pio_fifo #(.DEPTH_LOG2(FIFO_LOG2)) u_txf (
                .clk(clk), .rst_n(rst_n), .clear(fifo_clear_q[g]),
                .push(tx_host_push), .wdata(wdata),
                .pop(tx_pop), .rdata(tx_rdata),
                .full(tx_full), .empty(tx_empty), .level(tx_level));

            pio_fifo #(.DEPTH_LOG2(FIFO_LOG2)) u_rxf (
                .clk(clk), .rst_n(rst_n), .clear(fifo_clear_q[g]),
                .push(rx_push), .wdata(rx_wdata),
                .pop(rx_host_pop), .rdata(rx_rdata),
                .full(rx_full), .empty(rx_empty), .level(rx_level));

            assign tx_empty_v[g] = tx_empty;
            assign tx_full_v[g]  = tx_full;
            assign rx_empty_v[g] = rx_empty;
            assign rx_full_v[g]  = rx_full;

            // ---- the state machine ----
            wire [4:0]  pc;
            wire [15:0] imem_rd = imem[pc];

            pio_sm #(.SM_ID(g)) u_sm (
                .clk(clk), .rst_n(rst_n),
                .en(sm_en[g]), .clkdiv(clkdiv),
                .wrap_bot(wrap_bot), .wrap_top(wrap_top),
                .status_sel(status_sel), .status_n(status_n),
                .jmp_pin(jmp_pin), .side_pindir(side_pindir), .side_en(side_en),
                .autopush(autopush), .autopull(autopull),
                .in_shiftdir(in_shiftdir), .out_shiftdir(out_shiftdir),
                .push_thresh(push_thresh), .pull_thresh(pull_thresh),
                .out_base(out_base), .set_base(set_base),
                .side_base(side_base), .in_base(in_base),
                .out_count(out_count), .set_count(set_count),
                .side_count(side_count),
                .restart(restart_q[g]), .clkdiv_restart(clkdiv_restart_q[g]),
                .pc_o(pc), .imem_rdata(imem_rd),
                .force_valid(force_valid), .force_instr(force_instr),
                .force_done(force_done),
                .tx_empty(tx_empty), .tx_data(tx_rdata), .tx_pop(tx_pop),
                .rx_full(rx_full), .rx_push(rx_push), .rx_data(rx_wdata),
                .tx_level(tx_level3),
                .rx_level(rx_level3),
                .pins_in(pins_in),
                .o_mask(o_mask_v[g*16 +: 16]), .o_val(o_val_v[g*16 +: 16]),
                .d_mask(d_mask_v[g*16 +: 16]), .d_val(d_val_v[g*16 +: 16]),
                .irq_flags(irq_q),
                .irq_set(irq_set_v[g*8 +: 8]), .irq_clr(irq_clr_v[g*8 +: 8])
            );

            // ---- register read-back ----
            reg [31:0] rd;
            always @(*) begin
                rd = 32'h0;
                case (r)
                    4'h0: rd[31:8] = clkdiv;
                    4'h1: begin
                        rd[3:0]   = status_n;
                        rd[4]     = status_sel;
                        rd[11:7]  = wrap_bot;
                        rd[16:12] = wrap_top;
                        rd[27:24] = jmp_pin;
                        rd[29]    = side_pindir;
                        rd[30]    = side_en;
                        rd[31]    = force_valid;
                    end
                    4'h2: begin
                        rd[16]    = autopush;
                        rd[17]    = autopull;
                        rd[18]    = in_shiftdir;
                        rd[19]    = out_shiftdir;
                        rd[24:20] = push_thresh;
                        rd[29:25] = pull_thresh;
                    end
                    4'h3: begin
                        rd[3:0]   = out_base;
                        rd[8:5]   = set_base;
                        rd[13:10] = side_base;
                        rd[18:15] = in_base;
                        rd[23:20] = out_count;
                        rd[28:26] = set_count;
                        rd[31:29] = side_count;
                    end
                    4'h5: rd[4:0] = pc;
                    4'h7: rd = rx_empty ? 32'h0 : rx_rdata;
                    4'h8: begin
                        rd[2:0] = tx_level3;
                        rd[6:4] = rx_level3;
                    end
                    default: ;
                endcase
            end
            assign sm_rdata_v[g*32 +: 32] = rd;
        end
    endgenerate

    // ------------------------------------------------------------------
    // IRQ flag aggregation (OR of all state machines)
    // ------------------------------------------------------------------
    reg [7:0] irq_set_r, irq_clr_r;
    integer a;
    always @(*) begin
        irq_set_r = 8'h0;
        irq_clr_r = 8'h0;
        for (a = 0; a < N_SM; a = a + 1) begin
            irq_set_r = irq_set_r | irq_set_v[a*8 +: 8];
            irq_clr_r = irq_clr_r | irq_clr_v[a*8 +: 8];
        end
    end
    assign irq_set_all = irq_set_r;
    assign irq_clr_all = irq_clr_r;

    // ------------------------------------------------------------------
    // Pin merge: state machines apply in index order, so the highest-
    // numbered SM wins when two write the same pin in the same tick.
    // ------------------------------------------------------------------
    reg [15:0] pin_out_n, pin_dir_n;
    integer b;
    always @(*) begin
        pin_out_n = {6'b0, pin_out_q};
        pin_dir_n = {6'b0, pin_dir_q};
        for (b = 0; b < N_SM; b = b + 1) begin
            pin_out_n = (pin_out_n & ~o_mask_v[b*16 +: 16]) |
                        (o_val_v[b*16 +: 16] & o_mask_v[b*16 +: 16]);
            pin_dir_n = (pin_dir_n & ~d_mask_v[b*16 +: 16]) |
                        (d_val_v[b*16 +: 16] & d_mask_v[b*16 +: 16]);
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pin_out_q <= 10'h0;
            pin_dir_q <= 10'h0;
        end else begin
            pin_out_q <= pin_out_n[9:0];
            pin_dir_q <= pin_dir_n[9:0];
        end
    end

    assign pin_out = pin_out_q;
    assign pin_dir = pin_dir_q;
    assign pin_own = own_q;

    // ------------------------------------------------------------------
    // Global read-back + top-level read mux
    // ------------------------------------------------------------------
    reg [31:0] g_rd;
    always @(*) begin
        case (idx[3:0])
            4'h0: g_rd = {16'h0, 4'h0, 4'h0, 4'h0, sm_en};
            4'h1: g_rd = {24'h0, irq_q};
            4'h3: g_rd = {4'h0, pad4(tx_empty_v), 4'h0, pad4(tx_full_v),
                          4'h0, pad4(rx_empty_v), 4'h0, pad4(rx_full_v)};
            4'h4: g_rd = {22'h0, own_q};
            4'h5: g_rd = {22'h0, bypass_q};
            4'h6: g_rd = {22'h0, pins_eff};
            4'h7: g_rd = {6'h0, pin_dir_q, 6'h0, pin_out_q};
            4'h8: g_rd = {8'h01, INFO_FD, INFO_IMEM, INFO_NSM};
            default: g_rd = 32'h0;
        endcase
    end

    function [3:0] pad4;
        input [N_SM-1:0] v;
        begin
            pad4 = 4'h0;
            pad4[N_SM-1:0] = v;
        end
    endfunction

    reg [31:0] sm_rd_sel;
    integer c;
    always @(*) begin
        sm_rd_sel = 32'h0;
        for (c = 0; c < N_SM; c = c + 1)
            if (idx[5:4] == c[1:0]) sm_rd_sel = sm_rdata_v[c*32 +: 32];
    end

    always @(*) begin
        if (sel_idx)          rdata = {24'h0, autoinc, idx};
        else if (idx_sm)      rdata = sm_rd_sel;
        else if (idx_imem)    rdata = {16'h0, imem[idx[4:0]]};
        else                  rdata = g_rd;
    end

endmodule

// ==== pio_sm.v ====
// pio_sm.v -- one PIO state machine (RP2040-PIO-compatible instruction set)
//
// A tiny programmable I/O engine: 9 instructions (JMP WAIT IN OUT PUSH/PULL
// MOV IRQ SET), a 5-bit program counter over a shared instruction memory, two
// scratch registers (X, Y), input/output shift registers (ISR/OSR) with
// autopush/autopull, per-instruction delay + side-set, and a fractional
// clock divider. It executes one instruction per divided-clock tick, with
// cycle-exact, deterministic timing -- which is the whole point: firmware
// running on the host CPU can *emulate* a UART/SPI/I2C/... peripheral by
// loading a short PIO program, with the bit timing done in hardware.
//
// Encoding and behaviour follow the RP2040 datasheet (section 3.4/3.5), so
// programs assembled by pioasm for the RP2040 run unmodified when they use
// pins 0-9 (see docs/info.md, "PIO", for the pin mapping and the short list
// of deliberate deviations). Instruction summary (16 bits):
//
//   [15:13] opcode   [12:8] delay / side-set   [7:0] operands
//   000 JMP   cond[7:5] addr[4:0]     cond: always,!X,X--,!Y,Y--,X!=Y,PIN,!OSRE
//   001 WAIT  pol[7] src[6:5] idx[4:0]  src: GPIO, PIN, IRQ
//   010 IN    src[7:5] count[4:0]       src: PINS,X,Y,NULL,ISR,OSR
//   011 OUT   dst[7:5] count[4:0]       dst: PINS,X,Y,NULL,PINDIRS,PC,ISR,EXEC
//   100 PUSH/PULL  [7]=pull [6]=iffull/ifempty [5]=block
//   101 MOV   dst[7:5] op[4:3] src[2:0]
//   110 IRQ   clr[6] wait[5] idx[4:0]
//   111 SET   dst[7:5] data[4:0]        dst: PINS,X,Y,PINDIRS
//
// Timing rules implemented here (all mirrored bit-for-bit by tools/pio_model.py):
//  * An instruction that completes on tick T occupies tick T; its `delay`
//    field then holds the SM idle for that many further ticks.
//  * An instruction that stalls (WAIT, blocking PUSH/PULL, autopull/autopush,
//    IRQ WAIT) re-executes every tick, with no delay counting, until it can
//    complete. Its side-set is applied on every one of those ticks.
//  * Side-set overrides an OUT/SET/MOV pin write to the same pin in the same
//    tick.
//  * Instructions forced by the host (INSTR register), and those produced by
//    OUT EXEC / MOV EXEC, run in place of the fetch and do not advance PC
//    (a JMP/OUT PC/MOV PC in them still sets it). Host-forced instructions
//    run even while the SM is disabled.
//
// The design is a single-cycle combinational "execute" block (`always @(*)`)
// that computes the next value of everything the current instruction can
// touch, plus a small sequential block that commits it on a tick.

`default_nettype none

module pio_sm #(
    parameter [1:0] SM_ID = 2'd0
) (
    input  wire        clk,
    input  wire        rst_n,

    // ---- configuration (registers live in pio.v) ----
    input  wire        en,
    input  wire [23:0] clkdiv,        // {int[15:0], frac[7:0]}; 0 means 65536.0
    input  wire [4:0]  wrap_bot,
    input  wire [4:0]  wrap_top,
    input  wire        status_sel,    // 0: TX level < N, 1: RX level < N
    input  wire [3:0]  status_n,
    input  wire [3:0]  jmp_pin,
    input  wire        side_pindir,
    input  wire        side_en,       // side-set is optional (enable bit)
    input  wire        autopush,
    input  wire        autopull,
    input  wire        in_shiftdir,   // 1 = shift right
    input  wire        out_shiftdir,  // 1 = shift right
    input  wire [4:0]  push_thresh,   // 0 means 32
    input  wire [4:0]  pull_thresh,   // 0 means 32
    input  wire [3:0]  out_base,
    input  wire [3:0]  set_base,
    input  wire [3:0]  side_base,
    input  wire [3:0]  in_base,
    input  wire [3:0]  out_count,
    input  wire [2:0]  set_count,
    input  wire [2:0]  side_count,    // includes the optional-enable bit
    input  wire        restart,       // one-cycle pulse
    input  wire        clkdiv_restart,// one-cycle pulse

    // ---- instruction memory (shared, read combinationally by pio.v) ----
    output wire [4:0]  pc_o,
    input  wire [15:0] imem_rdata,

    // ---- host-forced instruction ----
    input  wire        force_valid,
    input  wire [15:0] force_instr,
    output wire        force_done,    // one-cycle pulse when it completes

    // ---- FIFOs ----
    input  wire        tx_empty,
    input  wire [31:0] tx_data,
    output wire        tx_pop,
    input  wire        rx_full,
    output wire        rx_push,
    output wire [31:0] rx_data,
    input  wire [2:0]  tx_level,
    input  wire [2:0]  rx_level,

    // ---- pins (16-bit "PIO pin space"; pins >= 10 are unconnected) ----
    input  wire [15:0] pins_in,
    output wire [15:0] o_mask,        // pins whose output value is written
    output wire [15:0] o_val,
    output wire [15:0] d_mask,        // pins whose direction is written
    output wire [15:0] d_val,

    // ---- IRQ flags ----
    input  wire [7:0]  irq_flags,
    output wire [7:0]  irq_set,
    output wire [7:0]  irq_clr
);

    // ------------------------------------------------------------------
    // Helper functions
    // ------------------------------------------------------------------
    // NOTE: none of these helpers use the Verilog `<<` / `>>` operators with a
    // variable amount. Those become $shl/$shr cells, and Yosys' SAT-based
    // `share` pass then tries to prove pairs of them mergeable against very
    // large control cones -- on this block that took (effectively) forever in
    // CI. Fixed-stage mux shifters (constant-distance slices selected by one
    // amount bit each) are the same barrel-shifter hardware, but leave the
    // `share` pass nothing to analyse.

    function [15:0] rotl16;             // rotate left by n
        input [15:0] v;
        input [3:0]  n;
        reg   [15:0] t;
        begin
            t = v;
            if (n[0]) t = {t[14:0], t[15]};
            if (n[1]) t = {t[13:0], t[15:14]};
            if (n[2]) t = {t[11:0], t[15:12]};
            if (n[3]) t = {t[7:0],  t[15:8]};
            rotl16 = t;
        end
    endfunction

    function [15:0] rotr16;             // rotate right by n
        input [15:0] v;
        input [3:0]  n;
        reg   [15:0] t;
        begin
            t = v;
            if (n[0]) t = {t[0],   t[15:1]};
            if (n[1]) t = {t[1:0], t[15:2]};
            if (n[2]) t = {t[3:0], t[15:4]};
            if (n[3]) t = {t[7:0], t[15:8]};
            rotr16 = t;
        end
    endfunction

    function [15:0] cmask16;            // low n bits set, n in 0..15
        input [3:0] n;
        integer b;
        begin
            for (b = 0; b < 16; b = b + 1) cmask16[b] = (b < n);
        end
    endfunction

    function [31:0] cmask32;            // low n bits set, n in 0..32
        input [5:0] n;
        integer b;
        begin
            for (b = 0; b < 32; b = b + 1) cmask32[b] = (b < n);
        end
    endfunction

    function [4:0] cmask5;              // low n bits set, n in 0..5
        input [2:0] n;
        integer b;
        begin
            for (b = 0; b < 5; b = b + 1) cmask5[b] = (b < n);
        end
    endfunction

    function [4:0] shr5;                // logical right shift, n in 0..7
        input [4:0] v;
        input [2:0] n;
        reg   [4:0] t;
        begin
            t = v;
            if (n[0]) t = {1'b0, t[4:1]};
            if (n[1]) t = {2'b0, t[4:2]};
            if (n[2]) t = {4'b0, t[4:4]};
            shr5 = t;
        end
    endfunction

    function [31:0] shr32;              // logical right shift, n in 0..32
        input [31:0] v;
        input [5:0]  n;
        reg   [31:0] t;
        begin
            t = v;
            if (n[0]) t = {1'b0,  t[31:1]};
            if (n[1]) t = {2'b0,  t[31:2]};
            if (n[2]) t = {4'b0,  t[31:4]};
            if (n[3]) t = {8'b0,  t[31:8]};
            if (n[4]) t = {16'b0, t[31:16]};
            if (n[5]) t = 32'h0;
            shr32 = t;
        end
    endfunction

    function [31:0] shl32;              // logical left shift, n in 0..32
        input [31:0] v;
        input [5:0]  n;
        reg   [31:0] t;
        begin
            t = v;
            if (n[0]) t = {t[30:0], 1'b0};
            if (n[1]) t = {t[29:0], 2'b0};
            if (n[2]) t = {t[27:0], 4'b0};
            if (n[3]) t = {t[23:0], 8'b0};
            if (n[4]) t = {t[15:0], 16'b0};
            if (n[5]) t = 32'h0;
            shl32 = t;
        end
    endfunction

    function [31:0] bitrev32;
        input [31:0] v;
        integer b;
        begin
            for (b = 0; b < 32; b = b + 1) bitrev32[b] = v[31-b];
        end
    endfunction

    // ------------------------------------------------------------------
    // State
    // ------------------------------------------------------------------
    reg [4:0]  pc;
    reg [31:0] x, y, osr, isr;
    reg [5:0]  osr_cnt;        // bits shifted OUT of osr so far (32 = empty)
    reg [5:0]  isr_cnt;        // bits shifted INTO isr so far
    reg [4:0]  delay;
    reg        phase;          // mid-instruction stall state (IN autopush / IRQ wait)
    reg        exec_valid;
    reg [15:0] exec_instr;
    reg [24:0] acc;            // fractional clock-divider accumulator

    assign pc_o = pc;

    // ------------------------------------------------------------------
    // Clock divider: tick every `div` clocks on average (16.8 fixed point).
    // ------------------------------------------------------------------
    wire [24:0] div_eff = (clkdiv == 24'd0) ? 25'h100_0000 : {1'b0, clkdiv};
    wire [24:0] acc_n   = acc + 25'd256;
    wire        div_tick = (acc_n >= div_eff);

    // A forced instruction runs at the next tick when enabled, or on every
    // clock when the SM is disabled. Normal flow needs `en` and a tick.
    wire run = force_valid ? (en ? div_tick : 1'b1) : (en & div_tick);

    // ------------------------------------------------------------------
    // Instruction selection
    // ------------------------------------------------------------------
    wire use_force = force_valid;
    wire use_delay = !use_force && (delay != 5'd0);
    wire use_exec  = !use_force && !use_delay && exec_valid;
    wire src_fetch = !use_force && !use_delay && !exec_valid;
    wire [15:0] instr = use_force ? force_instr :
                        (use_exec ? exec_instr : imem_rdata);

    wire [2:0] op   = instr[15:13];
    wire [4:0] dlyf = instr[12:8];
    wire [7:0] arg  = instr[7:0];

    // ------------------------------------------------------------------
    // Delay / side-set field decode
    // ------------------------------------------------------------------
    wire [2:0] sc       = (side_count > 3'd5) ? 3'd5 : side_count;
    wire [2:0] dly_bits = 3'd5 - sc;
    wire [4:0] dly_mask = cmask5(dly_bits);
    wire [4:0] dly_val  = dlyf & dly_mask;
    wire [4:0] side_fld = shr5(dlyf, dly_bits);                // sc bits wide
    wire [2:0] val_bits = (side_en && sc != 3'd0) ? (sc - 3'd1) : sc;
    wire       side_on  = (sc != 3'd0) && (!side_en || side_fld[val_bits]);
    wire [4:0] side_dat = side_fld & cmask5(val_bits);
    wire [15:0] s_mask  = rotl16(cmask16({1'b0, val_bits}), side_base);
    wire [15:0] s_val   = rotl16({11'b0, side_dat}, side_base) & s_mask;

    // ------------------------------------------------------------------
    // Threshold / pin-window helpers
    // ------------------------------------------------------------------
    wire [5:0] pull_thr = (pull_thresh == 5'd0) ? 6'd32 : {1'b0, pull_thresh};
    wire [5:0] push_thr = (push_thresh == 5'd0) ? 6'd32 : {1'b0, push_thresh};

    wire [15:0] outm = rotl16(cmask16(out_count), out_base);
    wire [2:0]  setc = (set_count > 3'd5) ? 3'd5 : set_count;
    wire [15:0] setm = rotl16(cmask16({1'b0, setc}), set_base);

    wire [15:0] pins_rot = rotr16(pins_in, in_base);
    wire [31:0] pins32   = {pins_rot, pins_rot};

    wire        status_hit = status_sel ? ({1'b0, rx_level} < status_n)
                                        : ({1'b0, tx_level} < status_n);
    wire [31:0] status_v   = status_hit ? 32'hFFFF_FFFF : 32'h0;

    wire [4:0]  pc_inc = (pc == wrap_top) ? wrap_bot : (pc + 5'd1);

    // relative IRQ index: bit 4 set adds the SM id to the low two bits (mod 4)
    wire [2:0]  irq_idx = {arg[2], arg[4] ? (arg[1:0] + SM_ID) : arg[1:0]};

    // ------------------------------------------------------------------
    // Execute: next-state for the current instruction
    // ------------------------------------------------------------------
    reg        stall;
    reg        jump;
    reg [4:0]  jump_pc;
    reg [31:0] n_x, n_y, n_osr, n_isr;
    reg [5:0]  n_osr_cnt, n_isr_cnt;
    reg        n_phase;
    reg        set_exec;
    reg [15:0] set_exec_instr;
    reg        c_tx_pop, c_rx_push;
    reg [31:0] c_rx_data;
    reg [7:0]  c_irq_set, c_irq_clr;
    reg [15:0] i_o_mask, i_o_val, i_d_mask, i_d_val;

    // temporaries
    reg [5:0]  cnt;
    reg [31:0] srcv, dat, mv, osr_use;
    reg [5:0]  osr_cnt_use;
    reg        refilled, take, met, pin_b;
    reg [6:0]  sum;

    always @(*) begin
        stall = 1'b0;
        jump  = 1'b0;
        jump_pc = 5'd0;
        n_x = x;  n_y = y;  n_osr = osr;  n_isr = isr;
        n_osr_cnt = osr_cnt;  n_isr_cnt = isr_cnt;
        n_phase = phase;      // only IN / IRQ own the stall phase
        set_exec = 1'b0;  set_exec_instr = 16'h0;
        c_tx_pop = 1'b0;  c_rx_push = 1'b0;  c_rx_data = isr;
        c_irq_set = 8'h0; c_irq_clr = 8'h0;
        i_o_mask = 16'h0; i_o_val = 16'h0; i_d_mask = 16'h0; i_d_val = 16'h0;
        cnt = 6'd0; srcv = 32'h0; dat = 32'h0; mv = 32'h0; osr_use = osr;
        osr_cnt_use = osr_cnt; refilled = 1'b0; take = 1'b0; met = 1'b0;
        pin_b = 1'b0; sum = 7'd0;

        case (op)
        // ---------------------------------------------------------- JMP
        3'b000: begin
            case (arg[7:5])
                3'd0: take = 1'b1;
                3'd1: take = (x == 32'd0);
                3'd2: begin take = (x != 32'd0); n_x = x - 32'd1; end
                3'd3: take = (y == 32'd0);
                3'd4: begin take = (y != 32'd0); n_y = y - 32'd1; end
                3'd5: take = (x != y);
                3'd6: take = pins_in[jmp_pin];
                default: take = (osr_cnt < pull_thr);            // !OSRE
            endcase
            if (take) begin jump = 1'b1; jump_pc = arg[4:0]; end
        end

        // --------------------------------------------------------- WAIT
        3'b001: begin
            case (arg[6:5])
                2'd0: begin                                       // GPIO
                    pin_b = arg[4] ? 1'b0 : pins_in[arg[3:0]];
                    met   = (pin_b == arg[7]);
                end
                2'd1: begin                                       // PIN
                    pin_b = pins_in[in_base + arg[3:0]];
                    met   = (pin_b == arg[7]);
                end
                2'd2: begin                                       // IRQ
                    met = (irq_flags[irq_idx] == arg[7]);
                    if (met && arg[7]) c_irq_clr[irq_idx] = 1'b1;
                end
                default: met = 1'b1;                              // reserved
            endcase
            stall = !met;
        end

        // ----------------------------------------------------------- IN
        3'b010: begin
            n_phase = 1'b0;
            cnt = (arg[4:0] == 5'd0) ? 6'd32 : {1'b0, arg[4:0]};
            case (arg[7:5])
                3'd0:    srcv = pins32;
                3'd1:    srcv = x;
                3'd2:    srcv = y;
                3'd6:    srcv = isr;
                3'd7:    srcv = osr;
                default: srcv = 32'h0;
            endcase
            if (phase) begin
                // Shift already done on the first tick; just wait for RX space.
                if (rx_full) begin
                    stall = 1'b1; n_phase = 1'b1;
                end else begin
                    c_rx_push = 1'b1; c_rx_data = isr;
                    n_isr = 32'h0; n_isr_cnt = 6'd0;
                end
            end else begin
                dat = srcv & cmask32(cnt);
                n_isr = in_shiftdir ? (shr32(isr, cnt) | shl32(dat, 6'd32 - cnt))
                                    : (shl32(isr, cnt) | dat);
                sum = {1'b0, isr_cnt} + {1'b0, cnt};
                n_isr_cnt = (sum > 7'd32) ? 6'd32 : sum[5:0];
                if (autopush && n_isr_cnt >= push_thr) begin
                    if (rx_full) begin
                        stall = 1'b1; n_phase = 1'b1;
                    end else begin
                        c_rx_push = 1'b1; c_rx_data = n_isr;
                        n_isr = 32'h0; n_isr_cnt = 6'd0;
                    end
                end
            end
        end

        // ---------------------------------------------------------- OUT
        3'b011: begin
            cnt = (arg[4:0] == 5'd0) ? 6'd32 : {1'b0, arg[4:0]};
            if (autopull && osr_cnt >= pull_thr) begin
                if (tx_empty) stall = 1'b1;
                else begin
                    osr_use = tx_data; osr_cnt_use = 6'd0;
                    c_tx_pop = 1'b1; refilled = 1'b1;
                end
            end
            if (!stall) begin
                dat = out_shiftdir ? (osr_use & cmask32(cnt))
                                   : shr32(osr_use, 6'd32 - cnt);
                n_osr = out_shiftdir ? shr32(osr_use, cnt) : shl32(osr_use, cnt);
                sum = {1'b0, osr_cnt_use} + {1'b0, cnt};
                n_osr_cnt = (sum > 7'd32) ? 6'd32 : sum[5:0];
                if (autopull && !refilled && n_osr_cnt >= pull_thr && !tx_empty) begin
                    n_osr = tx_data; n_osr_cnt = 6'd0; c_tx_pop = 1'b1;
                end
                case (arg[7:5])
                    3'd0: begin
                        i_o_mask = outm;
                        i_o_val  = rotl16(dat[15:0], out_base) & outm;
                    end
                    3'd1: n_x = dat;
                    3'd2: n_y = dat;
                    3'd4: begin
                        i_d_mask = outm;
                        i_d_val  = rotl16(dat[15:0], out_base) & outm;
                    end
                    3'd5: begin jump = 1'b1; jump_pc = dat[4:0]; end
                    3'd6: begin n_isr = dat; n_isr_cnt = cnt; end
                    3'd7: begin set_exec = 1'b1; set_exec_instr = dat[15:0]; end
                    default: ;                                    // NULL
                endcase
            end
        end

        // ------------------------------------------------- PUSH / PULL
        3'b100: begin
            if (!arg[7]) begin                                    // PUSH
                if (arg[6] && isr_cnt < push_thr) begin
                    // IfFull and not yet full: no-op
                end else if (rx_full) begin
                    if (arg[5]) stall = 1'b1;                     // block
                    else begin n_isr = 32'h0; n_isr_cnt = 6'd0; end // drop
                end else begin
                    c_rx_push = 1'b1; c_rx_data = isr;
                    n_isr = 32'h0; n_isr_cnt = 6'd0;
                end
            end else begin                                        // PULL
                if (arg[6] && osr_cnt < pull_thr) begin
                    // IfEmpty and not yet empty: no-op
                end else if (tx_empty) begin
                    if (arg[5]) stall = 1'b1;                     // block
                    else begin n_osr = x; n_osr_cnt = 6'd0; end   // noblock: OSR <- X
                end else begin
                    c_tx_pop = 1'b1; n_osr = tx_data; n_osr_cnt = 6'd0;
                end
            end
        end

        // ---------------------------------------------------------- MOV
        3'b101: begin
            case (arg[2:0])
                3'd0:    srcv = pins32;
                3'd1:    srcv = x;
                3'd2:    srcv = y;
                3'd5:    srcv = status_v;
                3'd6:    srcv = isr;
                3'd7:    srcv = osr;
                default: srcv = 32'h0;                            // NULL / reserved
            endcase
            case (arg[4:3])
                2'd1:    mv = ~srcv;
                2'd2:    mv = bitrev32(srcv);
                default: mv = srcv;
            endcase
            case (arg[7:5])
                3'd0: begin
                    i_o_mask = outm;
                    i_o_val  = rotl16(mv[15:0], out_base) & outm;
                end
                3'd1: n_x = mv;
                3'd2: n_y = mv;
                3'd4: begin set_exec = 1'b1; set_exec_instr = mv[15:0]; end
                3'd5: begin jump = 1'b1; jump_pc = mv[4:0]; end
                3'd6: begin n_isr = mv; n_isr_cnt = 6'd0; end
                3'd7: begin n_osr = mv; n_osr_cnt = 6'd0; end
                default: ;
            endcase
        end

        // ---------------------------------------------------------- IRQ
        3'b110: begin
            n_phase = 1'b0;
            if (phase) begin
                if (irq_flags[irq_idx]) begin stall = 1'b1; n_phase = 1'b1; end
            end else if (arg[6]) begin
                c_irq_clr[irq_idx] = 1'b1;                        // clear
            end else begin
                c_irq_set[irq_idx] = 1'b1;                        // set
                if (arg[5]) begin stall = 1'b1; n_phase = 1'b1; end // wait
            end
        end

        // ---------------------------------------------------------- SET
        default: begin
            case (arg[7:5])
                3'd0: begin
                    i_o_mask = setm;
                    i_o_val  = rotl16({11'b0, arg[4:0]}, set_base) & setm;
                end
                3'd1: n_x = {27'b0, arg[4:0]};
                3'd2: n_y = {27'b0, arg[4:0]};
                3'd4: begin
                    i_d_mask = setm;
                    i_d_val  = rotl16({11'b0, arg[4:0]}, set_base) & setm;
                end
                default: ;
            endcase
        end
        endcase
    end

    wire done = !stall;
    // Only meaningful when an instruction (not a delay slot) executes.
    wire exec_now = run && !use_delay;

    // ------------------------------------------------------------------
    // Pin / FIFO / IRQ side effects (gated to the tick that executes)
    // ------------------------------------------------------------------
    wire s_o_en = side_on && !side_pindir;
    wire s_d_en = side_on &&  side_pindir;

    // Instruction writes only happen on completion; side-set on every
    // executing tick (including stalled ones), and it wins on overlap.
    wire wr_ok = exec_now && done;
    wire [15:0] io_m = wr_ok ? i_o_mask : 16'h0;
    wire [15:0] id_m = wr_ok ? i_d_mask : 16'h0;
    wire [15:0] so_m = (exec_now && s_o_en) ? s_mask : 16'h0;
    wire [15:0] sd_m = (exec_now && s_d_en) ? s_mask : 16'h0;

    assign o_mask = io_m | so_m;
    assign o_val  = (i_o_val & io_m & ~so_m) | (s_val & so_m);
    assign d_mask = id_m | sd_m;
    assign d_val  = (i_d_val & id_m & ~sd_m) | (s_val & sd_m);

    assign tx_pop   = wr_ok && c_tx_pop;
    assign rx_push  = wr_ok && c_rx_push;
    assign rx_data  = c_rx_data;
    // IRQ WAIT raises its flag on the *first* tick even though it then
    // stalls, so IRQ flags are gated by exec_now, not by completion. (No
    // stalling path ever asserts c_irq_clr.)
    assign irq_set  = exec_now ? c_irq_set : 8'h0;
    assign irq_clr  = exec_now ? c_irq_clr : 8'h0;
    assign force_done = exec_now && use_force && done;

    // ------------------------------------------------------------------
    // Sequential commit
    // ------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc <= 5'd0;
            x <= 32'h0; y <= 32'h0; osr <= 32'h0; isr <= 32'h0;
            osr_cnt <= 6'd32; isr_cnt <= 6'd0;
            delay <= 5'd0; phase <= 1'b0;
            exec_valid <= 1'b0; exec_instr <= 16'h0;
            acc <= 25'd0;
        end else begin
            // clock divider
            if (!en || clkdiv_restart)
                acc <= 25'd0;
            else
                acc <= div_tick ? (acc_n - div_eff) : acc_n;

            if (restart) begin
                osr_cnt <= 6'd32; isr <= 32'h0; isr_cnt <= 6'd0;
                delay <= 5'd0; phase <= 1'b0; exec_valid <= 1'b0;
            end else if (run) begin
                if (use_delay) begin
                    delay <= delay - 5'd1;
                end else begin
                    x <= n_x; y <= n_y; osr <= n_osr; isr <= n_isr;
                    osr_cnt <= n_osr_cnt; isr_cnt <= n_isr_cnt;
                    phase <= n_phase;
                    if (set_exec) begin
                        exec_valid <= 1'b1; exec_instr <= set_exec_instr;
                    end else if (done && use_exec) begin
                        exec_valid <= 1'b0;
                    end
                    if (done) begin
                        delay <= dly_val;
                        if (jump)           pc <= jump_pc;
                        else if (src_fetch) pc <= pc_inc;
                    end
                end
            end
        end
    end

endmodule

// ==== pio_fifo.v ====
// pio_fifo.v -- small synchronous FIFO used for each PIO state machine's
// TX (host -> SM) and RX (SM -> host) queues.
//
// Depth is DEPTH words (power of two). `rdata` is the combinational head of
// the queue (valid whenever !empty), so a consumer can look at the head in
// the same cycle it pops it. Push while full and pop while empty are both
// silently ignored -- callers are expected to check full/empty first (the
// state machine stalls on them; the host bus interface checks them too).
// A simultaneous push and pop is legal at any fill level except full+push
// (which is dropped, since `full` gates the push).
//
// `clear` empties the queue (used by the host's FIFO_CLEAR control bit).

`default_nettype none

module pio_fifo #(
    parameter DEPTH_LOG2 = 2            // 2 -> 4 entries
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clear,
    input  wire        push,
    input  wire [31:0] wdata,
    input  wire        pop,
    output wire [31:0] rdata,
    output wire        full,
    output wire        empty,
    output wire [DEPTH_LOG2:0] level
);

    localparam DEPTH = 1 << DEPTH_LOG2;

    (* mem2reg *) reg [31:0] mem [0:DEPTH-1];
    reg [DEPTH_LOG2-1:0] wp, rp;
    reg [DEPTH_LOG2:0]   cnt;

`ifndef SYNTHESIS
    integer k;
    initial for (k = 0; k < DEPTH; k = k + 1) mem[k] = 32'h0;
`endif

    assign full  = (cnt == DEPTH[DEPTH_LOG2:0]);
    assign empty = (cnt == 0);
    assign level = cnt;
    assign rdata = mem[rp];

    wire do_push = push && !full;
    wire do_pop  = pop  && !empty;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wp  <= {DEPTH_LOG2{1'b0}};
            rp  <= {DEPTH_LOG2{1'b0}};
            cnt <= {(DEPTH_LOG2+1){1'b0}};
        end else if (clear) begin
            wp  <= {DEPTH_LOG2{1'b0}};
            rp  <= {DEPTH_LOG2{1'b0}};
            cnt <= {(DEPTH_LOG2+1){1'b0}};
        end else begin
            if (do_push) wp <= wp + 1'b1;
            if (do_pop)  rp <= rp + 1'b1;
            case ({do_push, do_pop})
                2'b10:   cnt <= cnt + 1'b1;
                2'b01:   cnt <= cnt - 1'b1;
                default: cnt <= cnt;
            endcase
        end
    end

    // Data storage has no reset (contents are don't-care while empty) --
    // smaller flops than the reset-able ones used for control state.
    always @(posedge clk) begin
        if (do_push) mem[wp] <= wdata;
    end

endmodule
