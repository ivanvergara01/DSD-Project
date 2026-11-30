`timescale 1ns / 1ps

module oled_top (
    input wire clk,
    input wire rst,

    // Distance value from BBa
    input wire [31:0] display_value,
    input wire refresh,

    // OLED I2C interface
    inout wire oled_scl,
    inout wire oled_sda,

    // Status signals
    output wire init_done,
    output wire init_error,
    output wire display_done,
    output wire display_error
);

    wire init_master_start;
    wire [7:0] init_control;
    wire [7:0] init_data0;
    wire [7:0] init_data1;
    wire init_payload_len;

    wire display_master_start;
    wire [7:0] display_control;
    wire [7:0] display_data0;
    wire [7:0] display_data1;
    wire display_payload_len;

    wire master_start;
    wire [7:0] control_in;
    wire [7:0] data0_in;
    wire [7:0] data1_in;
    wire payload_len;

    wire master_busy;
    wire master_done;
    wire master_ack_error;

    reg init_started;

    wire display_start =
        init_done && (!init_started || refresh);

    always @(posedge clk) begin
        if (rst)
            init_started <= 1'b0;
        else if (init_done)
            init_started <= 1'b1;
    end

    oled_init init_controller (
        .clk(clk),
        .rst(rst),
        .init_done(init_done),
        .init_error(init_error),
        .master_start(init_master_start),
        .control_in(init_control),
        .data0_in(init_data0),
        .data1_in(init_data1),
        .payload_len(init_payload_len),
        .master_busy(master_busy),
        .master_done(master_done),
        .master_ack_error(master_ack_error)
    );

    oled_display display_controller (
        .clk(clk),
        .rst(rst),
        .start(display_start),
        .display_value(display_value),
        .display_done(display_done),
        .display_error(display_error),
        .master_start(display_master_start),
        .control_in(display_control),
        .data0_in(display_data0),
        .data1_in(display_data1),
        .payload_len(display_payload_len),
        .master_busy(master_busy),
        .master_done(master_done),
        .master_ack_error(master_ack_error)
    );

    assign master_start =
        init_done ? display_master_start : init_master_start;

    assign control_in =
        init_done ? display_control : init_control;

    assign data0_in =
        init_done ? display_data0 : init_data0;

    assign data1_in =
        init_done ? display_data1 : init_data1;

    assign payload_len =
        init_done ? display_payload_len : init_payload_len;

    i2c_master_multi #(
        .CLK_FREQ_HZ(100_000_000),
        .I2C_FREQ_HZ(400_000),
        .OLED_ADDR(7'h3C)
    ) i2c_master (
        .clk(clk),
        .rst(rst),
        .start(master_start),
        .control_in(control_in),
        .data0_in(data0_in),
        .data1_in(data1_in),
        .payload_len(payload_len),
        .busy(master_busy),
        .done(master_done),
        .ack_error(master_ack_error),
        .scl(oled_scl),
        .sda(oled_sda)
    );

endmodule

