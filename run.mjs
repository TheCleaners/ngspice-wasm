// run.mjs — run the WebAssembly ngspice under Node, as `ngspice` would run:
//
//   node run.mjs -b circuit.cir
//
// The netlist files (.cir, .lib, .stim, .inc) of the current directory are
// copied into the module's virtual file system first, so that relative paths
// in the circuit work as they do natively. NGSPICE_WASM names the loader to
// use (default: dist/ngspice.mjs beside this script).
import { readdirSync, readFileSync, statSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const runtime = resolve(process.env.NGSPICE_WASM ?? join(here, "dist/ngspice.mjs"));
const createNgspice = (await import(pathToFileURL(runtime).href)).default;

const ngspice = await createNgspice({
  print: (line) => process.stdout.write(line + "\n"),
  printErr: (line) => process.stderr.write(line + "\n"),
});
const FS = ngspice.FS;
FS.mkdirTree("/work");
for (const f of readdirSync(".")) {
  if (/\.(cir|lib|stim|inc)$/.test(f) && statSync(f).isFile()) FS.writeFile(`/work/${f}`, readFileSync(f));
}
FS.chdir("/work");
let status = 0;
try {
  status = ngspice.callMain(process.argv.slice(2));
} catch (e) {
  // EXIT_RUNTIME: ngspice's exit() ends the run with an ExitStatus.
  if (e && e.name === "ExitStatus") status = e.status;
  else throw e;
}
process.exitCode = status;
