// Asks the real server what the app asks, and leaves nothing behind.
// node test/live.mjs https://player-backup.….workers.dev
const base = process.argv[2];
const hex = (n) => [...crypto.getRandomValues(new Uint8Array(n))].map((b) => b.toString(16).padStart(2, "0")).join("");
let failed = 0;
const check = (what, ok) => { console.log(ok ? "ok  " : "FAIL", what); if (!ok) failed += 1; };
const ask = (method, place, token, body) =>
  fetch(`${base}/v1/${place}`, { method, body, headers: token ? { Authorization: `Bearer ${token}` } : {} });

check("says who it is", (await (await fetch(base)).json()).name === "Player backup");
const place = hex(16), token = hex(32), data = crypto.getRandomValues(new Uint8Array(65536));
const put = await ask("PUT", place, token, data);
check(`keeps a backup (${put.status})`, put.status === 200);
const back = await ask("GET", place);
check("gives it back", back.status === 200 && Buffer.compare(Buffer.from(await back.arrayBuffer()), Buffer.from(data)) === 0);
check("says when it was saved", Math.abs(Date.parse(back.headers.get("X-Saved")) - Date.now()) < 60_000);
check("the owner can change it", (await ask("PUT", place, token, "new")).status === 200);
check("nobody else can", (await ask("PUT", place, hex(32), "mine")).status === 403);
check("nothing was changed by them", (await (await ask("GET", place)).text()) === "new");
check("the owner can erase it", (await ask("DELETE", place, token)).status === 200);
check("and then it is gone", (await ask("GET", place)).status === 404);
const tries = [];
for (let i = 0; i < 14; i++) tries.push((await ask("GET", hex(16))).status);
check("stops wrong tries: " + tries.join(" "), tries[0] === 404 && tries.at(-1) === 429);
console.log(failed ? `${failed} failed` : "all good");
process.exit(failed ? 1 : 0);
