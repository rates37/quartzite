# Pong

This example implements the classic game Pong, displayed on a VGA monitor, for one player against a bot (the bot is implemented in hardware). It builds for any supported board with VGA, at least two switches, two keys and four seven-segment displays.

```bash
make -C examples/common/pong program                 # the DE10-Lite is default board
make -C examples/common/pong program BOARD=de2_115   # the DE2-115
```

<img src="../../../docs/img/pong-frame.png" width="640" />

This frame is from the example's simulation, before the first serve, with the score at 0-0.

## Game Play

| Control                            | What it does                                           |
| ---------------------------------- | ------------------------------------------------------ |
| First key (KEY0)                   | hold to move your paddle up                            |
| Second key (KEY1)                  | hold to move your paddle down                          |
| The two lowest switches (SW1, SW0) | the bot's movement speed, 0 (both down) to 3 (both up) |
| Either key (after a game)          | start a new game                                       |

The player's paddle is on the left and the bot's is on the right. The ball starts in the middle, waits a second, and is served towards the player. Each time a side misses the ball, the other side scores a point and the next serve goes towards the side that missed. The first side to 11 wins the game. The ball then disappears and the score stays displayed until a key is pressed.

On a DE10-Lite held upright, with the keys below the displays, KEY0 is the upper key, so the paddle moves the way the key you press is placed.

The score is at the top of the screen. The seven segment displays show it as well.

