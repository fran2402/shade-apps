.pragma library
// Sender pictures, looked up once per address for the whole app (the helper caches them on disk):
// address → a file's path, or "" when there's none.
var known = {};
var waiting = {};

function get(mail, addr, cb) {
    addr = (addr || "").toLowerCase();
    if (!addr.length) return cb("");
    if (addr in known) return cb(known[addr]);
    if (waiting[addr]) { waiting[addr].push(cb); return; }
    waiting[addr] = [cb];
    mail.call("avatar", { addr: addr }, function (ok, d) {
        const p = ok && d.path ? d.path : "";
        known[addr] = p;
        const cbs = waiting[addr];
        delete waiting[addr];
        for (const f of cbs) f(p);
    });
}
