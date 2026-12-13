// spice.mjs — runSpice(netlist, { read }) -> Promise<{ status, stdout, stderr, files }>
// simulates a circuit in a Web Worker, off the page's main thread.
//
// Latest wins: while one run is going, a newer request replaces any waiting
// one, and the superseded request resolves with null. A slider being dragged
// runs its most recent value, never a backlog.
let worker = null, running = null, waiting = null, nextId = 0;

function start(job) {
  running = job;
  if (!worker) {
    worker = new Worker(new URL("./worker.mjs", import.meta.url), { type: "module" });
    worker.onmessage = ({ data }) => {
      if (!running || data.id !== running.id) return;
      const done = running;
      running = null;
      done.resolve(data);
      if (waiting) { const next = waiting; waiting = null; start(next); }
    };
  }
  worker.postMessage({ id: job.id, netlist: job.netlist, read: job.read });
}

export function runSpice(netlist, { read = [] } = {}) {
  return new Promise((resolve) => {
    const job = { id: ++nextId, netlist, read, resolve };
    if (!running) start(job);
    else { waiting?.resolve(null); waiting = job; }
  });
}

// wrdata writes a time column before each vector: t v1 t v2 ... -> [[t, v1, v2, ...], ...]
export function parseWrdata(text) {
  return text.trim().split("\n").map((line) => {
    const cols = line.trim().split(/\s+/).map(Number);
    return [cols[0], ...cols.filter((_, k) => k % 2 === 1)];
  });
}
