import { div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { terminals, focused, openOverlay, closeOverlay, shared, setShared, run, notify, props } from "herdr";
import { Icon, TEXT } from "./sidebar/views/ui.js";
import { theme } from "./sidebar/views/tone.js";

// Terminals `visivel` starts carry the label visivel=run, or visivel=ask once they need the
// person. They live in one floating window per agent (ctrl+/), never as sidebar rows.
const KEY = "setup.commands";

export const isCommand = (t) => Boolean(t?.labels?.visivel);
export const needsYou = (t) => t?.labels?.visivel === "ask";

export function commandsOf(owner, all = terminals()) {
  return all.filter((t) => t.parent === owner && t.state === "live" && isCommand(t));
}

// What the person ran, without visivel's own wrapper arguments.
export function commandLabel(t) {
  const argv = t.argv ?? [];
  const cut = argv.indexOf("--");
  return (cut >= 0 ? argv.slice(cut + 1) : argv).join(" ") || t.address;
}

// Every command of the agent at once, in a grid: two side by side, then rows of up to three.
function grid(list) {
  const cols = list.length <= 2 ? list.length : Math.min(3, Math.ceil(Math.sqrt(list.length)));
  const rows = [];
  for (let i = 0; i < list.length; i += cols) rows.push(list.slice(i, i + cols));
  const cell = (k) => ({
    type: "column",
    children: [
      { type: "block", size: { px: 26 }, content: { mod: "setup", props: { view: "commands-bar", terminal: k.address } } },
      { type: "block", content: { terminal: k.address } },
    ],
  });
  return rows.map((r) => ({ type: "row", children: r.map(cell) }));
}

// The window can't be given the keyboard (pane.focus doesn't reach it): a click in it does.
function show(owner, list) {
  const id = openOverlay({
    kind: "window",
    key: "setup-commands",
    width: 0.9,
    height: 0.88,
    layout: {
      type: "column",
      children: [
        { type: "block", size: { px: 34 }, content: { mod: "setup", props: { view: "commands-bar" } } },
        ...grid(list),
      ],
    },
  });
  setShared(KEY, { id, owner, terminals: list.map((k) => k.address) });
}

export function hide() {
  const s = shared(KEY);
  if (!s) return;
  setShared(KEY, null);
  closeOverlay(s.id);
  if (s.terminals.includes(focused()?.terminal)) run("pane.focus", { terminal: s.owner });
}

export function showFor(owner) {
  const list = commandsOf(owner);
  if (!list.length) return notify({ title: "No command running here", level: "info", timeout: 2000 });
  show(owner, list);
}

// Focus in a command's window belongs to the agent that started it.
export function toggle() {
  if (shared(KEY)) return hide();
  const here = focused()?.terminal;
  if (!here) return;
  const me = terminals().find((t) => t.address === here);
  showFor(isCommand(me) ? me.parent : here);
}

// Called after each Flow render. The open window follows its agent's commands: rebuilt in
// place when one starts or ends, closed with the last one or a layout switch. A command that
// needs the person opens its agent's window on its own, once.
export class CommandsWatch {
  constructor() {
    this.asked = new Set();
    this.layout = undefined;
  }

  step() {
    const all = terminals();
    const s = shared(KEY);
    const layout = shared("layout");
    const switched = this.layout !== undefined && layout !== this.layout;
    this.layout = layout;
    if (s) {
      const list = commandsOf(s.owner, all);
      if (switched || !list.length) {
        setShared(KEY, null);
        closeOverlay(s.id);
      } else if (list.map((k) => k.address).join() !== s.terminals.join()) show(s.owner, list);
    }
    const live = new Set();
    for (const t of all) {
      if (t.state !== "live" || !needsYou(t)) continue;
      live.add(t.address);
      if (this.asked.has(t.address)) continue;
      this.asked.add(t.address);
      if (!shared(KEY)?.terminals.includes(t.address)) show(t.parent, commandsOf(t.parent, all));
    }
    for (const a of this.asked) if (!live.has(a)) this.asked.delete(a);
  }
}

const stop = (el) => el.on_mouse_down("left", (_e, cx) => cx.stop_propagation());

// With `terminal`, the strip naming one command over its pane; without, the window's title
// bar. Presses outside the close button drag the window.
export class CommandsBar {
  init() {
    this.terminal = props()?.terminal;
  }

  render() {
    const t = theme();
    if (this.terminal) {
      const k = terminals().find((x) => x.address === this.terminal);
      return h_flex()
        .size_full()
        .px(10)
        .gap(6)
        .items_center()
        .bg(t.chrome)
        .border_t(1)
        .border_color(t.border)
        .text_size(TEXT.caption)
        .when(needsYou(k), (el) => el.child(div().size(7).flex_none().rounded(4).bg(t.blocked)))
        .child(div().min_w(0).truncate().text_color(t.muted).child(k ? commandLabel(k) : this.terminal));
    }
    const s = shared(KEY);
    const n = s?.terminals.length ?? 0;
    return h_flex()
      .size_full()
      .px(10)
      .gap(8)
      .items_center()
      .bg(t.chrome)
      .text_size(TEXT.small)
      .child(div().text_color(t.dim).child(Icon("terminal", 14)))
      .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(n === 1 ? "1 command" : `${n} commands`))
      .child(div().flex_none().text_size(TEXT.caption).text_color(t.dim).child("ctrl+/"))
      .child(
        stop(
          div()
            .id("cmd-close")
            .flex_none()
            .p(3)
            .rounded(4)
            .text_color(t.dim)
            .cursor_pointer()
            .hover((st) => st.bg(t.hover).text_color(t.foreground)),
        )
          .on_click(() => hide())
          .child(Icon("x", 13)),
      );
  }
}
