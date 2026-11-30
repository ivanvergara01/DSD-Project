`timescale 1ns / 1ps

module oled_display (
    input wire clk,
    input wire rst,
    input wire start,
    input wire [31:0] display_value,

    output reg display_done,
    output reg display_error,

    output reg master_start,
    output reg [7:0] control_in,
    output reg [7:0] data0_in,
    output reg [7:0] data1_in,
    output reg payload_len,

    input wire master_busy,
    input wire master_done,
    input wire master_ack_error
);

    localparam IDLE     = 2'd0;
    localparam SEND     = 2'd1;
    localparam WAIT_I2C = 2'd2;
    localparam FINISHED = 2'd3;

    localparam [31:0] TARGET = 32'h0002C200;
    localparam [31:0] BALANCE_TOLERANCE = 32'h00001000;

    reg [1:0] state;
    reg [2:0] command_index;
    reg [8:0] data_count;
    reg [8:0] data_last;

    reg pending_start;
    reg [31:0] value_latched;

    // First update draws the complete screen.
    // Later updates touch only the distance and/or status regions.
    reg first_draw_done;
    reg full_redraw;
    reg [1:0] active_section;
    reg do_status;

    // Remember the last successfully displayed values.
    reg [31:0] last_cm;
    reg last_balanced;

    wire [31:0] current_cm;
    wire [31:0] current_error;
    wire current_balanced;

    wire [31:0] distance_error;
    wire balanced;

    assign current_cm = display_value / 5800;

    assign current_error =
        (display_value >= TARGET) ?
        (display_value - TARGET) :
        (TARGET - display_value);

    assign current_balanced =
        (current_error < BALANCE_TOLERANCE);

    assign distance_error =
        (value_latched >= TARGET) ?
        (value_latched - TARGET) :
        (TARGET - value_latched);

    assign balanced = (distance_error < BALANCE_TOLERANCE);

    // ------------------------------------------------
    // CHARACTER GENERATOR
    // ------------------------------------------------

    function [7:0] char_at;
        input [1:0] row;
        input [3:0] position;
        input [31:0] value;
        input is_balanced;

        integer cm;

        begin
            cm = value / 5800;

            if (cm > 9999)
                cm = 9999;

            case (row)

                // Yellow strip title: BALL BALANCER
                0: begin
                    case (position)
                        0:  char_at = "B";
                        1:  char_at = "A";
                        2:  char_at = "L";
                        3:  char_at = "L";
                        4:  char_at = " ";
                        5:  char_at = "B";
                        6:  char_at = "A";
                        7:  char_at = "L";
                        8:  char_at = "A";
                        9:  char_at = "N";
                        10: char_at = "C";
                        11: char_at = "E";
                        12: char_at = "R";
                        default: char_at = " ";
                    endcase
                end

                // Distance: 0031 cm
                1: begin
                    case (position)
                        0: char_at = "0" + ((cm / 1000) % 10);
                        1: char_at = "0" + ((cm / 100) % 10);
                        2: char_at = "0" + ((cm / 10) % 10);
                        3: char_at = "0" + (cm % 10);
                        4: char_at = " ";
                        5: char_at = "c";
                        6: char_at = "m";
                        default: char_at = " ";
                    endcase
                end

                // Status
                2: begin
                    if (is_balanced) begin
                        case (position)
                            0: char_at = "B";
                            1: char_at = "A";
                            2: char_at = "L";
                            3: char_at = "A";
                            4: char_at = "N";
                            5: char_at = "C";
                            6: char_at = "E";
                            7: char_at = "D";
                            default: char_at = " ";
                        endcase
                    end
                    else begin
                        case (position)
                            0: char_at = "B";
                            1: char_at = "A";
                            2: char_at = "L";
                            3: char_at = "A";
                            4: char_at = "N";
                            5: char_at = "C";
                            6: char_at = "I";
                            7: char_at = "N";
                            8: char_at = "G";
                            default: char_at = " ";
                        endcase
                    end
                end

                default: char_at = " ";

            endcase
        end
    endfunction

    // ------------------------------------------------
    // 5 x 7 FONT
    // ------------------------------------------------

    function [7:0] font_column;
        input [7:0] ch;
        input [2:0] col;

        reg [7:0] c0, c1, c2, c3, c4;

        begin
            c0 = 0;
            c1 = 0;
            c2 = 0;
            c3 = 0;
            c4 = 0;

            case (ch)

                "A": begin
                    c0=8'h7E; c1=8'h11; c2=8'h11;
                    c3=8'h11; c4=8'h7E;
                end

                "B": begin
                    c0=8'h7F; c1=8'h49; c2=8'h49;
                    c3=8'h49; c4=8'h36;
                end

                "C": begin
                    c0=8'h3E; c1=8'h41; c2=8'h41;
                    c3=8'h41; c4=8'h22;
                end

                "D": begin
                    c0=8'h7F; c1=8'h41; c2=8'h41;
                    c3=8'h22; c4=8'h1C;
                end

                "E": begin
                    c0=8'h7F; c1=8'h49; c2=8'h49;
                    c3=8'h49; c4=8'h41;
                end

                "G": begin
                    c0=8'h3E; c1=8'h41; c2=8'h49;
                    c3=8'h49; c4=8'h7A;
                end

                "I": begin
                    c0=8'h00; c1=8'h41; c2=8'h7F;
                    c3=8'h41; c4=8'h00;
                end

                "L": begin
                    c0=8'h7F; c1=8'h40; c2=8'h40;
                    c3=8'h40; c4=8'h40;
                end

                "N": begin
                    c0=8'h7F; c1=8'h02; c2=8'h04;
                    c3=8'h08; c4=8'h7F;
                end

                "R": begin
                    c0=8'h7F; c1=8'h09; c2=8'h19;
                    c3=8'h29; c4=8'h46;
                end

                "S": begin
                    c0=8'h46; c1=8'h49; c2=8'h49;
                    c3=8'h49; c4=8'h31;
                end

                " ": begin
                    c0=0; c1=0; c2=0; c3=0; c4=0;
                end

                "0": begin
                    c0=8'h3E; c1=8'h51; c2=8'h49;
                    c3=8'h45; c4=8'h3E;
                end

                "1": begin
                    c0=8'h00; c1=8'h42; c2=8'h7F;
                    c3=8'h40; c4=8'h00;
                end

                "2": begin
                    c0=8'h62; c1=8'h51; c2=8'h49;
                    c3=8'h49; c4=8'h46;
                end

                "3": begin
                    c0=8'h22; c1=8'h41; c2=8'h49;
                    c3=8'h49; c4=8'h36;
                end

                "4": begin
                    c0=8'h18; c1=8'h14; c2=8'h12;
                    c3=8'h7F; c4=8'h10;
                end

                "5": begin
                    c0=8'h2F; c1=8'h49; c2=8'h49;
                    c3=8'h49; c4=8'h31;
                end

                "6": begin
                    c0=8'h3E; c1=8'h49; c2=8'h49;
                    c3=8'h49; c4=8'h32;
                end

                "7": begin
                    c0=8'h01; c1=8'h71; c2=8'h09;
                    c3=8'h05; c4=8'h03;
                end

                "8": begin
                    c0=8'h36; c1=8'h49; c2=8'h49;
                    c3=8'h49; c4=8'h36;
                end

                "9": begin
                    c0=8'h26; c1=8'h49; c2=8'h49;
                    c3=8'h49; c4=8'h3E;
                end

                "c": begin
                    c0=8'h38; c1=8'h44; c2=8'h44;
                    c3=8'h44; c4=8'h28;
                end

                "m": begin
                    c0=8'h7C; c1=8'h04; c2=8'h18;
                    c3=8'h04; c4=8'h78;
                end

                default: begin
                    c0=0; c1=0; c2=0; c3=0; c4=0;
                end

            endcase

            case (col)
                0: font_column = c0;
                1: font_column = c1;
                2: font_column = c2;
                3: font_column = c3;
                4: font_column = c4;
                default: font_column = 0;
            endcase
        end
    endfunction

    // ------------------------------------------------
    // OLED PIXEL RENDERER
    //
    // Pages 0-1: BALL BALANCER (yellow strip)
    // Pages 2-3: Distance
    // Pages 4-5: Status
    // Pages 6-7: Blank
    // ------------------------------------------------

    function [7:0] render_byte;
        input [2:0] page;
        input [6:0] x;
        input [31:0] value;
        input is_balanced;

        reg [7:0] ch;
        reg [7:0] columns;
        reg [7:0] result;

        integer row;
        integer local_page;
        integer offset;
        integer relative_x;
        integer char_index;
        integer char_column;
        integer py;
        integer b;

        begin
            result = 8'h00;

            if (page <= 5) begin

                row = page / 2;
                local_page = page % 2;

                case (row)
                    0: offset = 25;
                    1: offset = 22;
                    2: offset = is_balanced ? 40 : 37;
                    default: offset = 0;
                endcase

                if (x >= offset) begin

                    relative_x = x - offset;

                    if (row == 1) begin
                        char_index = relative_x / 12;
                        char_column = (relative_x % 12) / 2;
                    end
                    else begin
                        char_index = relative_x / 6;
                        char_column = relative_x % 6;
                    end

                    ch = char_at(row, char_index, value, is_balanced);

                    if (char_column < 5) begin

                        columns = font_column(ch, char_column);

                        for (b = 0; b < 8; b = b + 1) begin
                            py = local_page * 8 + b;

                            if (columns[py / 2])
                                result[b] = 1'b1;
                        end

                    end
                end
            end

            render_byte = result;
        end
    endfunction

    // ------------------------------------------------
    // PARTIAL UPDATE ADDRESS GENERATOR
    // ------------------------------------------------

    reg [2:0] render_page_now;
    reg [6:0] render_x_now;

    always @(*) begin

        render_page_now = 3'd0;
        render_x_now = 7'd0;

        if (full_redraw) begin

            render_page_now = data_count[8:6];
            render_x_now = {data_count[5:0], 1'b0};

        end
        else begin

            case (active_section)

                // Title region: 78 columns, two pages.
                0: begin
                    if (data_count < 9'd39) begin
                        render_page_now = 3'd0;
                        render_x_now =
                            7'd25 + ({1'b0, data_count[5:0]} << 1);
                    end
                    else begin
                        render_page_now = 3'd1;
                        render_x_now =
                            7'd25 + ((data_count - 9'd39) << 1);
                    end
                end

                // Distance region: 84 columns, two pages.
                1: begin
                    if (data_count < 9'd42) begin
                        render_page_now = 3'd2;
                        render_x_now =
                            7'd22 + ({1'b0, data_count[5:0]} << 1);
                    end
                    else begin
                        render_page_now = 3'd3;
                        render_x_now =
                            7'd22 + ((data_count - 9'd42) << 1);
                    end
                end

                // Status region: 54 columns, two pages.
                2: begin
                    if (data_count < 9'd27) begin
                        render_page_now = 3'd4;
                        render_x_now =
                            7'd37 + ({1'b0, data_count[5:0]} << 1);
                    end
                    else begin
                        render_page_now = 3'd5;
                        render_x_now =
                            7'd37 + ((data_count - 9'd27) << 1);
                    end
                end

                default: begin
                    render_page_now = 3'd0;
                    render_x_now = 7'd0;
                end

            endcase
        end
    end

    // ------------------------------------------------
    // DISPLAY TRANSACTION STATE MACHINE
    // ------------------------------------------------

    always @(posedge clk) begin

        if (rst) begin

            state <= IDLE;
            command_index <= 0;
            data_count <= 0;
            data_last <= 0;

            pending_start <= 0;
            value_latched <= 0;

            first_draw_done <= 0;
            full_redraw <= 0;
            active_section <= 0;
            do_status <= 0;

            last_cm <= 0;
            last_balanced <= 0;

            display_done <= 0;
            display_error <= 0;

            master_start <= 0;
            control_in <= 8'h00;
            data0_in <= 8'h00;
            data1_in <= 8'h00;
            payload_len <= 0;

        end
        else begin

            master_start <= 0;

            if (start && state != IDLE)
                pending_start <= 1'b1;

            case (state)

                IDLE: begin

                    display_done <= 0;

                    if (start || pending_start) begin

                        pending_start <= 0;
                        value_latched <= display_value;

                        command_index <= 0;
                        data_count <= 0;
                        display_error <= 0;

                        if (!first_draw_done) begin

                            // Initial complete frame, including blank pages.
                            full_redraw <= 1'b1;
                            data_last <= 9'd511;
                            do_status <= 0;
                            state <= SEND;

                        end
                        else if ((current_cm != last_cm) ||
                                 (current_balanced != last_balanced)) begin

                            full_redraw <= 1'b0;

                            do_status <=
                                (current_balanced != last_balanced);

                            if (current_cm != last_cm) begin
                                active_section <= 2'd1;
                                data_last <= 9'd83;
                            end
                            else begin
                                active_section <= 2'd2;
                                data_last <= 9'd53;
                            end

                            state <= SEND;

                        end

                    end
                end

                SEND: begin

                    master_start <= 1'b1;

                    if (command_index < 6) begin

                        control_in <= 8'h00;
                        payload_len <= 1'b0;
                        data1_in <= 8'h00;

                        if (full_redraw) begin

                            case (command_index)
                                0: data0_in <= 8'h21;
                                1: data0_in <= 8'h00;
                                2: data0_in <= 8'h7F;
                                3: data0_in <= 8'h22;
                                4: data0_in <= 8'h00;
                                5: data0_in <= 8'h07;
                                default: data0_in <= 8'h00;
                            endcase

                        end
                        else begin

                            case (command_index)

                                0: data0_in <= 8'h21;

                                1: begin
                                    case (active_section)
                                        0: data0_in <= 8'd25;
                                        1: data0_in <= 8'd22;
                                        2: data0_in <= 8'd37;
                                        default: data0_in <= 8'd0;
                                    endcase
                                end

                                2: begin
                                    case (active_section)
                                        0: data0_in <= 8'd102;
                                        1: data0_in <= 8'd105;
                                        2: data0_in <= 8'd90;
                                        default: data0_in <= 8'd0;
                                    endcase
                                end

                                3: data0_in <= 8'h22;

                                4: begin
                                    case (active_section)
                                        0: data0_in <= 8'd0;
                                        1: data0_in <= 8'd2;
                                        2: data0_in <= 8'd4;
                                        default: data0_in <= 8'd0;
                                    endcase
                                end

                                5: begin
                                    case (active_section)
                                        0: data0_in <= 8'd1;
                                        1: data0_in <= 8'd3;
                                        2: data0_in <= 8'd5;
                                        default: data0_in <= 8'd0;
                                    endcase
                                end

                                default: data0_in <= 8'h00;

                            endcase
                        end

                    end
                    else begin

                        control_in <= 8'h40;
                        payload_len <= 1'b1;

                        data0_in <= render_byte(
                            render_page_now,
                            render_x_now,
                            value_latched,
                            balanced
                        );

                        data1_in <= render_byte(
                            render_page_now,
                            render_x_now + 7'd1,
                            value_latched,
                            balanced
                        );

                    end

                    state <= WAIT_I2C;

                end

                WAIT_I2C: begin

                    if (master_done) begin

                        if (master_ack_error) begin

                            display_error <= 1'b1;
                            state <= FINISHED;

                        end
                        else if (command_index < 6) begin

                            command_index <= command_index + 1'b1;
                            state <= SEND;

                        end
                        else if (data_count == data_last) begin

                            // If distance and status both changed, update status next.
                            if (!full_redraw &&
                                active_section == 2'd1 &&
                                do_status) begin

                                active_section <= 2'd2;
                                do_status <= 1'b0;

                                command_index <= 0;
                                data_count <= 0;
                                data_last <= 9'd53;

                                state <= SEND;

                            end
                            else begin
                                state <= FINISHED;
                            end

                        end
                        else begin

                            data_count <= data_count + 1'b1;
                            state <= SEND;

                        end

                    end
                end

                FINISHED: begin

                    display_done <= 1'b1;

                    // Only mark values as displayed after a successful transfer.
                    if (!display_error) begin
                        first_draw_done <= 1'b1;
                        last_cm <= value_latched / 5800;
                        last_balanced <= balanced;
                    end

                    full_redraw <= 1'b0;
                    state <= IDLE;

                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule



module i2c_master_multi #(
    parameter CLK_FREQ_HZ = 100_000_000,
    parameter I2C_FREQ_HZ = 100_000,
    parameter [6:0] OLED_ADDR = 7'h3C
)(
    input wire clk,
    input wire rst,
    input wire start,

    input wire [7:0] control_in,
    input wire [7:0] data0_in,
    input wire [7:0] data1_in,
    input wire payload_len,  // 0 = one byte, 1 = two bytes

    output reg busy,
    output reg done,
    output reg ack_error,

    inout wire scl,
    inout wire sda
);

    localparam integer HALF_DIV =
        CLK_FREQ_HZ / (I2C_FREQ_HZ * 2);

    localparam integer CW =
        (HALF_DIV <= 1) ? 1 : $clog2(HALF_DIV);

    reg [CW-1:0] clk_count;
    reg scl_low, sda_low;

    assign scl = scl_low ? 1'b0 : 1'bz;
    assign sda = sda_low ? 1'b0 : 1'bz;

    localparam IDLE       = 0,
               START_A    = 1,
               START_B    = 2,
               BIT_LOW    = 3,
               BIT_HIGH   = 4,
               ACK_LOW    = 5,
               ACK_HIGH   = 6,
               ACK_SAMPLE = 7,
               STOP_LOW   = 8,
               STOP_HIGH  = 9,
               STOP_END   = 10;

    reg [3:0] state;

    reg [7:0] control_reg;
    reg [7:0] data0_reg;
    reg [7:0] data1_reg;
    reg [7:0] tx_byte;

    reg payload_len_reg;
    reg [1:0] byte_index;
    reg [2:0] bit_count;

    // Byte sequence:
    // 0 = OLED address + write
    // 1 = control byte
    // 2 = first payload byte
    // 3 = optional second payload byte

    function [7:0] get_byte;
        input [1:0] index;
        input [7:0] control;
        input [7:0] data0;
        input [7:0] data1;
        begin
            case (index)
                0: get_byte = {OLED_ADDR, 1'b0};
                1: get_byte = control;
                2: get_byte = data0;
                3: get_byte = data1;
                default: get_byte = 8'h00;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            state           <= IDLE;
            clk_count       <= 0;

            control_reg     <= 0;
            data0_reg       <= 0;
            data1_reg       <= 0;
            payload_len_reg <= 0;
            tx_byte         <= 0;

            byte_index      <= 0;
            bit_count       <= 0;

            scl_low         <= 0;
            sda_low         <= 0;

            busy            <= 0;
            done            <= 0;
            ack_error       <= 0;
        end else begin
            done <= 0;

            case (state)

                IDLE: begin
                    scl_low   <= 0;
                    sda_low   <= 0;
                    busy      <= 0;
                    clk_count <= 0;

                    if (start && !busy) begin
                        control_reg     <= control_in;
                        data0_reg       <= data0_in;
                        data1_reg       <= data1_in;
                        payload_len_reg <= payload_len;

                        tx_byte <= get_byte(
                            0, control_in, data0_in, data1_in
                        );

                        byte_index <= 0;
                        bit_count  <= 7;

                        busy      <= 1;
                        ack_error <= 0;
                        state     <= START_A;
                    end
                end

                default: begin
                    if (clk_count == HALF_DIV-1) begin
                        clk_count <= 0;

                        case (state)

                            START_A: begin
                                scl_low <= 0;
                                sda_low <= 0;
                                state <= START_B;
                            end

                            START_B: begin
                                scl_low <= 0;
                                sda_low <= 1;
                                state <= BIT_LOW;
                            end

                            BIT_LOW: begin
                                scl_low <= 1;
                                sda_low <= ~tx_byte[bit_count];
                                state <= BIT_HIGH;
                            end

                            BIT_HIGH: begin
                                scl_low <= 0;

                                if (bit_count == 0)
                                    state <= ACK_LOW;
                                else begin
                                    bit_count <= bit_count - 1'b1;
                                    state <= BIT_LOW;
                                end
                            end

                            ACK_LOW: begin
                                scl_low <= 1;
                                sda_low <= 0;
                                state <= ACK_HIGH;
                            end

                            ACK_HIGH: begin
                                scl_low <= 0;
                                sda_low <= 0;
                                state <= ACK_SAMPLE;
                            end

                            ACK_SAMPLE: begin
                                scl_low <= 1;

                                if (sda !== 1'b0)
                                    ack_error <= 1;

                                if (
                                    (byte_index == 2 && !payload_len_reg) ||
                                    (byte_index == 3 && payload_len_reg)
                                ) begin
                                    state <= STOP_LOW;
                                end else begin
                                    byte_index <= byte_index + 1'b1;

                                    tx_byte <= get_byte(
                                        byte_index + 1'b1,
                                        control_reg,
                                        data0_reg,
                                        data1_reg
                                    );

                                    bit_count <= 7;
                                    state <= BIT_LOW;
                                end
                            end

                            STOP_LOW: begin
                                scl_low <= 1;
                                sda_low <= 1;
                                state <= STOP_HIGH;
                            end

                            STOP_HIGH: begin
                                scl_low <= 0;
                                sda_low <= 1;
                                state <= STOP_END;
                            end

                            STOP_END: begin
                                scl_low <= 0;
                                sda_low <= 0;

                                busy  <= 0;
                                done  <= 1;
                                state <= IDLE;
                            end

                            default: begin
                                state <= IDLE;
                            end

                        endcase
                    end else begin
                        clk_count <= clk_count + 1'b1;
                    end
                end

            endcase
        end
    end

endmodule
module oled_init (
    input wire clk,
    input wire rst,

    output reg init_done,
    output reg init_error,

    output reg master_start,
    output reg [7:0] control_in,
    output reg [7:0] data0_in,
    output reg [7:0] data1_in,
    output reg payload_len,

    input wire master_busy,
    input wire master_done,
    input wire master_ack_error
);

    localparam IDLE       = 2'd0;
    localparam WAIT_MASTER = 2'd1;
    localparam FINISHED   = 2'd2;

    reg [1:0] state;
    reg [4:0] command_index;

    // Each entry contains:
    // {payload_len, data1, data0}
    // payload_len = 0: one command byte
    // payload_len = 1: command byte + parameter

    function [16:0] get_command;
        input [4:0] index;
        begin
            case (index)
                0:  get_command = {1'b0, 8'h00, 8'hAE};
                1:  get_command = {1'b1, 8'h80, 8'hD5};
                2:  get_command = {1'b1, 8'h3F, 8'hA8};
                3:  get_command = {1'b1, 8'h00, 8'hD3};
                4:  get_command = {1'b0, 8'h00, 8'h40};
                5:  get_command = {1'b1, 8'h14, 8'h8D};
                6:  get_command = {1'b1, 8'h00, 8'h20};
                7:  get_command = {1'b0, 8'h00, 8'hA1};
                8:  get_command = {1'b0, 8'h00, 8'hC8};
                9:  get_command = {1'b1, 8'h12, 8'hDA};
                10: get_command = {1'b1, 8'hCF, 8'h81};
                11: get_command = {1'b1, 8'hF1, 8'hD9};
                12: get_command = {1'b1, 8'h40, 8'hDB};
                13: get_command = {1'b0, 8'h00, 8'hA4};
                14: get_command = {1'b0, 8'h00, 8'hA6};
                15: get_command = {1'b0, 8'h00, 8'hAF};

                default: get_command = 17'd0;
            endcase
        end
    endfunction

    reg [16:0] command_word;

    always @(posedge clk) begin
        if (rst) begin
            state          <= IDLE;
            command_index  <= 0;

            init_done      <= 0;
            init_error     <= 0;

            master_start   <= 0;
            control_in     <= 8'h00;
            data0_in       <= 0;
            data1_in       <= 0;
            payload_len    <= 0;

            command_word   <= 0;
        end else begin

            // Default: start is a one-clock pulse
            master_start <= 0;

            case (state)

                IDLE: begin
                    if (command_index < 16) begin
                        command_word = get_command(command_index);

                        control_in  <= 8'h00;
                        payload_len <= command_word[16];
                        data1_in    <= command_word[15:8];
                        data0_in    <= command_word[7:0];

                        master_start <= 1;
                        state <= WAIT_MASTER;
                    end else begin
                        state <= FINISHED;
                    end
                end

                WAIT_MASTER: begin
                    if (master_done) begin
                        if (master_ack_error)
                            init_error <= 1;

                        if (command_index == 15) begin
                            command_index <= 16;
                            state <= IDLE;
                        end else begin
                            command_index <= command_index + 1'b1;
                            state <= IDLE;
                        end
                    end
                end

                FINISHED: begin
                    init_done <= 1;
                    state <= FINISHED;
                end

                default: begin
                    state <= IDLE;
                end

            endcase
        end
    end

endmodule
module i2c_master #(
    parameter CLK_FREQ_HZ = 100_000_000,
    parameter I2C_FREQ_HZ = 100_000,
    parameter [6:0] OLED_ADDR = 7'h3C
)(
    input wire clk,
    input wire rst,
    input wire start,
    input wire [7:0] data_in,
    output reg busy,
    output reg done,
    output reg ack_error,
    inout wire scl,
    inout wire sda
);

    localparam integer HALF_DIV =
        CLK_FREQ_HZ / (I2C_FREQ_HZ * 2);

    localparam integer CW =
        (HALF_DIV <= 1) ? 1 : $clog2(HALF_DIV);

    reg [CW-1:0] clk_count;
    reg scl_low, sda_low;

    assign scl = scl_low ? 1'b0 : 1'bz;
    assign sda = sda_low ? 1'b0 : 1'bz;

    localparam IDLE       = 0,
               START_A    = 1,
               START_B    = 2,
               BIT_LOW    = 3,
               BIT_HIGH   = 4,
               ACK_LOW    = 5,
               ACK_HIGH   = 6,
               ACK_SAMPLE = 7,
               STOP_LOW   = 8,
               STOP_HIGH  = 9,
               STOP_END   = 10;

    reg [3:0] state;

    reg [7:0] data_reg;
    reg [7:0] tx_byte;

    reg [1:0] byte_index;
    reg [2:0] bit_count;

    function [7:0] get_byte;
        input [1:0] index;
        input [7:0] payload;
        begin
            case (index)
                0: get_byte = {OLED_ADDR, 1'b0};
                1: get_byte = 8'h00;
                2: get_byte = payload;
                default: get_byte = 8'h00;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            state       <= IDLE;
            clk_count   <= 0;
            data_reg    <= 0;
            tx_byte     <= 0;
            byte_index  <= 0;
            bit_count   <= 0;

            scl_low     <= 0;
            sda_low     <= 0;

            busy        <= 0;
            done        <= 0;
            ack_error   <= 0;
        end else begin
            done <= 0;

            case (state)

                IDLE: begin
                    scl_low <= 0;
                    sda_low <= 0;
                    busy <= 0;
                    clk_count <= 0;

                    if (start) begin
                        data_reg <= data_in;
                        tx_byte <= get_byte(0, data_in);
                        byte_index <= 0;
                        bit_count <= 7;

                        busy <= 1;
                        ack_error <= 0;
                        state <= START_A;
                    end
                end

                default: begin

                    if (clk_count == HALF_DIV-1) begin
                        clk_count <= 0;

                        case (state)

                            START_A: begin
                                scl_low <= 0;
                                sda_low <= 0;
                                state <= START_B;
                            end

                            START_B: begin
                                scl_low <= 0;
                                sda_low <= 1;
                                state <= BIT_LOW;
                            end

                            BIT_LOW: begin
                                scl_low <= 1;
                                sda_low <= ~tx_byte[bit_count];
                                state <= BIT_HIGH;
                            end

                            BIT_HIGH: begin
                                scl_low <= 0;

                                if (bit_count == 0) begin
                                    state <= ACK_LOW;
                                end else begin
                                    bit_count <= bit_count - 1'b1;
                                    state <= BIT_LOW;
                                end
                            end

                            ACK_LOW: begin
                                scl_low <= 1;
                                sda_low <= 0;
                                state <= ACK_HIGH;
                            end

                            ACK_HIGH: begin
                                scl_low <= 0;
                                state <= ACK_SAMPLE;
                            end

                            ACK_SAMPLE: begin
                                scl_low <= 1;

                                if (sda !== 1'b0)
                                    ack_error <= 1;

                                if (byte_index == 2) begin
                                    state <= STOP_LOW;
                                end else begin
                                    byte_index <= byte_index + 1'b1;
                                    tx_byte <= get_byte(
                                        byte_index + 1'b1,
                                        data_reg
                                    );
                                    bit_count <= 7;
                                    state <= BIT_LOW;
                                end
                            end

                            STOP_LOW: begin
                                scl_low <= 1;
                                sda_low <= 1;
                                state <= STOP_HIGH;
                            end

                            STOP_HIGH: begin
                                scl_low <= 0;
                                sda_low <= 1;
                                state <= STOP_END;
                            end

                            STOP_END: begin
                                scl_low <= 0;
                                sda_low <= 0;

                                busy <= 0;
                                done <= 1;
                                state <= IDLE;
                            end

                            default: state <= IDLE;

                        endcase

                    end else begin
                        clk_count <= clk_count + 1'b1;
                    end
                end

            endcase
        end
    end

endmodule

