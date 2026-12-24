// キー操作の受け口。画面には何も描かず、keys.json の "actions.<command>" を受けて動く。
//   actions.files / actions.changes : 右のパネルを開いてその中身に切り替える（表示中なら閉じる）
//   actions.shell                   : space ごとに1つ持つ popup シェルを開閉する
//   actions.yazi / actions.lazygit  : フォーカス中のフォルダで yazi / lazygit を popup で開く
//   actions.prev / actions.next    : スクロールバックを前 / 次のプロンプト行（行頭が ❯）まで移動する。
//                                     Claude Code の自分の発言と、シェルのプロンプトがこれに当たる
//   actions.quote                  : 選択した文字を引用（各行の頭に "> "）にして、同じターミナルの入力欄に貼り付ける。
//                                     選択はクリップボード経由で受け取るので、選択がないときは最後にコピーした文字が引用になる
//   actions.agent-prev / actions.agent-next : サイドバーの表示順で前 / 次のエージェントに移動する。端まで行くと反対側に回る。
//                                     App の agent.prev / agent.next は、子エージェントにいるとき親の位置から数えるため使わない
// レイアウトの常に表示されている枠（work-bottom）に置く。表示中の枠にしかコマンドが届かないため。
import { View, div } from "gpui-kit";
import { spaces, panes, focused, terminals, agents, terminalRows, layout, run, hc, nextCommand, openOverlay, closeOverlay, notify, checking, shared } from "herdr";

// herdr-core は Finder から起動されると Nix の PATH を持たない。対話シェルを経由して PATH を通す。
const viaShell = (program) => ["/bin/zsh", "-ic", `exec ${program}`];

function find(node, id) {
  if (!node || typeof node !== "object") return null;
  if (node.id === id) return node;
  for (const child of node.children ?? []) {
    const hit = find(child, id);
    if (hit) return hit;
  }
  return null;
}

function where() {
  const space = spaces().find((s) => s.active), f = focused();
  const pane = f?.pane ? panes().find((p) => p.pane === f.pane) : null;
  return { space: space?.id ?? "", cwd: pane?.cwd || f?.cwd || space?.folder || null };
}

const live = (address) => Boolean(address) && terminals().some((t) => t.address === address && t.state === "live");

function savedShells() {
  try {
    const value = JSON.parse(localStorage.getItem("shells") ?? "{}");
    if (value && typeof value === "object" && !Array.isArray(value)) return value;
  } catch {}
  return {};
}

export default class Actions extends View {
  init(_props, cx) {
    this.popups = {};
    if (checking()) return;
    cx.spawn(async (cx) => {
      for (;;) {
        const command = await nextCommand();
        try { await this.handle(command, cx); }
        catch (e) { notify({ title: "actions", body: String(e), level: "error" }); }
      }
    });
  }

  async handle(command, cx) {
    if (command === "files" || command === "changes") this.panel(command);
    else if (command === "prev" || command === "next") this.jump(command);
    else if (command === "agent-prev" || command === "agent-next") await this.moveAgent(command === "agent-next" ? 1 : -1, cx);
    else if (command === "quote") await this.quote(cx);
    else if (command === "shell" || command === "yazi" || command === "lazygit") await this.popup(command, cx);
  }

  panel(child) {
    const root = layout(), panel = find(root, "panel"), body = find(root, "panel-body");
    if (!panel || !body) return;
    if (!panel.hidden && body.active === child) { run("layout.hide", { id: "panel" }); return; }
    run("layout.select", { stack: "panel-body", child });
    run("layout.show", { id: "panel" });
  }

  // 表示順は side-projects が shared の "agents.order" に書く。
  // エージェント以外のターミナルにいるときは、同じタブ、同じ space のエージェントの順に現在位置とみなす。
  async moveAgent(step, cx) {
    const list = agents(), f = focused();
    const byAddress = new Map(list.map((a) => [a.address, a]));
    const saved = shared("agents.order");
    const order = (Array.isArray(saved) ? saved : []).filter((address) => byAddress.has(address));
    for (const a of list) if (!order.includes(a.address)) order.push(a.address);
    if (!order.length) return;
    const near = (key) => order.find((address) => byAddress.get(address)[key] === f?.[key]);
    const current = byAddress.has(f?.terminal) ? f.terminal : near("tab") ?? near("space") ?? f?.agent;
    const at = order.indexOf(current);
    const target = at < 0 ? order[0] : order[(at + step + order.length) % order.length];
    run("pane.focus", { terminal: target });
    // 続けて押されたときに古い位置から数えないよう、移動が終わるのを待つ。
    for (let i = 0; i < 20 && focused()?.terminal !== target; i++) await cx.sleep(10);
  }