The level can be changed during a game. It takes effect from the next frame (effectively instantly from the player's perspective).

## The rules

All distances are in screen pixels, and all speeds in pixels per frame. The monitor shows 60 frames a second.

|                                    |                                                                            |
| ---------------------------------- | -------------------------------------------------------------------------- |
| Screen                             | 640 by 480                                                                 |
| Ball                               | 8 by 8                                                                     |
| Paddles                            | 8 wide and 64 tall, with their outer edges 16 from the sides of the screen |
| Your paddle's speed                | 6 while a key is held                                                      |
| The ball's speed across the screen | 3 at each serve, one more after each return, up to 8                       |
| The ball's speed up and down       | 1 to 4, set at each return and each serve                                  |
| The wait before each serve         | 60 frames, one second                                                      |

The ball bounces off the top and bottom of the screen. Where it meets a paddle sets the angle of the return. The paddle is cut into eight sections of 8 pixels, and the section that the ball's centre is in sets the return's speed up or down:

| Section, from the top | 1    | 2    | 3    | 4    | 5      | 6      | 7      | 8      |
| --------------------- | ---- | ---- | ---- | ---- | ------ | ------ | ------ | ------ |
| Return                | 4 up | 3 up | 2 up | 1 up | 1 down | 2 down | 3 down | 4 down |

A ball that only touches the paddle's top or bottom corner, with its centre past the end of the paddle, counts as the end section. So to send the ball steeply, meet it near an end of your paddle. Every return is at an angle: there is no flat return.

A serve goes up or down at 1 or 2. Which one depends on the frame count when the point ended, so the serves vary.

## The bot

The bot's paddle moves at a top speed, and it can see the ball only once the ball has crossed its sight line on the way towards it. Before that, and while the ball moves away, the paddle goes back to the middle of the screen. Once the bot sees the ball, it moves its paddle's centre towards the ball's centre. The level sets both limits:

| Level | SW1, SW0   | The bot's speed | Its sight line | The frames it has to move against a ball at 8 |
| ----- | ---------- | --------------- | -------------- | --------------------------------------------- |
| 0     | down, down | 2               | x = 480        | 16                                            |
| 1     | down, up   | 3               | x = 400        | 26                                            |
| 2     | up, down   | 4               | x = 360        | 31                                            |
| 3     | up, up     | 4               | x = 320        | 36                                            |

The sight line is where the ball's left edge is when the bot starts to move. The last column is how many frames pass, at the ball's top speed, from that line until the ball reaches the bot's paddle.

## How it works

The design is in [`pong.ml`](pong.ml). It has three parts: `Game`, which holds the state and applies the rules, and two VGA layers, `court` and `score`, which draw that state.

### One clock

For simplicity, everything runs on the pixel clock (25.175 MHz) that `Pixel_clock.create` makes from the board's 50 MHz oscillator with a PLL. Because the game and the picture share a clock, the picture can just read the game's registers directly without CDC considerations.

The keys and switches are async inputs to the design, so each one passes through a `Utilities.With_domain.synchronizer` into the pixel clock's domain. The game reads them once per frame.

### Once a frame:

`Game.create` takes a `frame` input, a pulse for one cycle per frame. The game state changes only on that cycle. The design raises it on the first pixel of line 480, the first line below the VGA's visible area, so the state is still for the whole of the visible picture and a frame never shows the ball half way through a move (even though it would be quite hard to see).

On each frame, in this order:

1. Your paddle moves 6 up or down if exactly one key is held, and stops at the edge of the screen.
2. The bot's paddle moves towards its target, by up to its speed.
3. If the game is over and a key has just been pressed, the score goes back to 0-0 and the game resets.
4. Otherwise, if the ball is waiting to be served, the wait counts down by one.
5. Otherwise the ball moves. It moves up or down first, bouncing off the top or bottom. Then it moves across. A return off a paddle overrides a bounce from the same frame, so the return's angle is the one that the ball gets.

### The ball and the paddles

The ball's position is its top left corner, two 10-bit registers. Its speed across is a 4-bit register and its speed up or down a 3-bit one, each with a direction flag. Moving across, on each frame:

- If the ball is about to pass the face of the paddle it is moving towards, and overlaps the paddle up and down, it is returned. It is placed against the paddle's face, turns, speeds up by one, and takes the angle of the section it met.
- Otherwise, if it would go past the edge of the screen, the other side scores. The ball goes back to the middle, to wait for the next serve.
- Otherwise it moves by its speed.

A ball that misses the paddle carries on to the edge of the screen behind it. The point is scored when it gets there, so a miss can be seen.

The section a ball meets is found with seven comparisons, of the ball's centre against each boundary between sections. The count of boundaries above the centre is the section.

The bot's target is the top of a paddle centred on the ball's centre (vertical position), kept on the screen, or the middle of the screen if it cannot see the ball. Its paddle moves by its speed towards the target, and stops on the target.

### Drawing in two layers

The picture is two layers, combined by `Vga.compose` and shown by `Vga.of_layer`:

```ocaml
let vga =
  Vga.of_layer pixel_clock (Vga.compose pixel_clock [ court game ~frame; score game ])
in
```

A layer is a `pixel` function from the raster position, `x` and `y`, to a colour and an `opaque` bit, and a `latency`, the cycles the function takes. `compose` puts the first layer on top: at each pixel the colour is that of the first layer that is opaque there. Both layers here are pure logic on `x`, `y` and the game's registers, so both have latency 0 and nothing needs delaying to line them up.

- The "court" layer is on top. It is white inside the ball and either paddle and grey on the net, and transparent everywhere else. Being inside a box is four comparisons against its edges. The ball is hidden once the game is over. This layer's `pixel` function also asserts the game's `frame` input, at the first pixel of line 480.
- The "score" layer is underneath. It draws each side's score in two digits. It is opaque everywhere, grey on the digits' segments and black elsewhere, so it also doubles as the "background" layer.

Since the court is on top, the ball passes in front of the score rather than behind it. Swapping the two in the list would hide the ball behind the digits.

A digit is drawn the way a seven-segment display draws it. `Seven_segment.of_hex_nibble` gives the seven segments a digit lights, the same ones the board's displays use. Each segment is a box inside the digit, with strokes 4 thick:

```
 aaaaaaaaaa
 f        b
 f        b
 gggggggggg
 e        c
 e        c
 dddddddddd
```

A pixel of the score is lit if, for any of the four digits, it is inside a segment's box and that segment is lit. That is 28 boxes in all, each four comparisons against constants. The score's two decimal digits feed `of_hex_nibble` directly, with no conversion.

On the DE10-Lite the design takes 897 logic elements and 127 registers, and the slowest timing model reaches 35 MHz on the pixel clock, against the 25.175 MHz it needs.

## The tests

The tests are in [`test/`](test).

[`test_pong.ml`](test/test_pong.ml) simulates `Game` on its own, with `frame` held high, so each clock cycle is one frame. `Game.create` takes a `Start.t`, the state the clear leaves the game in, so each test can place the ball, its speed and the paddles where it needs them. The tests check:

- ball bounces off the bottom and top of the screen
- return off your paddle is one faster and takes the angle of the section it met, and a ball below the paddle goes past
- at level 3 the bot returns a slow ball
- at level 0 the bot misses a fast ball, your score increments, and the next serve goes towards the bot
- at level 3 a fast ball sent steeply into a corner beats the bot
- if you miss, the bot scores, and the next serve comes towards you
- your paddle moves 6 a frame and stops at the edge of the screen
- the first side to 11 ends the game, and a key press starts/resets a new game

[`test_picture.ml`](test/test_picture.ml) reads a frame that [`write_frame.ml`](test/write_frame.ml) captures from the whole board in simulation, through the board's VGA pins and a simulated monitor. It checks the pixels at the edges of the ball, the paddles and the net, the lit and unlit segments of the score's digits, and the score on the displays.

```bash
dune test examples/common/pong
```

The frame is written to `_build/default/examples/common/pong/test/frame.ppm`.
