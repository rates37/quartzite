module popcount #(
    parameter WIDTH = 10
) (
    input  wire [WIDTH-1:0] data,
    output reg  [3:0]       count
);

  integer index;

  always @* begin
    count = 4'd0;
    for (index = 0; index < WIDTH; index = index + 1) begin
      count = count + data[index];
    end
  end

endmodule