  // 行頭が ❯ の行を、今の表示位置から上（prev）または下（next）に探して、その行が上端に来るように動かす。
  // 入力欄だけの行（❯ の後ろが空）は飛ばす。下に見つからなければ末尾に戻る。
  jump(direction) {
    const terminal = focused()?.terminal;
    const scroll = terminal ? panes().find((p) => p.terminal === terminal)?.scroll : null;
    if (!scroll) return; // vim などの全画面表示中は履歴が無い
    const top = scroll.offset, CHUNK = 128;
    const marked = (row) => row.cells[0]?.text === "❯" && row.cells.slice(1).some((c) => c.text.trim());
    let target = null;
    if (direction === "prev") {
      for (let end = top; end > 0 && target === null; end -= CHUNK) {
        const from = Math.max(0, end - CHUNK), got = terminalRows(terminal, from, end - from);
        if (!got) return;
        for (let i = got.rows.length - 1; i >= 0; i--) if (marked(got.rows[i])) { target = from + i; break; }
      }
      if (target === null) return;
    } else {
      for (let from = top + 1; from < scroll.total && target === null; from += CHUNK) {
        const got = terminalRows(terminal, from, Math.min(CHUNK, scroll.total - from));
        if (!got || !got.rows.length) break;
        for (let i = 0; i < got.rows.length; i++) if (marked(got.rows[i])) { target = from + i; break; }
      }
      if (target === null || target >= scroll.total - scroll.len) { run("terminal.scroll", { to: "bottom", terminal }); return; }
    }
    run("terminal.scroll", { lines: target - top, terminal });
  }

  // 選択した文字を引用の形にして入力欄へ貼り付ける。送信はしない。
  // Claude Code は全画面表示でマウスを自分で受け取り、選択した文字をクリップボードに入れる。
  // App 側の選択（シェルでのドラッグや shift+ドラッグ）も、ここでコピーしてクリップボードにそろえる。
  async quote(cx) {
    const f = focused();
    if (!f?.terminal) return;
    if (f.selection) { run("terminal.copy"); await cx.sleep(80); }
    const lines = (cx.read_from_clipboard() ?? "").replace(/\r\n?/g, "\n").split("\n").map((l) => l.replace(/\s+$/, ""));
    while (lines.length && !lines[0]) lines.shift();
    while (lines.length && !lines[lines.length - 1]) lines.pop();
    if (!lines.length) { notify({ title: "引用する文字がありません", body: "文字を選択してから実行してください。" }); return; }
    // Claude Code の発言の印と、全体に共通する字下げを取り除く。
    lines[0] = lines[0].replace(/^(\s*)[⏺●❯]\s?/, "$1  ");
    const indent = Math.min(...lines.filter(Boolean).map((l) => l.match(/^ */)[0].length));
    const quoted = lines.map((l) => (l ? `> ${l.slice(indent)}` : ">"));
    if (agents().find((a) => a.address === f.terminal)?.app !== "claude-code") {
      cx.write_to_clipboard(quoted.join("\n") + "\n");
      await cx.sleep(30);
      run("terminal.paste");
      return;
    }
    // Claude Code は複数行の貼り付けを「[Pasted text]」にまとめて中身を隠す。
    // 1行ずつ貼り付けて ctrl-j（入力欄での改行）でつなぐと、引用がそのまま見える。
    for (const line of [...quoted, ""]) {
      if (line) {
        cx.write_to_clipboard(line);
        await cx.sleep(40);
        run("terminal.paste");
        await cx.sleep(60);
      }
      run("terminal.send_key", { keys: "ctrl-j", terminal: f.terminal });
      await cx.sleep(30);
    }
  }

  async start(argv, cwd, extra) {
    const r = await hc(["run", "--json", "--bg", "--no-parent", "--no-notify", ...extra, ...(cwd ? ["--cwd", cwd] : []), ...argv]);
    if (r.code !== 0) throw new Error((r.stderr || r.stdout).trim() || "hc run failed");
    return JSON.parse(r.stdout).address;
  }

  async popup(kind, cx) {
    const f = focused(), open = this.popups[kind];
    // popup のターミナルがキーボードを持っている間は pane が null になる。そのときだけ「閉じる」として扱う。
    if (open && f?.pane == null && f?.terminal === open.terminal) {
      closeOverlay(open.overlay);
      this.popups[kind] = null;
      if (kind !== "shell") await hc(["kill", open.terminal]).catch(() => null);
      return;
    }
    const { space, cwd } = where();
    let terminal = null;
    if (kind === "shell") {
      const shells = savedShells();
      if (live(shells[space])) terminal = shells[space];
      else {
        terminal = await this.start([], cwd, []);
        localStorage.setItem("shells", JSON.stringify({ ...shells, [space]: terminal }));
      }
    } else {
      // 枠の外をクリックして閉じた場合、前のプログラムが裏で残っているので先に終わらせる。
      if (open && live(open.terminal)) await hc(["kill", open.terminal]).catch(() => null);
      terminal = await this.start(viaShell(kind), cwd, ["--rm"]);
    }
    const overlay = openOverlay({
      kind: "dialog", width: 0.8, height: 0.8,
      layout: { type: "column", children: [{ type: "block", content: { terminal } }] },
    });
    this.popups[kind] = { overlay, terminal };
    // 開いた直後は枠がまだ画面に無く、pane.focus が「no such pane」で失敗する。
    for (let i = 0; i < 10; i++) {
      await cx.sleep(60);
      if (focused()?.terminal === terminal) return;
    }
    run("pane.focus", { terminal });
  }

  render() {
    return div().size_full();
  }
}
