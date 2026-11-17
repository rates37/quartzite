# Host communication: advanced

## Avalon

Avalon is the bus every piece of Intel IP and every Platform Designer system uses. Avalon-MM is memory-mapped: a master issues reads and writes, and a slave answers them. Avalon-ST is the streaming interface. No opam package covers Avalon, so `Quartzite.Avalon` provides it.

The module only depends on Hardcaml and `hardcaml_step_testbench`, so it might move into a standalone package like `hardcaml_avalon` later (but for now it's bundled in this repo).

### Interfaces are functors over their widths

Widths differ per connection, and Hardcaml has no zero-width signal, so each interface comes from a functor:

```ocaml
module Bus = Quartzite.Avalon.Mm.Make (struct
    let address_bits = 4
    let data_bits = 32
    let burst_bits = 1
  end)

(* Bus.Master_to_slave.t: address, read, write, writedata, byteenable, burstcount *)
(* Bus.Slave_to_master.t: readdata, readdatavalid, waitrequest *)
```

`Avalon.St.Make` takes `data_bits` and `empty_bits` and gives `Source` and `Sink`. The sink's `ready` uses ready latency 0.

`data_bits` must be a multiple of 8, because `byteenable` has one bit per byte. Otherwise `Mm.Make` will raise at link time.

### Addresses are word addresses

A slave's `address` counts `data_bits`-wide words: address 1 is the second word. This is the Avalon default for a slave. Platform Designer converts the byte addresses a master issues, so System Console's `master_read_32 $m 0x04` reaches slave word address 1. A host accessor multiplies a register's word address by `data_bits / 8`.

### `waitrequest` and pipelined reads

Two parts of Avalon-MM are common sources of error. Both are modelled from the start:

- `waitrequest`: While it is high, the slave accepts nothing, and the master holds its command unchanged. A command is accepted on the first cycle `waitrequest` is low
- `readdatavalid`: Read data arrives any number of cycles after the read was accepted, and the master may issue more commands in the meantime. Data returns in the order the reads were accepted

A fixed-latency implementation would need each consumer rewritten once pipelining was added, so the register file and the simulation master both handle variable latency.

### `Register_file`: named registers on the bus

```ocaml
module Registers = Avalon.Register_file.Make (Bus)

let leds_and_switches ~clock ~clear ~switches m2s =
  let s2m, written =
    Registers.create
      ~clock
      ~clear
      ~registers:
        [ { name = "leds"; width = 10; access = `Read_write Fn.id }
        ; { name = "switches"; width = 10; access = `Read_only switches }
        ]
      m2s
  in
  s2m, List.nth_exn written 0
```

Register `i` in the list sits at word address `i`. `Avalon.Register_file.address` looks one up by name.

| Access              | A write                  | A read           | `written` gives                 |
| ------------------- | ------------------------ | ---------------- | ------------------------------- |
| `` `Read_only s ``  | ignored                  | `s`              | `s`                             |
| `` `Read_write f `` | stores the enabled bytes | the stored value | `f` applied to the stored value |
| `` `Write_only ``   | stores the enabled bytes | 0                | the stored value                |

Other choices:

- An address past the last register reads 0 and ignores writes. Avalon doesn't support an error response for a slave to return, and a host probing the map does not hang
- Reads return the value at the cycle the read is accepted, `read_latency` cycles later (default 1). A latency above 1 adds pipeline registers on the read path, which helps timing on a register file with many entries
- `?stall` drives `waitrequest`. A design raises it while it cannot take a command. A test raises it to inject stalls
- No bursts. The slave ignores `burstcount`. Platform Designer issues single-word transfers to a slave whose component declares no `burstcount` port.
- Behind a Platform Designer interconnect, the slave is a component that is written by hand. quartzite does not generate the `_hw.tcl`. Its Avalon interface needs `addressUnits WORDS`, `readLatency` set to the `read_latency` you passed, and a `waitrequest` port. Leave `readdatavalid` undeclared, because the fixed latency covers it. The file starts with `package require -exact qsys <version>`, and the version is the component API's, not Quartus'. Use the newest one your install provides. This command lists them:

  ```bash
  qsys-script --cmd='puts [package versions qsys]'
  ```

  For example, Quartus Prime Lite 18.1 lists 12.0 to 16.1, so a component for it starts with `package require -exact qsys 16.1`. A component naming a version the install doesn't list still shows up in `ip-catalog`, but `qsys-script` cannot add it to a system, and `add_instance` fails with an error stating "No module type named". Pass the component's directory followed by `$` (the built-in IP) as `--search-path` to `qsys-script` and `qsys-generate`, and set the project's `IP_SEARCH_PATHS` to the directory with `/*` on the end, e.g., `"C:/path/to/component/*"`, so the compile can find it when it generates the system.
- Registers clear to 0 on `clear`.
- `create` raises on:
  - a duplicate name
  - a width outside 1 to `data_bits`
  - a `` `Read_only `` signal whose width differs from the declared one
  - more registers than `address_bits` reaches
  - `read_latency` below 1

### `Sim_master`: testing a slave without a bus

`Avalon.Sim_master (Bus)` drives a slave from a `hardcaml_step_testbench` testbench:

```ocaml
module Master = Avalon.Sim_master (Bus)

let sim = Sim.create circuit in
let master =
  Master.create
    ~master_to_slave:(Cyclesim.inputs sim).bus
    ~slave_to_master:(Cyclesim.outputs ~clock_edge:Before sim).bus
    ()
in
Master.Step.run_until_finished () ~simulator:sim ~testbench:(fun () ->
  let open Master.Step.Let_syntax in
  let%bind () = Master.write master ~address:0 0x3FF in
  Master.read master ~address:1)
```

Read the slave's outputs before the clock edge, so `waitrequest` is read in the same cycle as the command it stalls. `Master.run` takes a list of commands, issues the next one as soon as the previous one is accepted, and collects read data in parallel, so several reads are outstanding at once. It raises if a command waits, or read data does not arrive, for `timeout_cycles` (default 1000). `stalled_cycles` counts the cycles commands waited.

`test/test_avalon.ml` runs a register file through writes, partial byte writes and reads, with `waitrequest` held high two cycles in every five. It also checks that four reads at read latency 4 take three cycles more than at latency 1, which only holds if the reads overlap.

## `Jtag_master`

`Jtag_master` gives a host program read and write access to a running design's Avalon-MM address space over the board's USB-Blaster. It runs on both boards. The examples are [`examples/de10_lite/jtag_registers`](../../examples/de10_lite/jtag_registers) and [`examples/de2_115/jtag_registers`](../../examples/de2_115/jtag_registers):

```bash
cd examples/de10_lite/jtag_registers
make program      # compile and load the design
make host         # walk the LEDs, read the switches, round-trip 1024 words of RAM
```

### Walkthrough: the `jtag_registers` example

This section walks through the example on a board. First from OCaml and then by typing commands into system-console. The transcripts are from a DE2-115. The DE10-Lite prints the same, with a different device name in the service path and 10 bits of LEDs and switches in place of 18.

#### The address map

The host uses byte addresses. Each register is one 32-bit word so registers sit 4 bytes apart, in the order `registers` lists them in `jtag_registers.ml`:

| Byte address         | Name       | Access         | What it does                                                    |
| -------------------- | ---------- | -------------- | --------------------------------------------------------------- |
| `0x0`                | `magic`    | read only      | always `0x515a0001`, so a host can check which design is loaded |
| `0x4`                | `leds`     | read and write | drives the red LEDs                                             |
| `0x8`                | `switches` | read only      | the slide switches, switch 0 in bit 0                           |
| `0xC`                | `scratch`  | read and write | the low 16 bits show in hex on HEX3 to HEX0                     |
| `0x1000` to `0x1FFF` |            | read and write | 1024 words of block RAM                                         |

#### Load the design and run the host program

From the example's directory, with the board plugged in and powered:

```console
$ cd examples/de2_115/jtag_registers      # or examples/de10_lite/jtag_registers
$ make program                            # compile, then load over JTAG
...
programmed .../examples/de2_115/jtag_registers/build/output_files/jtag_registers.sof
$ make host
Connected to /devices/10CL120(Y|Z)|EP3C120|..@1#USB-0/(link)/JTAG/(110:132 v1 #0)/phy_0/master in 6.531s
Switches: 000000000000101100
LEDs read back as 000000001010101010 after writing 000000001010101010
Block RAM: 1024 words written and read back, 0 mismatches
read32: 2.986ms per access, over 200
write_memory of 1024 words: 916.652ms
read_memory of 1024 words: 541.614ms
```

While it runs, a single lit LED walks across the LEDs, one step every 0.1 s. It then leaves every other LED lit, and HEX3 to HEX0 read `C0DE`. The `Switches` line shows the switches as they were set. Here switches 2, 3 and 5 were up, most significant bit first.

`host.ml` is the host program. All of it is calls like these:

```ocaml
let registers = Jtag_registers.registers ~switches:() ~magic_value:()

let%bind.Or_error master = Jtag_master.connect toolchain () in
let%bind.Or_error switches = Jtag_master.read_register master registers "switches" in
let%bind.Or_error () =
  Jtag_master.write_register master registers "leds" (Bits.of_int ~width:num_leds 0x3FF)
in
Jtag_master.close master
```

`read_register` and `write_register` look up the address by name, so none of the addresses in the table above appear in `host.ml`.

#### The same thing by hand in system-console

system-console is the TCL shell `Jtag_master` drives. It is useful for poking at a design without writing a program. Start it in text mode:

```console
$ /mnt/c/intelFPGA_lite/18.1/quartus/sopc_builder/bin/system-console.exe -cli
```

It prints a banner and then a `%` prompt, after a few seconds. Commands go after the `%`. TCL needs only a few rules here:

- A command is a name followed by its arguments, separated by spaces
- `set m value` stores a value in the variable `m`, and `$m` reads it back
- `[ ... ]` runs the command inside the brackets and puts its result in its place
- `[list a b c]` builds a list of values
- Numbers starting `0x` are hexadecimal

First find the JTAG master and open it. `get_service_paths master` lists every master on every cable. The braces round the result are TCL's way of quoting an item that contains spaces:

```console
% get_service_paths master
{/devices/10CL120(Y|Z)|EP3C120|..@1#USB-0/(link)/JTAG/(110:132 v1 #0)/phy_0/master}
% set m [lindex [get_service_paths master] 0]
/devices/10CL120(Y|Z)|EP3C120|..@1#USB-0/(link)/JTAG/(110:132 v1 #0)/phy_0/master
% open_service master $m
```

`lindex list 0` takes the first item of a list, so `m` now holds the path of the one master. An empty list from `get_service_paths` means the board is not running a design with a JTAG master.

`master_read_32 $m address count` reads `count` words starting at `address`. `master_write_32 $m address value` writes one word (or several when `value` is a list):

```console
% master_read_32 $m 0x0 1
0x515a0001
% master_write_32 $m 0x4 0x3FF
% master_read_32 $m 0x4 1
0x000003ff
% master_read_32 $m 0x8 1
0x0000002c
% master_write_32 $m 0xC 0x1234
% master_write_32 $m 0x1000 [list 1 2 3 0xDEADBEEF]
% master_read_32 $m 0x1000 4
0x00000001 0x00000002 0x00000003 0xdeadbeef
```

After the second command the low 10 LEDs light. After the `0xC` write, HEX3 to HEX0 read `1234`. `0x2c` is binary `101100`, the same switches as in the `make host` run. A write prints nothing on success.

An address must be a multiple of 4:

```console
% master_read_32 $m 0x2 1
master_read_32: Unaligned access not allowed. Base address should respect 32 bit boundaries.
    while executing
"master_read_32 $m 0x2 1"
```

Close the master when done, and press Ctrl-D or close the terminal to leave:

```console
% close_service master $m
```

#### A TCL script

The same commands can go in a file, which system-console runs with `--script` and then exits. `puts` prints a line. This one copies the switches onto the LEDs:

```tcl
# leds.tcl
set m [lindex [get_service_paths master] 0]
open_service master $m
set switches [master_read_32 $m 0x8 1]
puts "switches: $switches"
master_write_32 $m 0x4 $switches
puts "copied the switches onto the LEDs"
close_service master $m
```

```console
$ system-console.exe --script=leds.tcl
...banner...
switches: 0x0000002c
copied the switches onto the LEDs
```

This takes about 10 s, almost all of it system-console starting. A script suits a one-off change. For many accesses, use `Jtag_master`, which starts system-console once and keeps it open.

Under WSL, a Windows system-console cannot open a Linux-style path. Run it from the script's directory and pass the bare file name, as above. The script's directory must also be below `/mnt/`.

### The FPGA side

Intel's `altera_jtag_avalon_master` is a Platform Designer component, so it needs a Platform Designer system to be instantiated in. `Jtag_master.Hardware (Bus).create` writes a minimal one as `jtag_bridge.qsys`: a clock source and the master, with the master's Avalon-MM port exported. The design wires that port to its slave:

```ocaml
module Master = Jtag_master.On_board (Bus)   (* from Design.Make *)

let leds, (_ : Signal.t) =
  Master.create scope domain ~slave:(fun m2s ->
    let s2m, written = Registers.create ~clock ~clear ~registers m2s in
    s2m, List.hd_exn written)
```

`slave` returns the slave's signals and any other value the design needs from inside it. `create` returns that value and the host's reset request.

Decisions / Notes:

- Quartus generates the system: The `.qsys` goes into the project as a `QSYS_FILE` assignment, and Quartus 18.1 generates its HDL during analysis and synthesis, into `db/ip/jtag_bridge/`. No `qsys-generate` step / no cache is needed. The `.qsys` is 3 KB of XML that varies only in the device, family, speed grade and clock frequency, so `Hardware.qsys` writes it as text. Generation adds about 20-30 s to a compile
- The bus is 32 bits wide: the master's data width. `create` raises for any other `data_bits`
- Byte addresses on the host, word addresses at the slave: The exported master issues byte addresses. No interconnect sits between it and the slave, so `create` drops the low two bits itself. The host address `0x4` reaches word 1. Address bits above
  `address_bits + 2` are dropped so the space repeats
- The JTAG pins get false paths: The master's SLD node brings `altera_reserved_tdi`, `_tms` and `_tdo` into timing analysis, which reports them unconstrained otherwise `create` contributes the two `set_false_path` lines
- `Jtag_master.message_policy`: allows warnings 10036, 10230 and 12241, which the generated master causes in every compile. Combine it into the design's policy
- In simulation the master is idle: Cyclesim has no model of the generated HDL. In `Board_sim` the master issues no commands. To test the slave, drive it with `Avalon.Sim_master`, as `examples/de10_lite/jtag_registers/test` does

### The host side

```ocaml
let%bind.Or_error master = Jtag_master.connect toolchain () in
let%bind.Or_error () = Jtag_master.write_register master registers "leds" pattern in
let%bind.Or_error words = Jtag_master.read_memory master ~address:0x1000 ~words:1024 in
Jtag_master.close master
```

`read_register` and `write_register` take the same register list that built the hardware, with `()` for each signal, so the host and the FPGA must agree about the layout. `?base` places a register file elsewhere in the address space.

`connect` starts one `System_console` session and keeps it. system-console takes several seconds to start and a few milliseconds per command once running, so starting it per access would make every access take seconds. The session writes each TCL command to system-console's stdin, wrapped so the result is printed between two sentinel lines, and reads stdout up to the closing one. The startup banner and the `% ` prompts are skipped. A TCL error becomes an `Error`.

Values are `int`, not `int32`. An `int32` is signed, so `0xFFFFFFFF` would read back as -1, and `Avalon.Sim_master` already uses `int`.

### Speed

Measured on a DE10-Lite with Quartus Lite 18.1 under WSL. The DE2-115 gives similar figures to within a few percent:

|                            |                                                 |
| -------------------------- | ----------------------------------------------- |
| `connect`                  | 6.5 s, almost all of it system-console starting |
| `read32`                   | 3.1 ms per access, averaged over 200            |
| `read_memory`, 1024 words  | 0.47 to 0.54 s, about 8 KB/s                    |
| `write_memory`, 1024 words | 0.92 s, about 4 KB/s                            |

That is enough for register access, loading a table or reading back a capture buffer. It is too slow to stream actual data though.

### Possible Future Work

A build-identity register, a read-only word holding a short git SHA and a build timestamp, would let a host check which bitstream a board runs. It is not here yet. A timestamp makes the generated Verilog differ on every build, which breaks the committed goldens and the baseline comparison, so it needs a way to keep tests deterministic first. Perhaps some smart person reading this would like to make a PR to add this :D

## `Probe` in detail

### By hand, in system-console

system-console calls these instances `issp` services. Each service path ends in the instance's four-character ID, which `probes/<name>.sexp` in the build directory gives:

```console
% get_service_paths issp
{/devices/10CL120(Y|Z)|EP3C120|..@1#USB-0/(link)/JTAG/(110:9 v0 #0)/issp_0_9VH3} {/devices/10CL120(Y|Z)|EP3C120|..@1#USB-0/(link)/JTAG/(110:9 v0 #1)/issp_1_IA0G} {/devices/10CL120(Y|Z)|EP3C120|..@1#USB-0/(link)/JTAG/(110:9 v0 #2)/issp_2_EHMD}
% set c [claim_service issp [lindex [get_service_paths issp] 1] mine]
/channels/local/mine/issp_1
% issp_get_instance_info $c
instance_index 1 source_width 1 probe_width 18 instance_name IA0G
% issp_read_probe_data $c
0x1a9ab
% set r [claim_service issp [lindex [get_service_paths issp] 0] mine]
/channels/local/mine/issp_2
% issp_write_source_data $r 0x10
% issp_read_source_data $r
0x10
% close_service issp $c
```

`IA0G` is `count` and `9VH3` is `rate`. `claim_service` takes a library name of your choice, `mine` here, and returns a path to pass to the `issp_` commands. `issp_read_probe_data` reads a probe, `issp_read_source_data` and `issp_write_source_data` read and write a source, and `close_service` releases an instance.

### Decisions / Notes:

- The host side uses system-console: system-console's `issp` service reads and writes the same instances, and one `System_console` session serves every call. A read takes 2 ms. Starting `quartus_stp` for each call would cost a
  process start every time, and make it borderline unusably slow
- Names, IDs and the manifest: `altsource_probe` identifies an instance by a four-character `instance_id`. quartzite hashes it from the name, so it is the same every build and needs no counter. Each probe or source writes `probes/<name>.sexp` into the project. `Probe.Host.connect` reads those and checks them against the board: a missing instance, a different width, or two instances sharing an ID is an error. A manifest from a different build than the one on the board fails at connect time.
- Unused probes are kept: Hardcaml emits only logic that reaches an output port, and a probe instance reaches none. `Rtl_generator` makes the first output port select between two copies of itself on the probes' unused one-bit outputs. The port's value is unchanged, Quartus removes the mux and keeps the instances. A design with no probes generates the same Verilog as before.
- No `noprune` attribute: A signal read only by a probe is kept, because the probe instance consumes it. The `cycles` counter above has no other reader, and it reads correctly on the board.
- Sources are synchronised to `~clock`: (`enable_metastability`), so a written value changes on a clock edge with all its bits together. Probes are sampled in the JTAG clock domain, so a multi-bit value that changes during a read can mix old and new bits.
- In simulation: a probe is its signal and a source is the constant `default`.
- The JTAG pins get false paths: as for `Jtag_master`, from `Sdc.jtag_pin_false_paths`.

## `Jtag_uart` in detail

### From a script

To send and receive from a script, use system-console's `bytestream` service. These are example replies from the example project:

```console
% set c [claim_service bytestream [lindex [get_service_paths bytestream] 0] mine]
% bytestream_send $c [list 0x61 0x0d 0x62]
% bytestream_receive $c 100
0x61 0x0d 0x0a 0x62
```

That is `a`, Enter and `b`, echoed with the line feed added after the carriage return.

`bytestream_receive` returns what has arrived so far, possibly nothing. Poll it, e.g., every 100 ms. After reprogramming, the greeting took more than one 300 ms wait to arrive.

### Decisions

- The IP is generated by Quartus: from a `.qsys` written as text, as for `Jtag_master`. No `ip-generate` step is used since the XML changes minimally.
- The state machine polls: It reads the data register for a received byte, and, when it holds a byte to send, reads the control register for free space and then writes. Each access takes two cycles, because the slave holds `waitrequest` high for the first. The interrupt is not used.
- When nobody is listening, bytes are dropped: With no terminal attached, the 64-byte send FIFO fills and stays full. A byte that finds it full waits up to `drop_after` (default 200 ms), holding `tx_ready` low, and is then dropped. Later bytes are dropped at once while the FIFO stays full, with `tx_ready` high. A design never deadlocks because no host is attached, and it stalls at most once, for `drop_after`.
- In simulation: `Board_sim` replaces the IP with `Jtag_uart.Model`, a Hardcaml model of the slave written from the generated RTL, with no host attached. Tests that need a host drive `Jtag_uart.driver` against `Model` directly.
