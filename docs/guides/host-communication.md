# Host communication

## Description

A design talks to the host over the JTAG cable already used to program it. No serial adapter, wiring or extra pin(s) is/are needed. Two parts are intended for use:

|             |                                                                               |
| ----------- | ----------------------------------------------------------------------------- |
| `Jtag_uart` | a byte console between the design and a terminal on the host                  |
| `Probe`     | the host reads an internal signal, or writes a control value, with no address |

The path from a program on the host to a part in the design:

```mermaid
flowchart LR
  subgraph host["the host"]
    terminal["quartzite terminal<br/>(nios2-terminal)"]
    ocaml["an OCaml program using<br/>Jtag_master.connect, Probe.Host"]
    sc["system-console"]
    ocaml --> sc
  end
  blaster["USB-Blaster<br/>(cable to program the board)"]
  subgraph fpga["the FPGA"]
    hub["JTAG hub<br/>(added by Quartus)"]
    uart["Jtag_uart"]
    master["Jtag_master"]
    probe["Probe"]
    hub --> uart
    hub --> master
    hub --> probe
  end
  terminal --> blaster
  sc --> blaster
  blaster --> hub
```

Quartus adds the hub when it compiles a design that has one of these parts. The hub connects the board's JTAG pins to each part in the design that uses them, so the design does not route the JTAG pins itself.

For a register map the host reads and writes, Avalon buses and system-console scripts, see [Host communication: advanced](host-communication-advanced.md).

## Which boards support it

Every supported board: the JTAG cable is how a board is programmed. Both parts use Intel IP that comes with Quartus. See the [board pages](../boards/README.md).

## Example design

### A console: `Jtag_uart`

`Jtag_uart` sends and receives bytes between the design and a terminal on the host, over the JTAG cable. The host end is `nios2-terminal`, which ships with Quartus, and can be run with `quartzite terminal`. Intel's `altera_avalon_jtag_uart` is an Avalon-MM slave, and a small state machine in `Jtag_uart` drives it.

It runs on every supported board. The example is [`examples/common/jtag_console`](../../examples/common/jtag_console), built for the board in `BOARD`. It sends a greeting at power-up and on each press of the first key, echoes every byte it receives, and shows the last byte on the two rightmost displays.

Consider the snippet below:

```ocaml
let tx = { With_valid.valid = wire 1; value = wire 8 } in
let uart = Jtag_uart.create scope domain ~tx in
let hello = Jtag_uart.puts domain ~trigger ~ready:uart.tx_ready "Hello from the FPGA!\r\n" in
tx.valid <== (hello.valid |: uart.rx.valid);
tx.value <== mux2 hello.valid hello.value uart.rx.value
```

- `uart.rx` is valid for one cycle per byte received
- A byte is sent on a cycle where `tx.valid` and `uart.tx_ready` are both high
- `puts` sends a fixed string each time `trigger` pulses. A trigger while a string is currently being sent is ignored

`Design.Make` provides `Jtag_uart.create` with the board's family and device filled in. Combine `Jtag_uart.message_policy` into the design's policy. It allows four warnings the IP causes in every compile.

On the host:

```console
$ cd examples/common/jtag_console
$ make program
$ make terminal    # or: quartzite terminal
nios2-terminal: connected to hardware target using JTAG UART on cable
nios2-terminal: "USB-Blaster [USB-0]", device 1, instance 0
nios2-terminal: (Use the IDE stop button or Ctrl-C to terminate)

Hello from the FPGA! Type something and it comes back.
```

What you type is sent to the board, and the echo appears as you type. Ctrl-C or Ctrl-D quits. Closing the terminal window quits too, and if nios2-terminal is stopped some other way, `quartzite terminal` returns its exit status.

nios2-terminal sends Enter as a carriage return (`\r`) alone. The examples follow each echoed carriage return with a line feed (`\n`).

### A probe: `Probe`

`Probe` reads an internal signal, or writes a control value, on a running design. The signal doesn't need any address or register file. Each `probe` or `source` is one `altsource_probe` instance (Intel's In-System Sources and Probes megafunction).

Use `Jtag_master` for anything that fits a register map or is accessed often. Use a probe to reach something not in any register map, such as a state machine's state or an internal counter, with a one-line change at the signal.

```ocaml
let create scope (i : Signal.t I.t) =
  let rate =
    Probe.source scope ~clock:i.clock ~name:"rate" ~default:(Bits.of_int ~width:8 1)
  in
  let count = (* steps by [rate] 50 times a second *) in
  let cycles = Utilities.free_running_counter ~clock:i.clock ~clear:i.clear ~enable:vdd ~width:32 in
  let (_ : Signal.t) = Probe.probe scope ~clock:i.clock ~name:"cycles" cycles in
  { empty_output with leds = Probe.probe scope ~clock:i.clock ~name:"count" count }
```

`probe` returns its signal unchanged, so it can wrap a value inline. A probe whose result is discarded is kept too, and so is a signal that nothing else reads, like `cycles` in the snippet above. `source` returns a signal that holds `default` until the host writes it.

Combine `Probe.message_policy` into the design's policy. It allows warning 12241, which each instance raises for its JTAG ports.

## Simulating it

`Board_sim` replaces the JTAG UART with `Jtag_uart.Model`, a model of Intel's slave with no host attached, so a design that sends bytes runs in simulation and its bytes are dropped. A test that needs a host drives `Jtag_uart.driver` against `Model` directly, like `test/test_jtag_uart.ml` does.

In simulation, a probe is its signal and a source is the constant `default`.

## Compiling it

The JTAG pins get false paths. Each part has a message policy to combine into the design's own: `Jtag_uart.message_policy` allows the four warnings that the IP always raises, and `Probe.message_policy` allows 12241, which each probe raises for its JTAG ports.

## Misc

[Host communication: advanced](host-communication-advanced.md) has more details such as:

- Avalon-MM and Avalon-ST interfaces, `Register_file` and the simulation master
- `Jtag_master`, for a register map the host reads and writes from OCaml
- system-console by hand and from a script, for the UART and for probes
- the design decisions behind each part
