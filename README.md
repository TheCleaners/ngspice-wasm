# ngspice-wasm

[ngspice](https://ngspice.sourceforge.io/), the open-source circuit simulator, built for the browser as WebAssembly, **with XSPICE**: the digital gates, flip-flops, bridges and other code models work, linked into the program instead of loaded at run time.

It is the simulator behind the live circuits of an open tutorial book, and the build from which that book's `ngspice.wasm` is made. Its results are the native ngspice's: `test.sh` runs each test circuit through both and compares them.

## Building

You need a C compiler, `make`, `curl`, Python 3 and [Emscripten](https://emscripten.org/) from an emsdk install at the version `build.sh` pins (`EMSDK`, default `/opt/emsdk`).

```sh
./build.sh            # → dist/ngspice.mjs, dist/ngspice.wasm, license files
./test.sh             # native and WebAssembly agree on test/*.cir
./build.sh clean
```

`build.sh` fetches one pinned ngspice release from SourceForge and checks its SHA-256; the same tarball is attached to this repository's [releases](../../releases). It builds ngspice natively first, which generates the code models' C sources (with `cmpp`, a tool that has to run on the build machine), then builds ngspice with Emscripten, compiles the code models from those sources, and links them in.

## Using it

The output is an ES module that exports a factory, `createNgspice`:

```js
import createNgspice from "./ngspice.mjs";

const ngspice = await createNgspice({ print: (line) => console.log(line) });
ngspice.FS.writeFile("main.cir", netlist);
ngspice.callMain(["-b", "main.cir"]);    // once per instance: make a new one for each run
```

It runs in a page, in a Web Worker, and under Node (`node run.mjs -b circuit.cir` runs it like the `ngspice` command). Files the circuit writes (`wrdata`, say) are read back with `ngspice.FS.readFile`.

## What's changed from ngspice

- **One patch**, `patches/0001-static-code-models.patch`: under `NG_STATIC_CODEMODELS`, ngspice's `load_opus`, which would `dlopen` a code-model library, asks `cm_static_load` for it instead.
- **`cm-static.py`** writes `cm_static_load` and its tables from the native build's generated sources.
- **Left out**: OpenMP, OSDI and Verilog co-simulation (`d_cosim`), which need threads or `dlopen`; readline; FFTW (ngspice's own FFT is used); and the `table` code models (`table2D`, `table3D`), which are under the GPL, unlike the rest of ngspice. `spinit` is embedded without the line that loads them.
- **Embedded files**: `spinit`, where ngspice looks for it, and a fixed `/proc/meminfo` (`meminfo`), which ngspice reads for its memory report.

## Licenses

The files in this repository (the build scripts, the patch, `cm-static.py`, the tests) are under the BSD 3-clause license in `LICENSE`, the license of most of ngspice.

The WebAssembly it builds is ngspice, under the licenses its `COPYING` lists, which `build.sh` copies to `dist/LICENSE-ngspice.txt`:

- the Modified BSD license for most of ngspice;
- public domain for XSPICE;
- the **GNU Lesser General Public License, version 2**, for two parts linked into the WebAssembly: the KLU sparse solver and the numparam parameter parser.

The LGPL asks that whoever distributes the WebAssembly lets its users have the source of those parts and rebuild the program with changed versions of them. This repository is that: the ngspice release (attached to the releases, and fetched from SourceForge by `build.sh`), the one patch, and the scripts that build it all. Change KLU or numparam in the unpacked source and run `build.sh` again.

Emscripten's runtime code, part of `ngspice.mjs`, is under the MIT or the University of Illinois/NCSA license; `build.sh` copies it to `dist/LICENSE-emscripten.txt`.
