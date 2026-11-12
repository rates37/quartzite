# Quartus and WSL

Nothing hardcodes a path or a version. If `$QUARTUS_ROOTDIR` is set, or you pass `-quartus-root DIR`, that install is used and nothing else is looked at. Otherwise `Quartzite.Toolchain` checks `PATH` and then a short, fixed list of locations, taking the highest version it finds:

```
/opt/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus
$HOME/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus
/mnt/c/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus   # WSL
/mnt/d/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus   # WSL
```

If your install is elsewhere, point at it with `-quartus-root` and it'll be used as given. The version in the generated `.qpf` is read out of the install itself. Pass
`-quartus-version` to override it.

## WSL

A Windows Quartus install driven from WSL is a supported setup. The `.exe` tools run directly, and `jtagconfig` and `quartus_pgm` reach the USB-Blaster through the Windows JTAG server (no `usbipd`, no Linux driver needed). A typical install lands at a directory like `/mnt/c/intelFPGA_lite/18.1`.

One consequence: WSL does not translate command-line arguments, so a Windows executable cannot open a path like `/home/you/project`. Check the repository out under `/mnt/`: the example's `BUILD` directory has to be somewhere Quartus can read. A build directory on the Linux side is refused before anything runs, with a message saying to move the project.

The same applies to a project made by `quartzite init`. `init` on the Linux side prints the message as a warning, and `dune build @bitstream` there stops with it before Quartus starts. `quartzite doctor -dir DIR` says whether Quartus can build in `DIR`.
