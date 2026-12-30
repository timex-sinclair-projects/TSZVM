// A headless TS2068 for testing TSZVM: the machine from TSRun
// (a checkout beside this repository, or $TSRUN), with a banked
// cartridge or a TS-Pico added.
import fs from "node:fs";
import path from "node:path";
import {fileURLToPath, pathToFileURL} from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
export const ROOT = path.dirname(here);
const TSRUN = process.env.TSRUN ?? path.join(ROOT, "..", "TSRun");
const M = await import(pathToFileURL(path.join(TSRUN, "machine.js")));

const PLAIN = ["\0zxcv", "asdfg", "qwert", "12345", "09876", "poiuy", "\rlkjh", " \0mnb"];
const SYM = {":": "z", "?": "c", "/": "v", "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "&": "6", "'": "7",
    "(": "8", ")": "9", "_": "0", "<": "r", ">": "t", "\"": "p", ";": "o", "=": "l", "+": "k", "-": "j",
    ".": "m", ",": "n", "*": "b"};

export class Box {
    constructor({home, exrom} = {}) {
        this.keys = new Uint8Array(8).fill(0x1F);
        this.m = M.createMachine(this.keys);
        this.m.homeRom.set(home ?? fs.readFileSync(path.join(TSRUN, "roms/ts2068-0.rom")));
        const ex = exrom ?? fs.readFileSync(path.join(TSRUN, "roms/ts2068-1.rom"));
        this.m.exRom.set(ex.subarray(0, 8192));
        if (ex.length > 8192) this.m.exCart[1] = new Uint8Array(ex.subarray(8192, 16384));
        this.frames = 0;
        this.switches = 0;
        this.banks = null;
        M.setVideoOn(this.m, false);
    }

    // A .DCK whose blocks are banks 0, 1, 2 ...: the PicoCart's TSZVM mode.
    cart(file) {
        const d = fs.readFileSync(file);
        this.banks = [];
        for (let i = 0; i < d.length;) {
            const bank = d[i], types = d.subarray(i + 1, i + 9);
            i += 9;
            const pages = [], ram = [];
            for (const t of types) {
                pages.push(t === 0 ? null : t === 1 ? new Uint8Array(8192) : new Uint8Array(d.subarray(i, i + 8192)));
                ram.push(t === 1 || t === 3);
                if (t > 1) i += 8192;
            }
            this.banks[bank] = {pages, ram};
        }
        this.show(0);
        const write = this.m.bus.write;
        this.m.bus.write = (a, v) => {
            if ((a & 0xFFFF) === 0xFFFF && (this.m.portF4 & 0x80) && !(this.m.portFF & 0x80)
                && (v & 0xF0) === 0xB0 && (v & 15) < this.banks.length) {
                this.show(v & 15);
                return;
            }
            write(a, v);
        };
        M.resetMachine(this.m);
    }

    show(b) {
        this.m.dock = this.banks[b].pages;
        this.m.dockRam = this.banks[b].ram;
        this.switches++;
    }

    run(n = 1) {
        for (let i = 0; i < n; i++) M.runFrame(this.m);
        this.frames += n;
    }

    press(row, bit) { this.keys[row] &= ~(1 << bit); }

    key(ch, hold = 3, gap = 3) {
        let shift = null, c = ch;
        if (ch === "\b") { shift = [0, 0]; c = "0"; }
        else if (ch === "\x1b") { shift = [0, 0]; c = "1"; }
        else if (ch === "\x01") { shift = [0, 0]; c = "5"; }      // left
        else if (ch === "\x02") { shift = [0, 0]; c = "8"; }      // right
        else if (ch === "\x03") { shift = [0, 0]; c = "7"; }      // up
        else if (SYM[ch]) { shift = [7, 1]; c = SYM[ch]; }
        else if (ch >= "A" && ch <= "Z") { shift = [0, 0]; c = ch.toLowerCase(); }
        if (ch === "\n") c = "\r";
        const row = PLAIN.findIndex((r) => r.includes(c));
        if (row < 0) throw new Error("no key for " + JSON.stringify(ch));
        if (shift) { this.press(...shift); this.run(1); }
        this.press(row, PLAIN[row].indexOf(c));
        this.run(hold);
        this.keys.fill(0x1F);
        this.run(gap);
    }

    type(s) { for (const ch of s) this.key(ch); }

