// worker.mjs — runs one circuit per message, as `ngspice -b main.cir` would,
// and posts back what ngspice printed and the files the page asked for (data
// a .control section wrote with wrdata, say). ngspice runs once per
// instance, so each run gets a fresh one; the WebAssembly is compiled once.
//
// Expects ngspice.mjs and ngspice.wasm in the same directory as this file.
import createNgspice from "./ngspice.mjs";

const wasmUrl = new URL("./ngspice.wasm", import.meta.url);
let compiled = null;
const compile = () => (compiled ??= WebAssembly.compileStreaming(fetch(wasmUrl)));

onmessage = async ({ data: { id, netlist, read = [] } }) => {
  const stdout = [], stderr = [], files = {};
  let status = 0;
  try {
    const module = await compile();
    const ng = await createNgspice({
      print: (line) => stdout.push(line),
      printErr: (line) => stderr.push(line),
      instantiateWasm: (imports, done) => {
        WebAssembly.instantiate(module, imports).then((instance) => done(instance, module));
        return {};
      },
    });
    ng.FS.writeFile("/main.cir", netlist);
    ng.FS.chdir("/");
    try {
      status = ng.callMain(["-b", "main.cir"]) ?? 0;
    } catch (e) {
      if (e?.name === "ExitStatus") status = e.status;   // ngspice ends with exit()
      else throw e;
    }
    for (const f of read) {
      try { files[f] = ng.FS.readFile(`/${f}`, { encoding: "utf8" }); } catch { /* not written */ }
    }
  } catch (e) {
    stderr.push(String(e));
    status = 1;
  }
  postMessage({ id, status, stdout: stdout.join("\n"), stderr: stderr.join("\n"), files });
};
