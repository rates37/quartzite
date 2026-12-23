# The device library

## The device library

Skip to [`Part`: what varies between parts](#part-what-varies-between-parts) and [A device module for one part](#a-device-module-for-one-part) if the family exists and you are only adding a part, or skip to [the board library](the-board.md) if the part already exists too.

### The family

The families are listed in `src/core/family.ml`. If your target is already there (`Max_10`, `Cyclone_iv_e`, `Cyclone_iv_gx`, `Cyclone_10_lp`, `Cyclone_v`), use it. `to_string` gives the `.qsf` `FAMILY` line and the PLL's `intended_device_family`, so the string has to be exactly Quartus' spelling. All but `Cyclone_10_lp` have been through a compile.

Adding a constructor is a core edit (expected): the type has no `Other` case by design, so a new family is a new constructor and a new `to_string` implementation.

### The library

`src/devices/myfamily/dune`:

```lisp
(library
 (public_name quartzite.myfamily)
 (name quartzite_myfamily)
 (libraries base hardcaml quartzite)
 (preprocess
  (pps ppx_hardcaml ppx_jane)))
```

Every module in the directory becomes `Quartzite_myfamily.<Module>`.

### `Part`: what varies between `Part`s

A family shares its PLL, attributes and block RAM type. Parts can differ in size. `Part.t` holds what differs, and `Device.Make` turns a value of it into a `Device_intf.S`. Include at least the name, the block RAM count and the IDCODE. MAX 10 also has flash geometry and ADC block counts, since they can vary between MAX 10 parts.

`src/devices/cyclone4/part.ml`:

```ocaml
open! Base

type t =
  { name : string
  ; block_ram_blocks : int
  ; logic_elements : int
  ; multiplier_elements : int
  ; plls : int
  ; jtag_idcode : int
  }
[@@deriving sexp_of, compare, equal]

let ep4ce115 =
  { name = "EP4CE115"
  ; block_ram_blocks = 432
  ; logic_elements = 114_480
  ; multiplier_elements = 532
  ; plls = 4
  ; jtag_idcode = 0x020F70DD
  }
;;
```

The `.mli` documents each field and says where each number came from:

```ocaml
type t =
  { name : string
    (** The part number at the start of the ordering code, e.g., "EP4CE115" in
        "EP4CE115F29C7". *)
  ; block_ram_blocks : int
    (** M9K blocks. The EP4CE115 has 432. A fit report confirms it: memory usage is out of
        3,981,312 bits, 432 times the 9216 bits of an M9K. *)
  ; logic_elements : int
    (** Logic elements, 114,480 on the EP4CE115. [Device.Make] also uses it as the register
        count, since a Cyclone IV E logic element has one register. *)
  ; multiplier_elements : int
    (** Embedded 9-bit multiplier elements, 532 on the EP4CE115 (266 18x18 multipliers often
        quoted). *)
  ; plls : int
  ; jtag_idcode : int
    (** The JTAG IDCODE, as jtagconfig and bin64/pgm_parts.txt give it. [0x020F70DD] for the
        EP4CE115, shared with the EP3C120 and the 10CL120. *)
  }
[@@deriving sexp_of, compare, equal]

(** The part on the DE2-115. *)
val ep4ce115 : t
```

If a number came from a datasheet and not a compile, write a `TODO` on it, or flag it clearly in the PR.

### The PLL and the attributes

`Pll.Make` is the shared `altpll` implementation of `Pll_intf.S`. It is correct for families that use `altpll`: MAX 10, Cyclone IV E and GX, Cyclone 10 LP. The family is its only parameter, because `intended_device_family` is the only parameter that differs.

`src/devices/cyclone4/pll.ml`:

```ocaml
(** The Cyclone IV E PLL (through the altpll megafunction). *)

include Quartzite.Pll.Make (struct
    let family = Quartzite.Family.Cyclone_iv_e

    module Attribute = Attribute
  end)
```

The counter search solves inside `Config.vco_range_hz` (600 to 1300 MHz) and `Config.pfd_range_hz` (5 to 325 MHz). Those are confirmed for MAX 10 and Cyclone IV E. For another `altpll` family, check its handbook gives the same ranges, and confirm with a compile on a real board ([The PLL and memory](on-hardware.md#the-pll-and-memory)).

A family whose PLL is not `altpll`, such as Cyclone V's `altera_pll`, needs its own implementation of `Pll_intf.S`. Write it in the device library, following `Pll.Make` for the solver, the simulation model and the `Build_inputs` contribution of `Sdc.Derive_pll_clocks`.

`Attribute.Make` is shared by every Intel family. Its one parameter is the block RAM type, which `Ram_style.block` names.

`src/devices/cyclone4/attribute.ml`:

```ocaml
(** Quartus synthesis attributes for Cyclone IV E. *)

include Quartzite.Attribute.Make (struct
    let block_ram = Quartzite.Block_ram.M9k
  end)
```

Apply it in the device library.

### `Device.Make`: the family's answers

`Device_intf.S` (in `src/core/device_intf.ml`) holds what differs between one FPGA and another. `Device.Make` fills it in from a `Part.t` and whatever else varies per package or per board. Here is every field and what to write:

| Field                               | Meaning                                                | MAX 10                                                | Cyclone IV E                       |
| ----------------------------------- | ------------------------------------------------------ | ----------------------------------------------------- | ---------------------------------- |
| `family`                            | `Family.t`                                             | `Max_10`                                              | `Cyclone_iv_e`                     |
| `part`                              | part number, checked against the board's ordering code | `P.part.name`                                         | `P.part.name`                      |
| `jtag_idcode`                       | how `doctor` recognises the board                      | `P.part.jtag_idcode`                                  | same                               |
| `block_ram`                         | the dedicated memory block                             | `M9k`                                                 | `M9k`                              |
| `block_ram_blocks`                  | how many the part has                                  | `P.part.block_ram_blocks`                             | same                               |
| `capacity`                          | what the part holds, in the fitter's units             | built from `P.part` and the bank map                  | same                               |
| `memory_primitive`                  | megafunction a ROM instantiates                        | `"altsyncram"`                                        | `"altsyncram"`                     |
| `memory_initialisation_assignments` | `.qsf` settings a memory with contents needs           | `INTERNAL_FLASH_UPDATE_MODE "SINGLE IMAGE WITH ERAM"` | `[]`                               |
| `module Pll`                        | `Pll_intf.S`                                           | this library's `Pll`                                  | this library's `Pll`               |
| `module Attribute`                  | `Attribute_intf.S`                                     | this library's `Attribute`                            | this library's `Attribute`         |
| `configuration_image`               | what `flash` writes                                    | `` `Pof ``                                            | `` `Jic "EPCS64" ``                |
| `pin_banks`                         | bank map, or `None`                                    | `Some Banks_10m50daf484.pin_banks`                    | `Some Banks_ep4ce115f29.pin_banks` |
| `on_die_adc`                        | `(module Adc_intf.S) option`                           | `Some (module Adc)`                                   | `None`                             |
| `user_flash`                        | `(module Ufm_intf.S) option`                           | `Some (module Ufm)`                                   | `None`                             |

`src/devices/cyclone4/device.ml`:

```ocaml
open! Base

(* [open Quartzite] shadows this library's [Pll] and [Attribute] with core's. *)
module Cyclone4_pll = Pll
module Cyclone4_attribute = Attribute
open Quartzite

(* The Cyclone IV E family. A functor over [Part.t] because the M9K count differs between
   parts. [Pll] and [Attribute] are the same for every part.

   Cyclone IV E has no on-die ADC and no user flash. It loads its configuration into SRAM
   at power-up from a serial flash device on the board, so the argument also names that
   device. *)
module Make (P : sig
    val part : Part.t
    val pin_banks : (string * string) list option

    (* The serial configuration device, e.g., "EPCS64". The board designer chooses it, so
       it is an argument and not part data. *)
    val configuration_device : string
  end) =
struct
  let family = Family.Cyclone_iv_e
  let part = P.part.name
  let jtag_idcode = P.part.jtag_idcode
  let pin_banks = P.pin_banks
  let block_ram = Block_ram.M9k
  let block_ram_blocks = P.part.block_ram_blocks
  let memory_primitive = "altsyncram"

  let capacity =
    { Capacity.logic_elements = P.part.logic_elements
    ; (* One register per logic element. The fitter doesn't print total for registers to
         check this against. *)
      registers = P.part.logic_elements
    ; memory_bits = Block_ram.bits block_ram * block_ram_blocks
    ; multipliers = P.part.multiplier_elements
    ; (* The bank map lists the pins that can carry a signal, the total a fit report counts
         pin usage out of. With no map, no pin capacity is declared. *)
      pins = Option.value_map P.pin_banks ~default:0 ~f:List.length
    ; plls = P.part.plls
    }
  ;;

  (* The whole image (memory contents included), loads into SRAM from the serial device, so
     no configuration mode is needed. *)
  let memory_initialisation_assignments = []

  module Pll = Cyclone4_pll
  module Attribute = Cyclone4_attribute

  let configuration_device = P.configuration_device
  let configuration_image = `Jic P.configuration_device
  let on_die_adc = None
  let user_flash = None
end
```

Four fields need particular attention:

`memory_initialisation_assignments`: A family whose configuration lives in on-die flash (MAX 10) only puts memory contents into the flash image in certain modes, and a ROM fails in the fitter without the setting (error 16031 on MAX 10). A family loaded from an external device into SRAM (Cyclone) needs nothing.

`configuration_image`: `` `Pof `` for a part with on-die configuration flash. `` `Jic device `` for a part loaded from a serial flash, naming the device as `quartus_cpf -d` takes it: `EPCS16`, `EPCS64`, `EPCQ64`, and so on. `Toolchain.to_jic` passes the board's full ordering code as `-s`.

`on_die_adc` and `user_flash`: `None` means the part does not have it. If the part has one and quartzite has not implemented it, use `Some` with a module whose `create` raises, as the MAX 10's user flash does. A `None` there would tell a design the hardware is absent, which is a wrong answer, not a missing one.

`pin_banks`: Per package, so a part in two packages needs two maps and two device modules. `None` skips the bank check, so a new device is not blocked on producing a map, but it is strongly recommended to generate one: it is one command ([The bank map](#the-bank-map)).

### A device module for one part

One module per part and package, applying `Device.Make`.

`src/devices/cyclone4/device_ep4ce115.ml`:

```ocaml
(** The EP4CE115 in the F29 package, as on the DE2-115. *)

include Device.Make (struct
    let part = Part.ep4ce115

    (* The bank map is per package. F29 is the only EP4CE115 package any board here uses
       currently. *)
    let pin_banks = Some Banks_ep4ce115f29.pin_banks
    let configuration_device = "EPCS64"
  end)
```

Name it for the part (e.g., `Device_10m50`, `Device_ep4ce115`), not the board. A second board on the same part and package can reuse it. A second board on the same part with a different configuration device needs its own module.

### The bank map

The fitter enforces one supply voltage per I/O bank, and reports a violation as error 169026 or 169027 partway through a compile. `Io_bank.check` runs the same check when a board links, and it needs the bank of each pin. That comes from the `.pin` file of your empty project:

```bash
dune exec tools/extract_banks.exe -- /path/to/<project>.pin Banks_ep4ce115f29 \
  > src/devices/cyclone4/banks_ep4ce115f29.ml
```

The argument is the module name, lowercase file name to match. The tool writes a header naming the `.pin` file, the Quartus version and the device, then a sorted list:

```ocaml
(* GENERATED FILE, do not edit. Reproduce it with
     ...
   529 pins of the package can carry a signal and are listed here, which is the
   number a fit report counts its pin usage out of. Power, ground, each bank's own
   VCCIO pins and the dedicated configuration and JTAG pins are left out. *)

let pin_banks =
  [ "A10", "8"
  ; "A11", "8"
  ...
```

Use the `.pin` file of a project with no JTAG node in it. A JTAG master, a probe or Signal Tap renames the JTAG pins `altera_reserved_tck` and so on, and the tool refuses that file: the JTAG pins are dedicated on Cyclone IV E and dual-purpose on MAX 10, but the renamed rows don't say which.

Check the count against the fit report's "Total pins" denominator. It should match: e.g., 360 for the 10M50DAF484, 529 for the EP4CE115F29. The rules also give the fit report's count for an EP4CGX15BF14C6 (81, Cyclone IV GX), a 5CGXFC7C7F23C8 (268, Cyclone V) and a 5CSEMA5F31C6 (457, Cyclone V SoC). If it is higher, the tool kept pins that cannot carry a signal. The tool drops power, ground, VCCIO and the dedicated pins named `TCK`, `TDI`, `TDO`, `TMS`, `nCONFIG`, `nSTATUS`, `nCE`, `CONF_DONE`, `MSEL<n>`, `DCLK`, `nCSO`, `AS_DATA<n>`, `HPS_*` and `VCCRSTCLK_HPS`, and a `GND` row in a numbered I/O bank. Another family may name one differently.

Signal-capable rows are `RESERVED_*`, `GND+`, dual-purpose pins written in tildes (`~ALTERA_DCLK~`), the design's own ports, and on a part with transceivers, the `GXB_*` rows and the `GND` rows in a transceiver bank such as `B0L`. Anything else with a bank is a dedicated pin. Add its name to `is_dedicated` in `tools/extract_banks.ml` and regenerate every map, which should leave the existing ones unchanged apart from any comment. If the count is lower, the `.pin` file is probably a trimmed one.

Give the map a short `.mli`:

```ocaml
open! Base

(** The I/O bank of each signal pin of the EP4CE115 in the F29 package (780-pin FineLine
    BGA).

    tools/extract_banks.ml generates the .ml from a Quartus .pin file and records the file
    and Quartus version in its header. Do not edit the .ml.

    [Device_ep4ce115] passes this to [Board.Make] as [pin_banks] for [Io_bank.check]. *)

(** The location as the .pin file writes it ("Y2", no "PIN_" prefix) and the bank ("1" to
    "8"). *)
val pin_banks : (string * string) list
```