    // The 64-column screen as text; reversed cells read as their characters.
    text() {
        const {ram, homeRom} = this.m;
        if (!this.glyphs) {
            this.glyphs = new Map();
            for (let c = 126; c >= 32; c--) {
                const g = homeRom.subarray(0x3D00 + (c - 32) * 8, 0x3D08 + (c - 32) * 8);
                const bold = g.map((b) => b | (b >> 1));
                const ul = (x) => { const y = Uint8Array.from(x); y[7] = 0xFF; return y; };
                for (const v of c === 32 ? [g] : [ul(bold), ul(g), bold, g]) {
                    this.glyphs.set(v.map((b) => b ^ 255).join(), String.fromCharCode(c));
                    this.glyphs.set(v.join(), String.fromCharCode(c));
                }
            }
            this.glyphs.set("0,0,0,0,0,0,0,0", " ");
            this.glyphs.set("255,255,255,255,255,255,255,255", " ");
        }
        const out = [];
        for (let r = 0; r < 24; r++) {
            let s = "";
            for (let c = 0; c < 64; c++) {
                const base = 0x4000 | ((r & 24) << 8) | ((r & 7) << 5) | (c >> 1) | ((c & 1) << 13);
                const g = [];
                for (let i = 0; i < 8; i++) g.push(ram[base + i * 256]);
                s += this.glyphs.get(g.join()) ?? "\u00bf";
            }
            out.push(s.trimEnd());
        }
        return out.join("\n");
    }

    // Run until the program waits for a key: it sits in HALT with the ring empty.
    settle(max = 20000, still = 6) {
        let idle = 0;
        for (let i = 0; i < max; i++) {
            this.run(1);
            // the frame's interrupt has just been taken: was it out of a HALT?
            const {ram, cpu} = this.m, ret = ram[cpu.sp] | (ram[(cpu.sp + 1) & 0xFFFF] << 8);
            idle = ram[(ret - 1) & 0xFFFF] === 0x76 ? idle + 1 : 0;
            if (idle > still) return i;
        }
        throw new Error("still busy after " + max + " frames\n" + this.text());
    }

    ppm(file) {
        const pal = [0, 0xCD, 0xCD0000, 0xCD00CD, 0xCD00, 0xCDCD, 0xCDCD00, 0xCDCDCD, 0, 0xFF, 0xFF0000, 0xFF00FF, 0xFF00,
            0xFFFF, 0xFFFF00, 0xFFFFFF];
        M.setVideoOn(this.m, true);
        this.run(2);
        M.setVideoOn(this.m, false);
        const b = Buffer.alloc(640 * 480 * 3);
        for (let y = 0; y < 480; y++) for (let x = 0; x < 640; x++) {
            const p = pal[this.m.pixels[(y >> 1) * 640 + x]], o = (y * 640 + x) * 3;
            b[o] = p >> 16; b[o + 1] = (p >> 8) & 255; b[o + 2] = p & 255;
        }
        fs.writeFileSync(file, Buffer.concat([Buffer.from("P6 640 480 255\n"), b]));
    }
}
export {M};

// Listen to the cassette output and turn it back into a .TAP.
export class Recorder {
    constructor(box) {
        this.edges = [];
        let last = 0;
        const out = box.m.bus.ioWrite;
        box.m.bus.ioWrite = (port, v) => {
            if ((port & 0xFF) === 0xFE && (v & 8) !== last) {
                last = v & 8;
                this.edges.push(box.m.tstates);
            }
            out(port, v);
        };
    }

    tap() {
        const blocks = [], w = this.edges.slice(1).map((t, i) => t - this.edges[i]);
        for (let i = 0; i < w.length;) {
            let n = 0;
            while (i < w.length && w[i] > 1950 && w[i] < 2400) { i++; n++; }
            if (n < 500) { i++; continue; }
            i += 2;                                 // the two sync pulses
            const bytes = [];
            let v = 1;
            while (i + 1 < w.length && w[i] < 1950 && w[i + 1] < 1950 + 400) {
                v = (v << 1) | (w[i] + w[i + 1] > 2565 ? 1 : 0);
                i += 2;
                if (v & 256) { bytes.push(v & 255); v = 1; }
            }
            if (v !== 1 && v.toString(2).length === 8) {      // the last pulse has no edge after it
                bytes.push(((v << 1) | (w[i] > 1282 ? 1 : 0)) & 255);
            }
            blocks.push(bytes);
        }
        this.blocks = blocks;
        return Uint8Array.from(blocks.flatMap((b) => [b.length & 255, b.length >> 8, ...b]));
    }
}

// A TS-Pico on ports 0Eh and 0Fh: the real firmware, run by the TS-Pico
// project's tools/emu/pico_host.py behind a Unix socket.  The socket lives in
// a worker so that a port access can wait for its answer.  What pico_host
// doesn't model is the dock; `tpi:dock` commands are picked up here.
import {Worker} from "node:worker_threads";

