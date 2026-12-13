// simulate.mjs — ngspice under Node: run a netlist given as a string, read
// back what it printed and the data it wrote.
//
//   node examples/node/simulate.mjs [path/to/ngspice.mjs]   (default: dist/)
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const loader = resolve(process.argv[2] ?? join(here, "../../dist/ngspice.mjs"));
const createNgspice = (await import(pathToFileURL(loader).href)).default;

async function simulate(netlist, read = []) {
  const stdout = [];
  const ng = await createNgspice({ print: (l) => stdout.push(l), printErr: () => {} });
  ng.FS.writeFile("/main.cir", netlist);
  ng.FS.chdir("/");
  let status = 0;
  try { status = ng.callMain(["-b", "main.cir"]) ?? 0; }
  catch (e) { if (e?.name === "ExitStatus") status = e.status; else throw e; }
  const files = Object.fromEntries(read.map((f) => [f, ng.FS.readFile(`/${f}`, { encoding: "utf8" })]));
  return { status, stdout, files };   // one run per instance: make a new one each time
}

// A voltage divider swept over its lower resistor.
for (const r2 of [1e3, 2.2e3, 4.7e3, 10e3]) {
  const { stdout } = await simulate(`A voltage divider
V1 in 0 DC 5
R1 in out 10k
R2 out 0 ${r2}
.control
op
echo "result $&v(out)"
.endc
.end
`);
  const v = Number(stdout.find((l) => l.startsWith("result")).split(" ")[1]);
  console.log(`R2 = ${String(r2).padStart(5)} Ω: v(out) = ${v.toFixed(4)} V (5 × R2 / (10k + R2) = ${(5 * r2 / (10e3 + r2)).toFixed(4)})`);
}

// Data written by the circuit: an RC charge. linearize resamples it at the
// tran step (ngspice's own time points are uneven).
const { files } = await simulate(`RC
V1 in 0 PULSE(0 5 0 1u 1u 1 2)
R1 in out 1k
C1 out 0 100u
.control
option noinit
tran 10m 0.5
linearize v(out)
wrdata data.txt v(out)
.endc
.end
`, ["data.txt"]);
const rows = files["data.txt"].trim().split("\n").map((l) => l.trim().split(/\s+/).map(Number));
const at = (t) => rows.reduce((a, b) => (Math.abs(b[0] - t) < Math.abs(a[0] - t) ? b : a));
for (const t of [0.1, 0.2, 0.3]) console.log(`RC = 0.1 s: v(out) at ${t} s = ${at(t)[1].toFixed(3)} V`);
