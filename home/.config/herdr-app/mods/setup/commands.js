import { div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { terminals, focused, openOverlay, closeOverlay, shared, setShared, run, notify, props } from "herdr";
import { Icon, TEXT } from "./sidebar/views/ui.js";
import { theme } from "./sidebar/views/tone.js";

// Terminals `visivel` starts carry the label visivel=run, or visivel=ask once they need the
// person. Neither they nor sub-agents are sidebar rows: they live in one floating window per
// agent tree (ctrl+/), a tab per agent; a sub-agent's tab shows it and its commands as panes.
const KEY = "setup.commands";

export const isCommand = (t) => Boolean(t?.labels?.visivel);
export const needsYou = (t) => t?.labels?.visivel === "ask";
// A command labelled ask, or a sub-agent waiting on the person.
export const asks = (t) => needsYou(t) || (!isCommand(t) && (t?.status === "blocked" || t?.status === "error"));

export function commandsOf(owner, all = terminals()) {
  return all.filter((t) => t.parent === owner && t.state === "live" && isCommand(t));
}

// The agent whose window a terminal belongs to: its topmost ancestor.
export function rootOf(addr, all = terminals()) {
  let cur = all.find((t) => t.address === addr);
  if (!cur) return addr;
  for (let up; cur.parent && (up = all.find((t) => t.address === cur.parent)); ) cur = up;
  return cur.address;
}

// The window's tabs: the root when it runs commands, then every live sub-agent, depth first.
export function tabsOf(root, all = terminals()) {
  const out = commandsOf(root, all).length ? [root] : [];
  const walk = (addr) => {
    for (const k of all)
      if (k.parent === addr && k.state === "live" && !isCommand(k)) {
        out.push(k.address);
        walk(k.address);
      }
  };
  walk(root);
  return out;
}

// A tab's panes: the sub-agent itself first, then its commands.
export function panesOf(root, tab, all = terminals()) {
  const cmds = commandsOf(tab, all).map((k) => k.address);
  return tab === root ? cmds : [tab, ...cmds];
}

// Every terminal the window shows for this tree: sub-agents and commands.
export function treePanes(root, all = terminals()) {
  const set = new Set(tabsOf(root, all).flatMap((tab) => panesOf(root, tab, all)));
  return all.filter((t) => set.has(t.address));
}

const tabAsks = (root, tab, all) =>
  panesOf(root, tab, all).some((a) => asks(all.find((t) => t.address === a)));

function agentName(addr, all = terminals()) {
  const t = all.find((x) => x.address === addr);
  return t?.name || t?.title || t?.program?.name || addr;
}

// What the person ran, without visivel's own wrapper arguments.
export function commandLabel(t) {
  const argv = t.argv ?? [];
  const cut = argv.indexOf("--");
  return (cut >= 0 ? argv.slice(cut + 1) : argv).join(" ") || t.address;
}

// Every pane of the tab at once, in a grid: two side by side, then rows of up to three.
function grid(list) {
  const cols = list.length <= 2 ? list.length : Math.min(3, Math.ceil(Math.sqrt(list.length)));
  const rows = [];
  for (let i = 0; i < list.length; i += cols) rows.push(list.slice(i, i + cols));
  const cell = (addr) => ({
    type: "column",
    children: [
      { type: "block", size: { px: 26 }, content: { mod: "setup", props: { view: "commands-bar", terminal: addr } } },
      { type: "block", content: { terminal: addr } },
    ],
  });
  return rows.map((r) => ({ type: "row", children: r.map(cell) }));
}

// The window can't be given the keyboard (pane.focus doesn't reach it): a click in it does.
function show(root, tab, all = terminals()) {
  const list = panesOf(root, tab, all);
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
  setShared(KEY, { id, root, tab, tabs: tabsOf(root, all), terminals: list });
}

export function hide() {
  const s = shared(KEY);
  if (!s) return;
  setShared(KEY, null);
  closeOverlay(s.id);
  if (s.terminals.includes(focused()?.terminal)) run("pane.focus", { terminal: s.root });
}

// Opens on `tab` when given, else on a tab that needs the person, else the first.
export function showFor(root, tab) {
  const all = terminals();
  const tabs = tabsOf(root, all);
  if (!tabs.length) return notify({ title: "No command running here", level: "info", timeout: 2000 });
  const asking = tabs.find((a) => tabAsks(root, a, all));
  show(root, tabs.includes(tab) ? tab : (asking ?? tabs[0]), all);
}

// Next (1) or previous (-1) tab, wrapping. False when the window is closed.
export function cycle(by) {
  const s = shared(KEY);
  if (!s) return false;
  const n = s.tabs.length;
  show(s.root, s.tabs[(s.tabs.indexOf(s.tab) + by + n) % n]);
  return true;
}

export function toggle() {
  if (shared(KEY)) return hide();
  const here = focused()?.terminal;
  if (here) showFor(rootOf(here));
}

// Called after each Flow render. The open window follows its agents' commands: rebuilt in
// place when one starts or ends, closed with the last one or a layout switch. A command that
// needs the person opens its agent's tab on its own, once.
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
      const tabs = tabsOf(s.root, all);
      if (switched || !tabs.length) {
        setShared(KEY, null);
        closeOverlay(s.id);
      } else {
        const tab = tabs.includes(s.tab) ? s.tab : tabs[0];
        const list = panesOf(s.root, tab, all);
        if (tab !== s.tab || list.join() !== s.terminals.join() || tabs.join() !== s.tabs.join())
          show(s.root, tab, all);
      }
    }
    const live = new Set();
    for (const t of all) {
      if (t.state !== "live" || !needsYou(t)) continue;
      live.add(t.address);
      if (this.asked.has(t.address)) continue;
      this.asked.add(t.address);
      if (!shared(KEY)?.terminals.includes(t.address)) show(rootOf(t.parent, all), t.parent, all);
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
        .when(asks(k), (el) => el.child(div().size(7).flex_none().rounded(4).bg(t.blocked)))
        .child(
          div()
            .min_w(0)
            .truncate()
            .text_color(t.muted)
            .child(!k ? this.terminal : isCommand(k) ? commandLabel(k) : agentName(k.address)),
        );
    }
    const s = shared(KEY);
    const all = terminals();
    const tab = (addr) => {
      const on = addr === s.tab;
      const cmds = commandsOf(addr, all);
      const waiting = tabAsks(s.root, addr, all);
      return stop(
        h_flex()
          .id(`cmd-tab-${addr}`)
          .min_w(0)
          .max_w(240)
          .h(24)
          .px(8)
          .gap(6)
          .items_center()
          .rounded(6)
          .cursor_pointer()
          .when(on, (el) => el.bg(t.selected))
          .hover((st) => st.bg(t.hover)),
      )
        .on_click(() => show(s.root, addr))
        .when(waiting, (el) => el.child(div().size(7).flex_none().rounded(4).bg(t.blocked)))
        .child(div().min_w(0).truncate().text_color(on ? t.foreground : t.muted).child(agentName(addr, all)))
        .child(div().flex_none().text_size(TEXT.caption).text_color(t.dim).child(String(cmds.length)));
    };
    return h_flex()
      .size_full()
      .px(10)
      .gap(8)
      .items_center()
      .bg(t.chrome)
      .text_size(TEXT.small)
      .child(div().text_color(t.dim).child(Icon("terminal", 14)))
      .child(h_flex().flex_1().min_w(0).gap(2).items_center().children(s ? s.tabs.map(tab) : []))
      .child(div().flex_none().text_size(TEXT.caption).text_color(t.dim).child("prefix n/p · ctrl+/"))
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