export class TsPico {
    constructor(box, sock) {
        this.sab = new SharedArrayBuffer(16);
        this.a = new Int32Array(this.sab);
        this.worker = new Worker(`
            const {workerData} = require("worker_threads");
            const a = new Int32Array(workerData.sab);
            const s = require("net").connect(workerData.sock, () => {
                Atomics.store(a, 2, 1); Atomics.notify(a, 2);
                (function next() {
                    Atomics.wait(a, 0, 0);
                    s.write(Buffer.from([a[1] >> 8, a[1] & 255]));
                    s.once("data", (d) => {
                        a[1] = d[0];
                        Atomics.store(a, 0, 0);
                        Atomics.store(a, 3, 1); Atomics.notify(a, 3);
                        setImmediate(next);
                    });
                })();
            });`, {eval: true, workerData: {sab: this.sab, sock}});
        this.worker.unref();
        this.slots = new Map();             // SRAM, 64K at a time
        this.commands = [];
        this.stats = {out: 0, in: 0, minOut: 1e9};
        this.frame = [];
        this.box = box;
        this.lastWall = this.lastT = 0;
        const bus = box.m.bus, rd = bus.ioRead, wr = bus.ioWrite;
        let lastOut = 0;
        bus.ioRead = (p) => {
            const l = p & 255;
            if (l === 0x0E) { this.stats.in++; this.answered(); return this.io(1, 0); }
            if (l === 0x0F) {
                // The firmware runs in real time and this Z80 far faster:
                // hold a waiting Z80 back, or its timeouts expire.
                const st = this.io(2, 0);
                if ((st & 0x48) !== 0x48) Atomics.wait(this.a, 2, 1, 0.3);
                return st;
            }
            return rd(p);
        };
        bus.ioWrite = (p, v) => {
            const l = p & 255;
            if (l === 0x0E) {
                this.stats.minOut = Math.min(this.stats.minOut, box.m.tstates - lastOut);
                lastOut = box.m.tstates;
                this.stats.out++;
                this.frame.push(v);
                this.io(0, v);
            } else if (l === 0x0F) {
                this.frame = [];
                this.io(3, v);
            } else wr(p, v);
        };
    }

    ready() { return new Promise((r) => { const t = setInterval(() => { if (this.a[2]) { clearInterval(t); r(); } }, 10); }); }

    io(op, v) {
        // The firmware runs in real time. A gap between port accesses must last
        // at least as long for it as for the Z80, or races appear that a real
        // 2068 can't produce.
        const now = performance.now(), ms = (this.box.m.tstates - this.lastT) / 3528;
        if (ms > 0.5 && now - this.lastWall < ms) {
            Atomics.wait(this.a, 2, 1, Math.min(ms - (now - this.lastWall), 1000));
        }
        this.lastWall = performance.now();
        this.lastT = this.box.m.tstates;
        this.a[1] = (op << 8) | v;
        Atomics.store(this.a, 3, 0);
        Atomics.store(this.a, 0, 1);
        Atomics.notify(this.a, 0);
        Atomics.wait(this.a, 3, 0);
        return this.a[1];
    }

    // Skip the loader: a .TAP made by mkgame.py straight into SRAM and RAM.
    preload(tap, vmbase) {
        const d = fs.readFileSync(tap), files = [];
        for (let i = 0; i < d.length;) {
            const n = d[i] | (d[i + 1] << 8);
            files.push(d.subarray(i + 3, i + 1 + n));
            i += 2 + n;
        }
        const data = files.filter((_, i) => i & 1).slice(2), image = data.pop(), m = this.box.m;
        data.forEach((part, k) => {
            const page = (k >> 3) * 2;
            if (!this.slots.has(page)) this.slots.set(page, Array.from({length: 8}, () => new Uint8Array(8192)));
            this.slots.get(page)[k & 7].set(part);
        });
        m.dock = this.slots.get(0);
        m.dockRam = Array(8).fill(true);
        m.ram.set(image, 0x8000);
        Object.assign(m.cpu, {pc: vmbase, sp: 0x7E00, iff1: false, iff2: false, halted: false});
        m.portF4 = 0;
    }

    // The Z80 is reading: if a whole command went before, act on tpi:dock.
    answered() {
        const f = this.frame;
        if (f.length < 15 || f[0] !== 0x42) return;
        const text = String.fromCharCode(...f.slice(13, -1));
        this.frame = [];
        this.commands.push(text);
        if (text.toLowerCase() !== "tpi:dock") return;
        const mem = f[3] | (f[4] << 8), page = f[5] | (f[6] << 8), m = this.box.m;
        this.box.switches++;
        if (mem === 1) {
            if (!this.slots.has(page)) {
                this.slots.set(page, Array.from({length: 8}, () => new Uint8Array(8192).fill(0xA5)));
            }
            m.dock = this.slots.get(page);
            m.dockRam = Array(8).fill(true);
        } else {
            m.dock = Array(8).fill(null);
            m.dockRam = Array(8).fill(false);
        }
    }
}
