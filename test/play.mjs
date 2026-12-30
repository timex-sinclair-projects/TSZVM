// Play a cartridge from the command line:  node test/play.mjs game.dck "open mailbox" look ...
import {Box} from "./machine.mjs";
const [file, ...commands] = process.argv.slice(2);
const b = new Box();
b.cart(file); b.run(200); b.settle(20000, 12);
for (const c of commands) {
    const f = b.frames, s = b.switches;
    b.type(c === " " ? "" : c); b.key(c === " " ? " " : "\n"); b.settle(20000, 12);
    console.log(`[${c}] ${((b.frames - f) / 60).toFixed(1)} s, ${b.switches - s} bank switches`);
}
console.log(b.text());
