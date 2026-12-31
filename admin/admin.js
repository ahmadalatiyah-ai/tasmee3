// The owner's control panel: edit the texts, publish them to the apps, read the reports.
//
// drafts/{id}         what is being edited here: title, cat, text (a segment per line), order, hidden, deleted
// bodies/{hash}       a text's segments, never changed once written; the name is hashOf(text)
// published/current   { json }: the list the apps read — {v, at, items:[{id,title,cat,hash,old}]}
// history/{v}         { v, json }: a copy of each published list, to go back to
// published/hadith    { json }: narrations added to the apps from the archive (archive.json) — {v, at, items:[{title,cat,by,text,src}]}
// published/config    { json }: what the apps show without a new version — {v, at, notice: {text, until}|null, sections: [...]|null, hijri, occasions: [{m, d, kind, title, body}]|null, doors: {groups: [{name, cats}], moved: {title: door}}|null, userTexts: false to hide «نصوصي»}
// reports/{id}        sent by the apps
// log/{id}            { at, by, name, what, id?, title?, v?, json? }: every change made here and who made it
// helpers/{email}     who the head let in: everything here but the accounts and the helpers
// accounts/{uid}      { email, by, app, created, seen }: written by the apps when a signed-in reader uses them
import { config, SDK } from "./config.js";

// Never inside another site's page, where a click meant for that page could land here. (GitHub Pages sends no header for it.)
if (window.top !== window.self) { document.body.replaceChildren(); throw new Error("framed"); }

const local = ["localhost", "127.0.0.1"].includes(location.hostname);
const conf = local ? { apiKey: "demo", projectId: "demo-tasmee3", authDomain: "demo-tasmee3.firebaseapp.com" } : config;
const [{ initializeApp }, A, F] = await Promise.all(["app", "auth", "firestore"].map((m) => import(`${SDK}/firebase-${m}.js`)));
const app = initializeApp(conf);
const auth = A.getAuth(app);
auth.languageCode = "ar";
const db = F.getFirestore(app);
/** Taking out this many at once, or more, asks for a typed word. */
const MANY = 10;
document.body.prepend(local ? h("div.env.test", { role: "note" }, "بيئة تجربة: لا شيء هنا يصل إلى المستخدمين")
  : h("div.env", { role: "note" }, "بيانات حقيقية: ما تنشره هنا يصل إلى كل المستخدمين"));
if (local) {
  A.connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  F.connectFirestoreEmulator(db, "127.0.0.1", 8180);
}

const $ = (id) => document.getElementById(id);
const num = (n) => Number(n).toLocaleString("ar-EG");
/** The day of [ms] here, as a date field wants it (toISOString would give the day in UTC). */
const localDay = (ms) => { const d = new Date(ms); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`; };
const when = (ms) => new Date(ms).toLocaleString("ar-KW", { dateStyle: "medium", timeStyle: "short" });
const plain = (s) => s.replace(/[ً-ٰٟـ]/g, "").replace(/[أإآٱ]/g, "ا");
/** Kept as typed except for the edges and blank lines; the apps read one segment per line. */
const tidy = (s) => s.split(/\r?\n/).map((l) => l.trim()).filter(Boolean).join("\n");
const words = (s) => s.split(/\s+/).filter((w) => /[ء-ي]/.test(w)).length;

/** Must match Catalog.hash in both apps. */
async function hashOf(text) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("").slice(0, 32);
}

/** An element: h("button.main", {onclick}, "text", child…). Text is never parsed as HTML. */
function h(tag, props, ...kids) {
  const [name, ...cls] = tag.split(".");
  const e = document.createElement(name);
  if (cls.length) e.className = cls.join(" ");
  for (const [k, v] of Object.entries(props ?? {})) {
    if (v == null || v === false) continue;
    if (k in e && !k.includes("-")) e[k] = v; else e.setAttribute(k, v);
  }
  e.append(...kids.flat().filter((k) => k != null && k !== false));
  return e;
}

let toastTimer;
function toast(t) {
  $("toast").textContent = t;
  $("toast").classList.add("on");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => $("toast").classList.remove("on"), 3500);
}
function explain(e) {
  console.error(e);
  if (e?.say) return e.say;
  if (e?.code === "permission-denied") return "لا يملك هذا الحساب صلاحية التعديل.";
  if (e?.code === "resource-exhausted") return "تجاوز المشروع الحد المجاني لهذا اليوم. حاول غداً.";
  if (e?.code === "unavailable" || !navigator.onLine) return "لا يوجد اتصال بالإنترنت. لم يُحفظ التغيير.";
  return "حدث خطأ، ولم يكتمل الإجراء. حاول مرة أخرى.";
}

/** Resolves to the value of the button pressed, or null. With [word], the first button waits until it is typed. */
function ask(title, content, buttons, word) {
  const d = $("dialog");
  const input = word ? h("input", { "aria-label": `اكتب «${word}» للتأكيد`, autocomplete: "off", oninput: () => { d.querySelector("div.row:last-child button").disabled = plain(input.value.trim()) !== plain(word); } }) : null;
  return new Promise((done) => {
    let answer = null;
    d.replaceChildren(h("h2", {}, title), ...[content].flat(), ...(input ? [h("p", {}, "للتأكيد، اكتب: ", h("b", {}, word)), input] : []), h("div.row", { style: "margin-top:1rem" },
      buttons.map(([label, value, cls], i) => h("button" + (cls ? "." + cls : ""), { disabled: !!input && i === 0, onclick: () => { answer = value; d.close(); } }, label))));
    d.onclose = () => done(answer);
    d.showModal();
  });
}

// ---------- state

const S = {
  user: null, tab: "texts", drafts: new Map(), live: null, reports: [], open: null, goto: null,
  query: "", cat: "", form: null, loaded: false, showDone: false,
  added: { v: 0, items: [] }, arch: null, archView: "wait", archQuery: "", archCat: "", archMost: 100, sel: new Set(),
  head: false, helpers: [], log: null, logMost: 200, logWho: "", logQuery: "", accounts: null, who: "all", whoQuery: "", listY: 0,
};
let stops = [];
const dirty = () => !!S.form && !S.form.same();
const drafts = () => [...S.drafts.values()].sort((a, b) => a.order - b.order);
const kept = () => drafts().filter((d) => !d.deleted);
const catsOf = () => [...new Set(kept().map((d) => d.cat))];
addEventListener("beforeunload", (e) => { if (dirty()) e.preventDefault(); });

async function leaveForm() {
  if (!dirty()) return true;
  const a = await ask("لديك تعديل لم يُحفظ", h("p", {}, `في «${S.form.title()}». ماذا تريد أن تفعل؟`),
    [["حفظ", "save", "main"], ["تجاهل التعديل", "drop", "bad"], ["متابعة التحرير", null]]);
  if (a === "save") return S.form.save();
  return a === "drop";
}

/** How a draft differs from what the apps have now: "new", "changed", "gone" or "". */
function stateOf(d) {
  const p = S.live?.items.find((i) => i.id === d.id);
  const shown = !d.deleted && !d.hidden;
  if (!p) return shown ? "new" : "";
  if (!shown) return "gone";
  return p.title !== d.title || p.cat !== d.cat || p.hash !== d.hash ? "changed" : "";
}
const visible = () => kept().filter((d) => !d.hidden);
function pending() {
  const list = drafts().map((d) => [d, stateOf(d)]).filter(([, s]) => s);
  const ids = visible().map((d) => d.id).join();
  const now = (S.live?.items ?? []).map((i) => i.id).join();
  return { list, moved: !list.length && ids !== now };
}

// ---------- signing in

A.onAuthStateChanged(auth, async (u) => {
  stops.forEach((f) => f());
  stops = [];
  Object.assign(S, { user: u, loaded: false, open: null, form: null, live: null, reports: [], accounts: null, helpers: [], log: null, head: false, tab: "texts" });
  S.drafts.clear();
  if (!u) return drawLogin();
  $("app").replaceChildren(h("p.wait", {}, "جارٍ التحميل…"));
  try {
    S.head = (await F.getDoc(F.doc(db, "admins", u.uid))).exists();
    if (!S.head) {
      const me = u.email && u.emailVerified ? await F.getDoc(F.doc(db, "helpers", u.email)) : null;
      if (!me?.exists()) return drawDenied(u);
      // The parts of the panel this helper was given; none named means all of them.
      S.can = Array.isArray(me.data().can) ? me.data().can : null;
      S.tab = PARTS.map(([k]) => k).find(may) ?? "texts";
    }
  } catch (e) { return drawFailed(e); }
  let first = 0;
  const ready = () => { first += 1; if (first >= (may("reports") ? 5 : 4)) { S.loaded = true; draw(); } };
  const watch = (q, f) => {
    let seen = false;
    stops.push(F.onSnapshot(q, (s) => { f(s); if (!seen) { seen = true; ready(); } else if (S.loaded) refresh(); }, drawFailed));
  };
  watch(F.collection(db, "drafts"), (s) => { for (const c of s.docChanges()) c.type === "removed" ? S.drafts.delete(c.doc.id) : S.drafts.set(c.doc.id, { ...c.doc.data(), id: c.doc.id }); });
  watch(F.doc(db, "published", "current"), (s) => { S.live = s.exists() ? JSON.parse(s.data().json) : null; });
  watch(F.doc(db, "published", "config"), (s) => { S.config = settled(s.exists() ? JSON.parse(s.data().json) : { v: 0, notice: null, sections: null }); });
  watch(F.doc(db, "published", "hadith"), (s) => { S.added = s.exists() ? JSON.parse(s.data().json) : { v: 0, items: [] }; });
  if (may("reports")) watch(F.query(F.collection(db, "reports"), F.orderBy("at", "desc"), F.limit(400)), (s) => { S.reports = s.docs.map((d) => ({ ...d.data(), id: d.id })); });
});

function drawLogin(msg) {
  const err = h("p.err", { role: "alert" }, msg ?? "");
  const go = async (f) => { err.textContent = ""; try { await f(); } catch (e) {
    if (e.code === "auth/popup-closed-by-user" || e.code === "auth/cancelled-popup-request") return;
    console.error(e);
    err.textContent = e.code === "auth/popup-blocked" ? "منع المتصفح نافذة الدخول. اسمح بالنوافذ المنبثقة ثم أعد المحاولة." : "تعذّر تسجيل الدخول. حاول مرة أخرى.";
  } };
  $("app").replaceChildren(h("div.login", {}, h("h1", {}, "تسميع"), h("p", {}, "لوحة التحكم"),
    h("button.main", { onclick: () => go(() => A.signInWithPopup(auth, new A.GoogleAuthProvider())) }, "الدخول بحساب Google"), err));
}
const signOut = () => A.signOut(auth);
function drawDenied(u) {
  $("app").replaceChildren(h("div.login", {}, h("h1", {}, "تسميع"), h("p", {}, "هذا الحساب غير مصرّح له بدخول لوحة التحكم. اطلب من مدير التطبيق إضافة بريدك ثم أعد تحميل الصفحة."),
    h("p.hint", {}, u.email ?? "", h("br"), "رقم الحساب: ", h("code", { dir: "ltr" }, u.uid)), h("button", { onclick: signOut }, "الدخول بحساب آخر")));
}
function drawFailed(e) {
  $("app").replaceChildren(h("div.login", {}, h("h1", {}, "تسميع"), h("p", {}, explain(e)), h("button", { onclick: () => location.reload() }, "إعادة المحاولة")));
}

// ---------- the page

const fresh = () => S.reports.filter((r) => !r.done).length;

// The panel's parts a helper can be given: [tab, its name].
const PARTS = [["texts", "النصوص"], ["reports", "البلاغات"], ["hadith", "أرشيف الروايات"], ["app", "إعدادات التطبيق"]];
const may = (part) => S.head || !S.can || S.can.includes(part);

function draw() {
  const n = fresh();
  document.title = (n ? `(${n}) ` : "") + "تسميع · لوحة التحكم";
  const tab = (id, label, count) => h("button", { "aria-current": S.tab === id ? "page" : null, onclick: async () => {
    if (S.tab === id || !(await leaveForm())) return;
    S.form = null; S.open = null; S.tab = id; draw();
  } }, label, count ? h("span.count", {}, num(count)) : null);
  $("app").replaceChildren(
    h("header", {}, h("span.brand", {}, "تسميع"),
      h("nav", {}, ...PARTS.filter(([k]) => may(k)).map(([k, name]) => tab(k, name, k === "reports" ? n : 0)), S.head ? tab("log", "السجل") : null, S.head ? tab("accounts", "الحسابات") : null, tab("history", "الإصدارات")),
      h("button.bare.who", { onclick: async () => { if (await leaveForm()) { S.form = null; signOut(); } } }, "خروج")),
    h("main", { id: "main" }));
  refresh();
}

/** Redraws what can change under the reader's hands, leaving an open form alone. */
function refresh() {
  const n = fresh(), badge = document.querySelector("nav .count");
  document.title = (n ? `(${n}) ` : "") + "تسميع · لوحة التحكم";
  if (!!badge !== !!n) { if (!S.form) return draw(true); }
  else if (badge) badge.textContent = num(n);
  if (S.tab === "reports") return drawReports();
  if (S.tab === "history") return drawHistory();
  if (S.tab === "hadith") return drawArchive();
  if (S.tab === "app") return S.cfgV === S.config.v && $("main").querySelector(".card") ? null : drawConfig();
  if (S.tab === "accounts") return drawAccounts();
  if (S.tab === "log") return $("log") ? null : drawLog();
  if (!S.drafts.size) return drawImport();
  if (!$("list")) {
    $("main").replaceChildren(h("div", { id: "bar" }), h("div.split", { id: "split" }, h("div.side", {}, tools(), h("div", { id: "list" })), h("div.pane", { id: "pane" })));
    drawPane();
  }
  drawBar();
  drawList();
}

function drawImport() {
  const b = h("button.main", { onclick: async () => {
    b.disabled = true; b.textContent = "جارٍ الاستيراد…";
    try { await importBundled(); toast("تم استيراد النصوص"); } catch (e) { toast(explain(e)); b.disabled = false; b.textContent = "استيراد النصوص"; }
  } }, "استيراد النصوص");
  $("main").replaceChildren(h("div.card.empty", {}, h("p", {}, "لا توجد نصوص هنا بعد. ابدأ باستيراد النصوص الموجودة في التطبيق حالياً، ثم عدّلها كما تشاء."), b));
}

/** The texts shipped inside the apps, as the first drafts. */
async function importBundled() {
  const r = await fetch("../ios/Tasmee3/texts.json");
  if (!r.ok) throw { say: "تعذّر تحميل ملف النصوص." };
  // Left out of the apps at the owner's request (see ContentView.swift).
  const hidden = ["دعاء الجوشن الكبير", "دعاء أبي حمزة الثمالي"];
  const batch = F.writeBatch(db);
  for (const [i, t] of (await r.json()).entries()) {
    const text = t.lines.join("\n");
    batch.set(F.doc(db, "drafts", "t" + String(i + 1).padStart(3, "0")),
      { title: t.title, cat: t.cat, text, hash: await hashOf(text), order: (i + 1) * 1000, hidden: hidden.includes(t.title), deleted: false, at: Date.now() });
  }
  note(batch, { what: "import" });
  await batch.commit();
}

function drawBar() {
  const { list, moved } = pending();
  $("bar").replaceChildren(...(list.length || moved ? [h("div.bar", {},
    h("span", {}, !S.live ? "لم تُنشر النصوص من اللوحة بعد." : list.length ? `تعديلات محفوظة لم تُنشر: ${num(list.length)}` : "تغيّر ترتيب النصوص ولم يُنشر."),
    h("button.go", { onclick: publish }, "نشر للمستخدمين"))] : []));
}

function tools() {
  const sel = h("select", { "aria-label": "التصنيف", onchange: (e) => { S.cat = e.target.value; drawList(); } });
  sel.id = "catFilter";
  return h("div.tools", {},
    h("input", { type: "search", placeholder: "ابحث في العناوين والنصوص", "aria-label": "بحث", value: S.query, oninput: (e) => { S.query = e.target.value; drawList(); } }),
    h("div.row", {}, h("div.grow", {}, sel), h("button.main", { onclick: () => openText("new") }, "نص جديد")),
    h("button.bare", { id: "renameCat", onclick: renameCat }, "تعديل اسم التصنيف"));
}

const TAG = { new: ["جديد", "green"], changed: ["معدّل", ""], gone: ["سيُزال", "red"] };

function drawList() {
  const sel = $("catFilter"), all = catsOf();
  if (S.cat && S.cat !== "*trash" && !all.includes(S.cat)) S.cat = "";
  const gone = drafts().filter((d) => d.deleted);
  sel.replaceChildren(h("option", { value: "" }, "كل التصنيفات"), ...all.map((c) => h("option", { value: c }, c)),
    ...(gone.length ? [h("option", { value: "*trash" }, `المحذوفة (${num(gone.length)})`)] : []));
  sel.value = S.cat;
  $("renameCat").hidden = !S.cat || S.cat === "*trash";
  const q = plain(S.query.trim());
  const shown = (S.cat === "*trash" ? gone : kept().filter((d) => !S.cat || d.cat === S.cat))
    .filter((d) => !q || plain(d.title).includes(q) || plain(d.text).includes(q));
  const out = [];
  for (const c of new Set(shown.map((d) => d.cat))) {
    const items = h("div.items");
    out.push(h("div.cat", {}, c), items);
    for (const d of shown.filter((x) => x.cat === c)) {
      const t = TAG[stateOf(d)];
      items.append(h("button.item", { "aria-current": S.open === d.id ? "true" : null, onclick: () => openText(d.id) }, h("b", {}, d.title),
        t ? h("span.tag" + (t[1] ? "." + t[1] : ""), {}, t[0]) : null, d.hidden && !d.deleted ? h("span.tag.grey", {}, "مخفي") : null));
    }
  }
  $("list").replaceChildren(...(out.length ? out : [h("p.empty", {}, "لا توجد نتائج")]));
}

async function renameCat() {
  const old = S.cat, input = h("input", { value: old });
  if (!(await leaveForm())) return;
  S.form = null; S.open = null; drawPane();
  const ok = await ask("تعديل اسم التصنيف", [input, h("p.hint", {}, "يتغيّر الاسم في كل نصوص هذا التصنيف.")], [["حفظ", true, "main"], ["إلغاء", null]]);
  const name = input.value.trim().replace(/\s+/g, " ");
  if (!ok || !name || name === old) return;
  try {
    const b = F.writeBatch(db);
    for (const d of drafts().filter((x) => x.cat === old)) b.update(F.doc(db, "drafts", d.id), { cat: name, at: Date.now() });
    note(b, { what: "category", title: name, json: { fields: [["التصنيف", old, name]] } });
    S.cat = name;
    await b.commit();
    toast("تم الحفظ");
  } catch (e) { toast(explain(e)); }
}

/** `seed`: what a new text begins with (one a reader offered). */
async function openText(id, goto, seed) {
  if (id === S.open && !goto) return;
  if (!(await leaveForm())) return;
  if (!S.open) S.listY = scrollY;
  S.form = null; S.open = id; S.goto = goto ?? null; S.seed = seed ?? null;
  drawPane(); drawList();
  if (!id) return scrollTo(0, S.listY);
  if (!goto) scrollTo(0, 0);
  // The list moved to the side: keep the chosen text in sight there.
  const side = document.querySelector(".side"), item = side.querySelector("[aria-current=true]");
  if (item) side.scrollTop += item.getBoundingClientRect().top - side.getBoundingClientRect().top - side.clientHeight / 3;
}

// ---------- editing one text

function drawPane() {
  const pane = $("pane"), d = S.open === "new" ? null : S.drafts.get(S.open);
  $("split").classList.toggle("open", !!S.open);
  if (!S.open || (S.open !== "new" && !d)) {
    S.open = null; S.form = null;
    return pane.replaceChildren();
  }
  const back = h("button.bare.back", { onclick: () => openText(null) }, "→ عرض كل النصوص");
  if (d?.deleted) return pane.replaceChildren(back, h("div.card", {}, h("h2", {}, d.title), h("p", {}, "هذا النص محذوف."),
    h("div.row", {}, h("button.main", { onclick: () => put(d, "restore", { deleted: false }, "تمت استعادة النص") }, "استعادة"))));

  const base = d ?? { title: "", cat: S.cat && S.cat !== "*trash" ? S.cat : "", text: "", hidden: false };
  const from = d ? base : { ...base, ...S.seed };
  const props = { spellcheck: false, autocomplete: "off", autocapitalize: "off" };
  const title = h("input", { id: "fTitle", value: from.title, ...props });
  const cat = h("input", { id: "fCat", value: base.cat, ...props });
  const body = h("textarea.body", { id: "fBody", value: from.text, ...props });
  const hidden = h("input", { type: "checkbox", checked: base.hidden, style: "width:auto" });
  for (const e of [title, cat, body]) e.setAttribute("autocorrect", "off");
  const info = h("p.hint"), err = h("p.err", { role: "alert" });
  const save = h("button.main", { onclick: () => S.form.save() }, "حفظ");
  const count = () => {
    const t = tidy(body.value);
    const at = body.value.slice(0, body.selectionStart).split("\n").filter((l) => l.trim()).length;
    info.textContent = `${num(t ? t.split("\n").length : 0)} مقطع · ${num(words(t))} كلمة · المؤشر عند المقطع ${num(Math.max(1, at))}`;
    save.disabled = S.form.same();
  };
  const read = () => ({ title: title.value.trim().replace(/\s+/g, " "), cat: cat.value.trim().replace(/\s+/g, " "), text: tidy(body.value), hidden: hidden.checked });
  S.form = {
    title: () => read().title || "نص جديد",
    same: () => { const n = read(); return ["title", "cat", "text", "hidden"].every((k) => n[k] === base[k]); },
    save: async () => {
      const n = read();
      const clash = kept().find((x) => x.title === n.title && x.id !== d?.id);
      err.textContent = !n.title ? "اكتب عنوان النص." : !n.cat ? "اكتب التصنيف." : !n.text ? "النص فارغ." : clash ? "يوجد نص آخر بهذا العنوان." : new Blob([n.text]).size > 900000 ? "النص طويل جداً." : "";
      if (err.textContent) return false;
      // Someone else saved this text while it was open here.
      const cur = d && S.drafts.get(d.id);
      if (d && (!cur || cur.deleted || ["title", "cat", "text", "hidden"].some((k) => cur[k] !== base[k]))) {
        const a = await ask("تغيّر هذا النص أثناء تعديلك", h("p", {}, "حفظه شخص آخر بعد أن فتحته. إذا حفظت الآن فسيحلّ تعديلك محلّ تعديله."),
          [["حفظ تعديلي", "mine", "bad"], ["فتح النسخة الأحدث وترك تعديلي", "theirs"], ["متابعة التحرير", null]]);
        if (a === "theirs") { S.form = null; drawPane(); return false; }
        if (a !== "mine") return false;
      }
      save.disabled = true;
      try {
        n.hash = await hashOf(n.text);
        const id = d?.id ?? F.doc(F.collection(db, "drafts")).id;
        const last = kept().filter((x) => x.cat === n.cat && x.id !== id).at(-1);
        // A new text, or one moved to another category, goes after that category's last one.
        if (!d || d.cat !== n.cat) n.order = last ? between(last) : (drafts().at(-1)?.order ?? 0) + 1000;
        const b = F.writeBatch(db);
        b.set(F.doc(db, "drafts", id), { deleted: false, ...n, at: Date.now() }, { merge: true });
        note(b, { what: d ? "edit" : "new", id, title: n.title, json: changes(cur ?? { title: "", cat: "", text: "", hidden: false }, n) });
        await b.commit();
        S.open = id; S.form = null; S.goto = null;
        drawPane(); drawList(); drawBar();
        toast("حُفظ التعديل. لن يصل إلى المستخدمين حتى تنشره.");
        return true;
      } catch (e) { err.textContent = explain(e); save.disabled = false; return false; }
    },
  };
  for (const e of [title, cat, body, hidden]) e.addEventListener("input", count);
  body.addEventListener("click", count); body.addEventListener("keyup", count);

  pane.replaceChildren(back, h("div.card", {},
    h("div.field", {}, h("label", { htmlFor: "fTitle" }, "العنوان"), title),
    h("div.field", {}, h("label", { htmlFor: "fCat" }, "التصنيف"), picker(cat, catsOf),
      h("p.hint", {}, "اختر من القائمة، أو اكتب اسم التصنيف. الاسم الجديد يُنشئ تصنيفاً جديداً.")),
    h("div.field", {}, h("label", { htmlFor: "fBody" }, "النص"), body, info, h("p.hint", {}, "كل سطر مقطع. ضع الكلمات الاختيارية بين [ ].")),
    h("label", { className: "row", style: "font-size:15px;color:inherit" }, hidden, "إخفاء النص من التطبيق"),
    err,
    h("div.stick.row", {}, save,
      d ? h("button", { onclick: () => step(d, -1) }, "تقديم ↑") : null, d ? h("button", { onclick: () => step(d, 1) }, "تأخير ↓") : null,
      d ? h("button.bad", { onclick: () => remove(d) }, "حذف") : h("button", { onclick: () => openText(null) }, "إلغاء"))));
  count();
  if (S.goto) { mark(body, S.goto); count(); }
}

/** A text box with a list under it: opening shows every choice, typing narrows them, anything may be typed. */
function picker(input, choices) {
  const list = h("div.menu", { id: input.id + "List", role: "listbox", hidden: true });
  const arrow = h("button.bare.arrow", { type: "button", tabIndex: -1, "aria-label": "عرض التصنيفات" }, "▾");
  let at = -1;
  const point = (i) => {
    at = i;
    [...list.children].forEach((o, n) => o.classList.toggle("at", n === i));
    const o = list.children[i];
    if (o) { input.setAttribute("aria-activedescendant", o.id); o.scrollIntoView({ block: "nearest" }); } else input.removeAttribute("aria-activedescendant");
  };
  const show = (on, q = "") => {
    const shown = on ? choices().filter((c) => plain(c).includes(plain(q.trim()))) : [];
    list.replaceChildren(...shown.map((c, n) => h("div.option", { id: `${input.id}Option${n}`, role: "option", "aria-selected": String(c === input.value),
      onmousedown: (e) => e.preventDefault(), onclick: () => choose(c) }, c)));
    list.hidden = !shown.length;
    input.setAttribute("aria-expanded", String(!list.hidden));
    point(q ? -1 : shown.indexOf(input.value));
  };
  const choose = (c) => { input.value = c; show(false); input.dispatchEvent(new Event("input")); };
  for (const [k, v] of Object.entries({ role: "combobox", "aria-autocomplete": "list", "aria-controls": list.id, "aria-expanded": "false" })) input.setAttribute(k, v);
  input.addEventListener("input", (e) => { if (e.isTrusted) show(true, input.value); });
  input.addEventListener("click", () => { if (list.hidden) show(true); });
  input.addEventListener("blur", () => show(false));
  input.addEventListener("keydown", (e) => {
    const n = list.children.length;
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      if (list.hidden) show(true); else point(e.key === "ArrowDown" ? (at + 1) % n : (at <= 0 ? n : at) - 1);
    } else if (e.key === "Enter" && !list.hidden && at >= 0) { e.preventDefault(); choose(list.children[at].textContent); }
    else if (e.key === "Escape" && !list.hidden) { e.preventDefault(); show(false); }
  });
  arrow.addEventListener("mousedown", (e) => e.preventDefault());
  arrow.addEventListener("click", () => { const on = list.hidden; input.focus(); show(on); });
  return h("div.picker", {}, input, arrow, list);
}

/** Selects the reported word inside its segment and scrolls to it. */
function mark(body, { seg, word }) {
  const lines = body.value.split("\n");
  if (seg == null || seg < 0 || seg >= lines.length) return;
  let at = lines.slice(0, seg).reduce((n, l) => n + l.length + 1, 0);
  const i = word ? lines[seg].indexOf(word) : -1;
  const from = i < 0 ? at : at + i, to = i < 0 ? at + lines[seg].length : from + word.length;
  body.focus({ preventScroll: true });
  body.setSelectionRange(from, to);
  // Where the segment falls: measured with the lines before it alone in the box.
  const all = body.value;
  const h0 = body.style.minHeight, hh = body.style.height;
  body.style.minHeight = "0"; body.style.height = "0"; body.value = all.slice(0, at);
  const y = body.scrollHeight;
  body.value = all; body.style.minHeight = h0; body.style.height = hh;
  body.setSelectionRange(from, to);
  body.scrollTop = Math.max(0, y - 120);
  body.scrollIntoView({ block: "center" });
}

async function put(d, what, change, said) {
  try {
    const b = F.writeBatch(db);
    b.update(F.doc(db, "drafts", d.id), { ...change, at: Date.now() });
    note(b, { what, id: d.id, title: d.title });
    await b.commit();
    drawPane(); drawList(); drawBar();
    toast(said);
  } catch (e) { toast(explain(e)); }
}

async function remove(d) {
  const ok = await ask(`حذف «${d.title}»؟`, h("p", {}, "يُزال من التطبيق عند النشر التالي، ويمكنك استعادته من «المحذوفة»."), [["حذف", true, "bad"], ["إلغاء", null]]);
  if (!ok) return;
  S.form = null; S.open = null;
  put(d, "delete", { deleted: true }, "حُذف النص");
}

/** An order just after [d] and before whatever follows it. */
function between(d) {
  const next = drafts().find((x) => x.order > d.order);
  return next ? (d.order + next.order) / 2 : d.order + 1000;
}

async function step(d, by) {
  const mates = kept().filter((x) => x.cat === d.cat), other = mates[mates.findIndex((x) => x.id === d.id) + by];
  if (!other) return toast(by < 0 ? "النص هو الأول في تصنيفه" : "النص هو الأخير في تصنيفه");
  const mine = S.drafts.get(d.id).order;
  try {
    const b = F.writeBatch(db);
    b.update(F.doc(db, "drafts", d.id), { order: other.order });
    b.update(F.doc(db, "drafts", other.id), { order: mine });
    note(b, { what: by < 0 ? "up" : "down", id: d.id, title: d.title });
    await b.commit();
    toast("تغيّر الترتيب");
  } catch (e) { toast(explain(e)); }
}

// ---------- publishing

/** Lines taken out and put in, by longest common subsequence. */
function diff(a, b) {
  while (a.length && b.length && a[0] === b[0]) { a = a.slice(1); b = b.slice(1); }
  while (a.length && b.length && a.at(-1) === b.at(-1)) { a = a.slice(0, -1); b = b.slice(0, -1); }
  if (a.length * b.length > 4e6) return [...a.map((t) => ["del", t]), ...b.map((t) => ["add", t])];
  const L = Array.from({ length: a.length + 1 }, () => new Uint16Array(b.length + 1));
  for (let i = a.length - 1; i >= 0; i--) for (let j = b.length - 1; j >= 0; j--) L[i][j] = a[i] === b[j] ? L[i + 1][j + 1] + 1 : Math.max(L[i + 1][j], L[i][j + 1]);
  const out = [];
  let i = 0, j = 0;
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && a[i] === b[j]) { i++; j++; }
    else if (i < a.length && (j >= b.length || L[i + 1][j] >= L[i][j + 1])) out.push(["del", a[i++]]);
    else out.push(["add", b[j++]]);
  }
  return out;
}

async function changeView(d, state) {
  const p = S.live?.items.find((i) => i.id === d.id), [label, cls] = TAG[state];
  const head = [h("b", {}, d.title), h("span.tag" + (cls ? "." + cls : ""), {}, label)];
  const notes = [];
  if (state === "changed") {
    if (p.title !== d.title) notes.push(["del", p.title], ["add", d.title]);
    if (p.cat !== d.cat) notes.push(["del", p.cat], ["add", d.cat]);
    if (p.hash !== d.hash) {
      const old = await F.getDoc(F.doc(db, "bodies", p.hash));
      notes.push(...diff((old.data()?.text ?? "").split("\n"), d.text.split("\n")));
    }
  }
  return notes.length ? h("details", {}, h("summary", {}, head), h("div.diff", {}, notes.map(([c, t]) => h("p." + c, {}, t)))) : h("p", { style: "margin:.3rem 0" }, head);
}

async function publish() {
  if (!(await leaveForm())) return;
  S.form = null; if (S.open === "new") S.open = null; drawPane();
  const { list } = pending(), out = visible(), base = S.live;
  if (!out.length) return toast("لا يمكن النشر من دون أي نص.");
  try {
    const gone = list.filter(([, s]) => s === "gone").length;
    const views = base ? await Promise.all(list.map(([d, s]) => changeView(d, s))) : [h("p", {}, `عدد النصوص: ${num(out.length)}`)];
    const ok = await ask("نشر التعديلات؟", [h("p", {}, "ستصل إلى كل المستخدمين عند فتح التطبيق مع توفّر الإنترنت."),
      gone ? h("p.err", {}, `سيُزال من التطبيق: ${num(gone)}`) : null, ...(views.length ? views : [h("p", {}, "تغيّر ترتيب النصوص فقط.")])].filter(Boolean),
      [["نشر", true, "go"], ["إلغاء", null]], gone >= MANY ? "حذف" : null);
    if (!ok) return;
    const titles = new Set(out.map((d) => d.title));
    const items = out.map((d) => {
      const p = base?.items.find((i) => i.id === d.id);
      // The titles it had before, so the apps carry a reader's progress over to the new one.
      const old = [...new Set([...(p?.old ?? []), ...(p ? [p.title] : [])])].filter((t) => !titles.has(t));
      return { id: d.id, title: d.title, cat: d.cat, hash: d.hash, ...(old.length ? { old } : {}) };
    });
    const have = new Set((base?.items ?? []).map((i) => i.hash));
    await send(items, out.filter((d) => !have.has(d.hash)).map((d) => [d.hash, d.text]), base, { what: "publish", json: { texts: base ? list.map(([d, s]) => [d.title, s]) : [] } });
    toast("تم النشر");
  } catch (e) { toast(explain(e)); }
}

/** Bodies first, then the list that names them, so the apps never see a list with a missing text. */
async function send(items, bodies, base, entry) {
  for (let i = 0; i < bodies.length; i += 50) {
    const b = F.writeBatch(db);
    for (const [hash, text] of new Map(bodies.slice(i, i + 50))) b.set(F.doc(db, "bodies", hash), { text });
    await b.commit();
  }
  await F.runTransaction(db, async (t) => {
    const cur = await t.get(F.doc(db, "published", "current"));
    const v = cur.exists() ? JSON.parse(cur.data().json).v : 0;
    if (v !== (base?.v ?? 0)) throw { say: "نُشر إصدار آخر قبل قليل. راجع التعديلات ثم انشر من جديد." };
    const json = JSON.stringify({ v: v + 1, at: Date.now(), items });
    t.set(F.doc(db, "published", "current"), { json });
    t.set(F.doc(db, "history", String(v + 1).padStart(6, "0")), { v: v + 1, json });
    note(t, { ...entry, v: v + 1 });
  });
}

// ---------- earlier versions

async function drawHistory() {
  const v = S.live?.v;
  if ($("history")?.dataset.v === String(v)) return;
  const box = h("div", { id: "history" });
  box.dataset.v = v;
  $("main").replaceChildren(h("p.hint", {}, "كل نشر يُحفظ هنا، ويمكنك الرجوع إلى أي إصدار سابق."), box);
  if (!v) return box.append(h("p.empty", {}, "لم يُنشر أي إصدار بعد."));
  try {
    const s = await F.getDocs(F.query(F.collection(db, "history"), F.orderBy("v", "desc"), F.limit(50)));
    const by = new Map(!S.head ? [] : (await F.getDocs(F.query(F.collection(db, "log"), F.orderBy("v", "desc"), F.limit(50)))).docs.map((x) => [x.data().v, x.data()]));
    box.replaceChildren(...s.docs.map((x) => JSON.parse(x.data().json)).map((m) => h("div.card.row", {},
      h("div.grow", {}, h("b", {}, `الإصدار ${num(m.v)}`), m.v === v ? h("span.tag.green", {}, "الحالي") : null, h("div.hint", {}, `${when(m.at)} · ${num(m.items.length)} نصاً`),
        by.has(m.v) ? h("div.hint", {}, "نشره ", person(by.get(m.v))) : null),
      m.v === v ? null : h("button", { onclick: () => goBack(m) }, "الرجوع إليه"))));
  } catch (e) { box.replaceChildren(h("p.err", {}, explain(e))); }
}

async function goBack(m) {
  const then = new Map(m.items.map((i) => [i.id, i]));
  const binned = kept().filter((d) => !d.hidden && !then.has(d.id)).length;
  const changed = m.items.filter((i) => { const d = S.drafts.get(i.id); return !d || d.deleted || d.hidden || d.title !== i.title || d.cat !== i.cat || d.hash !== i.hash; }).length;
  const ok = await ask(`الرجوع إلى الإصدار ${num(m.v)}؟`, [h("p", {}, "ستعود النصوص كما كانت في هذا الإصدار عند كل المستخدمين، وستُستبدل بها المسودات الحالية."),
    h("p", {}, `نصوص تتغيّر أو تعود: ${num(changed)}`), h("p" + (binned ? ".err" : ""), {}, `نصوص تنتقل إلى «المحذوفة»: ${num(binned)}`)],
    [["الرجوع والنشر", true, "go"], ["إلغاء", null]], "رجوع");
  if (!ok) return;
  try {
    const bodies = await Promise.all(m.items.map(async (i) => (await F.getDoc(F.doc(db, "bodies", i.hash))).data()?.text));
    if (bodies.some((t) => t == null)) throw { say: "تعذّر تحميل نصوص هذا الإصدار." };
    const titles = new Set(m.items.map((i) => i.title)), base = S.live;
    const items = m.items.map((i) => {
      const p = base.items.find((x) => x.id === i.id);
      const old = [...new Set([...(i.old ?? []), ...(p?.old ?? []), ...(p ? [p.title] : [])])].filter((t) => !titles.has(t));
      return { id: i.id, title: i.title, cat: i.cat, hash: i.hash, ...(old.length ? { old } : {}) };
    });
    await send(items, [], base, { what: "back", title: String(m.v) });
    const b = F.writeBatch(db), ids = new Set(m.items.map((i) => i.id));
    m.items.forEach((i, n) => b.set(F.doc(db, "drafts", i.id), { title: i.title, cat: i.cat, hash: i.hash, text: bodies[n], order: (n + 1) * 1000, hidden: false, deleted: false, at: Date.now() }));
    // Hidden drafts were never out, so going back leaves them as they are, after the rest.
    drafts().filter((d) => !ids.has(d.id)).forEach((d, n) => b.update(F.doc(db, "drafts", d.id), { order: (m.items.length + n + 1) * 1000, ...(d.hidden ? {} : { deleted: true }) }));
    await b.commit();
    toast("تم الرجوع إلى الإصدار السابق ونشره");
  } catch (e) { toast(explain(e)); }
}

// ---------- reports

function drawReports() {
  const same = new Map();
  const key = (r) => [r.text, r.seg, r.word].join("|");
  for (const r of S.reports) if (r.word && !r.done) same.set(key(r), (same.get(key(r)) ?? 0) + 1);
  const shown = S.reports.filter((r) => S.showDone || !r.done);
  // Where readers stumble: the texts and the words most reported, of the latest 400 reports, settled or not.
  const top = (of) => { const m = new Map(); for (const r of S.reports) { const k = r.body ? null : of(r); if (k) m.set(k, (m.get(k) ?? 0) + 1); } return [...m].sort((a, b) => b[1] - a[1]).slice(0, 8); };
  const table = (title, rows) => h("div", { style: "flex:1;min-width:14rem" }, h("h3", {}, title),
    ...(rows.length ? rows.map(([k, n]) => h("div.row", { style: "padding:.2rem 0" }, h("span.grow", {}, k), h("span.hint", {}, num(n)))) : [h("p.hint", {}, "لا شيء بعد.")]));
  const stats = h("details.card", { open: S.statsOpen, ontoggle: (e) => { S.statsOpen = e.target.open; } }, h("summary", {}, "أين يتعثر القرّاء؟"),
    h("p.hint", {}, `من آخر ${num(S.reports.length)} بلاغاً، المعالَج منها وغير المعالَج.`),
    h("div.row", { style: "flex-wrap:wrap;align-items:flex-start;gap:1.5rem" },
      table("أكثر النصوص بلاغات", top((r) => r.text)),
      table("أكثر الكلمات بلاغات", top((r) => r.word && r.text ? `${r.word} · ${r.text}` : null)),
      table("أسباب البلاغ", top((r) => r.reason || r.kind))));
  $("main").replaceChildren(stats,
    h("div.row", { style: "margin-bottom:1rem" }, h("span.grow", {}, `بلاغات جديدة: ${num(fresh())}`),
      h("button", { onclick: () => { S.showDone = !S.showDone; drawReports(); } }, S.showDone ? "إخفاء المنتهية" : "عرض المنتهية")),
    ...(shown.length ? shown.map((r) => {
      const d = r.text && !r.body && find(r.text), n = same.get(key(r));
      return h("div.card.report" + (r.done ? ".done" : ""), {},
        h("div.row", {}, h("span.tag" + (r.kind === "شكوى" || r.kind === "مشكلة" ? ".red" : ".green"), {}, r.kind), n > 1 && !r.done ? h("span.tag", {}, `${num(n)} بلاغات على هذه الكلمة`) : null, h("span.hint", {}, `${when(r.at)} · ${r.app}`)),
        r.word ? h("h3", {}, r.word) : null,
        r.text ? h("div", {}, r.text, r.seg >= 0 ? ` · مقطع ${num(r.seg + 1)}` : "") : null,
        r.reason ? h("div", {}, r.reason) : null, r.note ? h("p", { style: "white-space:pre-wrap;margin:.4rem 0" }, r.note) : null,
        r.body ? h("details", {}, h("summary", {}, `النص (${num(words(r.body))} كلمة)`), h("p", { style: "white-space:pre-wrap" }, r.body)) : null,
        h("div.row", { style: "margin-top:.6rem" },
          d ? h("button.main", { onclick: () => { S.tab = "texts"; S.cat = ""; S.query = ""; S.open = null; draw(); openText(d.id, { seg: r.seg, word: r.word }); } }, "فتح النص عند الكلمة") : null,
          r.body && may("texts") ? h("button.main", { onclick: () => { S.tab = "texts"; S.cat = ""; S.query = ""; S.open = null; draw(); openText("new", null, { title: r.text, text: r.body }); } }, "أضفه إلى النصوص") : null,
          h("button", { onclick: () => settle(r) }, r.done ? "إعادة فتحه" : "تمت المعالجة")));
    }) : [h("p.empty", {}, "لا توجد بلاغات جديدة")]));
}
function settle(r) {
  const b = F.writeBatch(db);
  b.update(F.doc(db, "reports", r.id), { done: !r.done });
  note(b, { what: r.done ? "reopen" : "report", title: [r.kind, r.word, r.text].filter(Boolean).join(" · ") });
  b.commit().catch((e) => toast(explain(e)));
}
const find = (title) => kept().find((d) => d.title === title) ?? (() => { const i = S.live?.items.find((x) => x.old?.includes(title)); return i && kept().find((d) => d.id === i.id); })();

// ---------- the narrations' archive

/**
 * Narrations kept aside (archive.json, made in the repository) to be added to the apps when
 * the owner wants, and those already added from here. Taking some back returns them here.
 */
function drawArchive() {
  if (!S.arch) {
    $("main").replaceChildren(h("p.wait", {}, "جارٍ التحميل…"));
    if (S.arch === null) {
      S.arch = undefined;
      fetch("archive.json", { cache: "no-cache" }).then((r) => r.ok ? r.json() : Promise.reject({ say: "تعذّر تحميل ملف الأرشيف." }))
        .then((j) => { S.arch = j.items; if (S.tab === "hadith") drawArchive(); })
        .catch((e) => { S.arch = null; if (S.tab === "hadith") $("main").replaceChildren(h("p.empty.err", {}, explain(e))); });
    }
    return;
  }
  if (!$("arch")) {
    $("main").replaceChildren(h("div", { id: "archTop" }), h("div.tools", {},
      h("input", { type: "search", placeholder: "ابحث في نص الرواية أو قائلها أو مصدرها", "aria-label": "بحث", value: S.archQuery,
        oninput: (e) => { S.archQuery = e.target.value; S.archMost = 100; drawArchive(); } }),
      h("div.row", {}, h("div.grow", {}, h("select", { id: "archCat", "aria-label": "التصنيف", onchange: (e) => { S.archCat = e.target.value; S.archMost = 100; drawArchive(); } })))),
      h("div", { id: "archBar" }), h("div", { id: "arch" }));
  }
  const added = new Set(S.added.items.map((x) => x.title));
  const waiting = S.arch.filter((x) => !added.has(x.title));
  if (S.archView === "wait" && !waiting.length && S.added.items.length) S.archView = "added";
  const pool = S.archView === "added" ? S.added.items : waiting;
  for (const t of [...S.sel]) if (!pool.some((x) => x.title === t)) S.sel.delete(t);
  const view = (id, label, n) => h("button.tile", { "aria-pressed": S.archView === id ? "true" : "false",
    onclick: () => { S.archView = id; S.sel.clear(); S.archCat = ""; S.archMost = 100; drawArchive(); } }, h("strong", {}, num(n)), h("small", {}, label));
  $("archTop").replaceChildren(h("div.tiles", {}, view("wait", "في الأرشيف، لم تُضف بعد", waiting.length), view("added", "أُضيفت إلى التطبيق من هنا", S.added.items.length)),
    h("p.hint", {}, S.archView === "wait" ? "اختر ما تريد إضافته ثم اضغط «أضف إلى التطبيق». تظهر في التطبيقين عند فتحهما التالي، ولا تحتاج تحديثاً جديداً للتطبيق."
      : "هذه أُضيفت من الأرشيف. إن أعدتها إلى الأرشيف اختفت من التطبيقين، ويبقى حفظ من حفظها محفوظاً إن أُضيفت مرة أخرى."));
  const cats = [...new Set(pool.map((x) => x.cat))];
  if (S.archCat && !cats.includes(S.archCat)) S.archCat = "";
  $("archCat").replaceChildren(h("option", { value: "" }, `كل التصنيفات (${num(pool.length)})`),
    ...cats.map((c) => h("option", { value: c }, `${c} (${num(pool.filter((x) => x.cat === c).length)})`)));
  $("archCat").value = S.archCat;
  const q = plain(S.archQuery.trim());
  const shown = pool.filter((x) => (!S.archCat || x.cat === S.archCat) && (!q || [x.text, x.by, x.src, x.title].some((t) => plain(t).includes(q))));
  const n = S.sel.size, adding = S.archView === "wait";
  $("archBar").replaceChildren(h("div.row", { style: "margin-bottom:.8rem" },
    h("span.grow.hint", {}, `الظاهر: ${num(shown.length)} · المحدد: ${num(n)}`),
    h("button", { onclick: () => { shown.forEach((x) => S.sel.add(x.title)); drawArchive(); }, disabled: !shown.length }, "تحديد كل الظاهر"),
    n ? h("button.bare", { onclick: () => { S.sel.clear(); drawArchive(); } }, "إلغاء التحديد") : null,
    h("button." + (adding ? "go" : "bad"), { disabled: !n, onclick: () => moveHadith(adding) }, adding ? `أضف إلى التطبيق (${num(n)})` : `أعد إلى الأرشيف (${num(n)})`)));
  const card = (x) => {
    const box = h("input", { type: "checkbox", checked: S.sel.has(x.title), "aria-label": "تحديد", style: "width:auto;margin:0" });
    box.onchange = () => { box.checked ? S.sel.add(x.title) : S.sel.delete(x.title); drawArchive(); };
    return h("label.card.entry", { style: "display:flex;gap:.8rem;align-items:flex-start;cursor:pointer;font-weight:400;font-size:15px;color:inherit" }, box,
      h("div", { style: "flex:1" }, h("div.row", {}, h("span.tag.grey", {}, x.cat), h("span.hint", {}, `${x.by} · عدد الكلمات: ${num(words(x.text))}`)),
        h("p", { style: "font-family:Amiri,serif;font-size:21px;line-height:1.9;margin:.3rem 0" }, x.text), h("div.hint", {}, x.src)));
  };
  const out = shown.slice(0, S.archMost).map(card);
  if (shown.length > S.archMost) out.push(h("button", { onclick: () => { S.archMost += 200; drawArchive(); } }, `عرض المزيد (${num(shown.length - S.archMost)})`));
  $("arch").replaceChildren(...(out.length ? out : [h("p.empty", {}, adding && !waiting.length ? "أُضيف كل ما في الأرشيف." : "لا توجد نتائج")]));
}

/** Adds the chosen ones to published/hadith, or takes them back out; the log says which. */
async function moveHadith(adding) {
  const titles = [...S.sel], n = titles.length;
  const a = await ask(adding ? `إضافة ${num(n)} رواية إلى التطبيق` : `إعادة ${num(n)} رواية إلى الأرشيف`,
    h("p", {}, adding ? "ستظهر في التطبيقين لكل المستخدمين عند فتحهما التالي." : "ستختفي من التطبيقين عند فتحهما التالي، وتعود إلى الأرشيف هنا."),
    [[adding ? "أضف" : "أعدها", "go", adding ? "go" : "bad"], ["إلغاء", null]], !adding && n >= MANY ? "حذف" : null);
  if (a !== "go") return;
  try {
    await F.runTransaction(db, async (t) => {
      const ref = F.doc(db, "published", "hadith"), cur = await t.get(ref);
      const now = cur.exists() ? JSON.parse(cur.data().json) : { v: 0, items: [] };
      const have = new Set(now.items.map((x) => x.title));
      const items = adding ? [...now.items, ...S.arch.filter((x) => S.sel.has(x.title) && !have.has(x.title))] : now.items.filter((x) => !S.sel.has(x.title));
      const v = now.v + 1;
      t.set(ref, { json: JSON.stringify({ v, at: Date.now(), items }) });
      note(t, { what: adding ? "hadithAdd" : "hadithBack", title: `${num(n)} رواية`, json: { texts: titles.map((x) => [x, adding ? "new" : "gone"]) } });
    });
    S.sel.clear();
    toast(adding ? "أُضيفت إلى التطبيق" : "أُعيدت إلى الأرشيف");
  } catch (e) { toast(explain(e)); }
}

// ---------- the app's settings (published/config)

/** The sections the app came with, from the repository (the same file the apps are built with). */
async function shippedSections() {
  if (!S.shipped) {
    const r = await fetch("../ios/Tasmee3/sections.json", { cache: "no-cache" });
    if (!r.ok) throw { say: "تعذّر تحميل أقسام التطبيق." };
    S.shipped = (await r.json()).sections;
  }
  return S.shipped;
}

/** The occasions the app came with (the same file the apps are built with). */
async function shippedOccasions() {
  if (!S.shippedOcc) {
    const r = await fetch("../ios/Tasmee3/occasions.json", { cache: "no-cache" });
    if (!r.ok) throw { say: "تعذّر تحميل قائمة المناسبات." };
    S.shippedOcc = (await r.json()).items;
  }
  return S.shippedOcc;
}

const HMONTHS = ["محرم", "صفر", "ربيع الأول", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة", "رجب", "شعبان", "شهر رمضان", "شوال", "ذو القعدة", "ذو الحجة"];

/** The occasions of the Hijri year: the card each shows on its day, and the notice it sends. */
function occasionsCard(c) {
  const list = S.cfgOcc;
  const state = h("span.grow.hint");
  const mark = () => { state.textContent = S.cfgOccDirty ? "تغييرات لم تُنشر بعد" : (c.occasions ? "المعروض هو ما نُشر" : "المعروض هو قائمة التطبيق الأصلية"); };
  const touch = () => { S.cfgOccDirty = true; mark(); };
  mark();
  const rows = list.map((o, i) => h("div", { style: "padding:.6rem 0;border-top:1px solid var(--line)" },
    h("div.row", { style: "flex-wrap:wrap;gap:.4rem" },
      h("input", { type: "number", min: 1, max: 30, value: o.d, style: "width:4.2rem", "aria-label": "اليوم", oninput: (e) => { o.d = +e.target.value; touch(); } }),
      h("select", { style: "width:auto", "aria-label": "الشهر", onchange: (e) => { o.m = +e.target.value; touch(); } },
        ...HMONTHS.map((n, k) => h("option", { value: k + 1, selected: o.m === k + 1 }, n))),
      h("select", { style: "width:auto", "aria-label": "النوع", onchange: (e) => { o.kind = e.target.value; touch(); } },
        ...[["joy", "فرح (ولادة أو عيد)"], ["sorrow", "حزن (شهادة أو وفاة)"], ["amal", "ليلة أعمال (تذكير قبلها)"]].map(([v, n]) => h("option", { value: v, selected: o.kind === v }, n))),
      h("span.grow"),
      h("button.bad", { "aria-label": "احذف المناسبة", onclick: () => { list.splice(i, 1); S.cfgOccDirty = true; drawConfig(); } }, "حذف")),
    h("input", { value: o.title, maxlength: 120, placeholder: "العنوان، مثل: ذكرى ولادة الإمام الحسين عليه السلام", style: "margin-top:.4rem", "aria-label": "العنوان", oninput: (e) => { o.title = e.target.value; touch(); } }),
    h("textarea", { rows: 2, maxlength: 400, placeholder: "النص تحت العنوان، مثل: أسعد الله أيامكم…", style: "margin-top:.4rem", "aria-label": "النص", value: o.body ?? "", oninput: (e) => { o.body = e.target.value; touch(); } }),
    o.kind === "amal" ? null : h("input", { value: o.art ?? "", dir: "ltr", placeholder: "رابط صورة لنافذة المناسبة (اختياري) https://…", style: "margin-top:.4rem", "aria-label": "رابط الصورة", oninput: (e) => { o.art = e.target.value; touch(); } })));
  return h("div.card", {}, h("h2", {}, "المناسبات والإشعارات"),
    h("p.hint", {}, "لكل مناسبة تاريخها الهجري. الفرح والحزن: بطاقة ونافذة في الصفحة الرئيسية من مغرب الليلة التي قبلها إلى مغرب يومها، وإشعار عند ذلك المغرب لمن فعّل الإشعارات. ولك أن تضع رابط صورة تظهر في النافذة. ليلة الأعمال: اكتب تاريخ الليلة نفسها، ويصل التذكير عصر اليوم الذي قبلها. العنوان والنص هما ما يظهر في الإشعار والبطاقة كما تكتبهما."),
    h("div.row", {}, h("button", { onclick: () => { list.unshift({ m: 1, d: 1, kind: "joy", title: "", body: "" }); S.cfgOccDirty = true; drawConfig(); } }, "أضف مناسبة")),
    ...rows,
    h("div.row", { style: "margin-top:.8rem" }, state,
      c.occasions ? h("button.bad", { onclick: () => saveConfig({ occasions: null }, "العودة إلى قائمة المناسبات الأصلية") }, "العودة إلى الأصل") : null,
      h("button.go", { disabled: !S.cfgOccDirty && !!c.occasions, onclick: () => {
        if (list.some((o) => !o.title.trim())) return toast("لكل مناسبة عنوان");
        if (list.some((o) => !(o.d >= 1 && o.d <= 30))) return toast("اليوم بين ١ و٣٠");
        if (list.some((o) => (o.art ?? "").trim() && !o.art.trim().startsWith("https://"))) return toast("رابط الصورة يبدأ بـ https://");
        const out = list.map((o) => ({ m: o.m, d: o.d, kind: o.kind, title: o.title.trim(), body: (o.body ?? "").trim(), ...((o.art ?? "").trim() && o.kind !== "amal" ? { art: o.art.trim() } : {}) })).sort((a, b) => a.m - b.m || a.d - b.d);
        saveConfig({ occasions: out }, "نشر قائمة المناسبات");
      } }, "انشر المناسبات")));
}

/** The app's own narrations and door groups, read once. */
async function shippedDoors() {
  if (!S.shippedDoors) {
    const [a, b] = await Promise.all(["hadith", "hadithGroups"].map((n) => fetch(`../ios/Tasmee3/${n}.json`, { cache: "no-cache" })));
    if (!a.ok || !b.ok) throw { say: "تعذّر تحميل الروايات وأبوابها." };
    S.shippedDoors = { items: (await a.json()).items, groups: (await b.json()).groups };
  }
  return S.shippedDoors;
}

/** Arabic without its marks, for searching. */
const bare = (s) => s.normalize("NFD").replace(/[\u064B-\u065F\u0670\u0640]/g, "").replace(/[أإآٱ]/g, "ا");

/**
 * The doors of the narrations: which group each door sits in (the «الأبواب» sheet of the apps),
 * and single narrations moved to another door. Published as config.doors = {groups, moved}.
 */
function doorsCard(c) {
  const d = S.cfgDoors, shipped = S.shippedDoors;
  const have = new Set(shipped.items.map((x) => x.title));
  const all = shipped.items.concat((S.added?.items ?? []).filter((x) => !have.has(x.title)));
  const doorOf = (x) => d.moved[x.title] || x.cat;
  const count = {};
  for (const x of all) count[doorOf(x)] = (count[doorOf(x)] ?? 0) + 1;
  const named = new Set(d.groups.flatMap((g) => g.cats));
  const loose = Object.keys(count).filter((k) => !named.has(k));
  const state = h("span.grow.hint");
  const mark = () => { state.textContent = S.cfgDoorsDirty ? "تغييرات لم تُنشر بعد" : (c.doors ? "المعروض هو ما نُشر" : "المعروض هو ترتيب التطبيق الأصلي"); };
  const again = () => { S.cfgDoorsDirty = true; drawConfig(); };
  mark();

  /** Takes a door out of where it is and puts it in group `to` (-1: none). */
  const place = (door, to) => {
    for (const g of d.groups) g.cats = g.cats.filter((x) => x !== door);
    if (to >= 0) d.groups[to].cats.push(door);
    again();
  };
  const doorRow = (door, at) => h("div.row", { style: "padding:.25rem 0" },
    h("span.grow", {}, door, h("span.hint", {}, ` · ${num(count[door] ?? 0)}`)),
    h("select", { style: "width:auto", "aria-label": `مجموعة باب ${door}`, onchange: (e) => place(door, +e.target.value) },
      ...d.groups.map((g, k) => h("option", { value: k, selected: k === at }, g.name || "(بلا اسم)")),
      h("option", { value: -1, selected: at === -1 }, "أخرى")));
  const groups = d.groups.map((g, i) => h("div", { style: "padding:.6rem 0;border-top:1px solid var(--line)" },
    h("div.row", {},
      h("input.grow", { value: g.name, maxlength: 60, placeholder: "اسم المجموعة", "aria-label": "اسم المجموعة", oninput: (e) => { g.name = e.target.value; S.cfgDoorsDirty = true; mark(); } }),
      h("button", { disabled: i === 0, "aria-label": "ارفع المجموعة", onclick: () => { d.groups.splice(i - 1, 0, ...d.groups.splice(i, 1)); again(); } }, "↑"),
      h("button.bad", { disabled: g.cats.length > 0, title: g.cats.length ? "انقل أبوابها أولاً" : "", onclick: () => { d.groups.splice(i, 1); again(); } }, "حذف")),
    ...g.cats.map((door) => doorRow(door, i))));
  const others = loose.length ? h("div", { style: "padding:.6rem 0;border-top:1px solid var(--line)" },
    h("strong", {}, "أخرى"), h("span.hint", {}, " · أبواب بلا مجموعة، تظهر في آخر القائمة"), ...loose.map((door) => doorRow(door, -1))) : null;

  // One narration to another door. The results are drawn in place, so typing is not interrupted.
  const names = h("datalist", { id: "doorNames" }, ...Object.keys(count).map((k) => h("option", { value: k })));
  const found = h("div");
  const search = (q) => {
    S.cfgDoorQ = q;
    const b = bare(q.trim());
    const hits = b.length < 2 ? [] : all.filter((x) => bare(x.text + " " + x.title).includes(b)).slice(0, 15);
    found.replaceChildren(...hits.map((x) => {
      const to = h("input", { value: doorOf(x), style: "width:14rem", "aria-label": "الباب" });
      to.setAttribute("list", "doorNames"); // (read-only as a property)
      return h("div", { style: "padding:.5rem 0;border-top:1px solid var(--line)" },
        h("div.hint", {}, `${x.by} · ${x.src}`), h("div", {}, x.text.length > 160 ? x.text.slice(0, 160) + "…" : x.text),
        h("div.row", { style: "margin-top:.3rem" }, h("span.hint", {}, "الباب:"), to,
          h("button", { onclick: () => {
            const v = to.value.trim();
            if (!v) return toast("اكتب اسم الباب");
            if (v === x.cat) delete d.moved[x.title]; else d.moved[x.title] = v;
            again();
          } }, "انقل")));
    }), b.length >= 2 && !hits.length ? h("p.hint", {}, "لا رواية بهذا النص") : null);
  };
  search(S.cfgDoorQ ?? "");
  const byTitle = Object.fromEntries(all.map((x) => [x.title, x]));
  const moved = Object.entries(d.moved).map(([t, door]) => h("div.row", { style: "padding:.3rem 0" },
    h("span.grow", {}, (byTitle[t]?.text ?? t).slice(0, 70) + "…", h("span.hint", {}, ` · من «${byTitle[t]?.cat ?? "؟"}» إلى «${door}»`)),
    h("button", { onclick: () => { delete d.moved[t]; again(); } }, "أرجِعها")));

  return h("div.card", {}, h("h2", {}, "أبواب الروايات"),
    h("p.hint", {}, "زر «الأبواب» في صفحة الروايات يعرض الأبواب في هذه المجموعات وبهذا الترتيب. اختر لكل باب مجموعته، وغيّر أسماء المجموعات أو أضف مجموعة. نصوص الروايات لا تتغير."),
    h("div.row", {}, h("button", { onclick: () => { d.groups.push({ name: "", cats: [] }); again(); } }, "أضف مجموعة")),
    ...groups, others,
    h("h2", { style: "margin-top:1.2rem" }, "نقل رواية واحدة إلى باب آخر"),
    h("p.hint", {}, "ابحث عن الرواية بكلمة من نصها، ثم اختر باباً موجوداً أو اكتب اسم باب جديد. الباب الجديد يظهر تحت «أخرى» إلى أن تضعه في مجموعة."),
    names, h("input", { type: "search", value: S.cfgDoorQ ?? "", placeholder: "ابحث في نصوص الروايات", "aria-label": "ابحث في نصوص الروايات", oninput: (e) => search(e.target.value) }),
    found,
    moved.length ? h("p.hint", { style: "margin-top:.8rem" }, `روايات منقولة: ${num(moved.length)}`) : null, ...moved,
    h("div.row", { style: "margin-top:.8rem" }, state,
      c.doors ? h("button.bad", { onclick: () => saveConfig({ doors: null }, "العودة إلى ترتيب الأبواب الأصلي") }, "العودة إلى الأصل") : null,
      h("button.go", { disabled: !S.cfgDoorsDirty, onclick: () => {
        if (d.groups.some((g) => !g.name.trim())) return toast("لكل مجموعة اسم");
        saveConfig({ doors: { groups: d.groups.map((g) => ({ name: g.name.trim(), cats: g.cats })), moved: d.moved } }, "نشر أبواب الروايات");
      } }, "انشر الأبواب")));
}

// The reminders offered ready: [name of the notice, what a tap opens, minutes, weekdays (1 = Sunday, none = daily), skipped once read].
const REMINDERS = [
  ["دعاء اليوم", "today.dua", 480, [], true], ["زيارة اليوم", "today.ziyara", 540, [], true],
  ["أعمال اليوم والليلة", "amal", 960, [], false],
  ["دعاء كميل ليلة الجمعة", "دعاء كميل بن زياد", 0, [5], true, 5], ["دعاء الندبة صباح الجمعة", "دعاء الندبة", 420, [6], true],
  ["دعاء التوسل ليلة الأربعاء", "دعاء التوسل", 0, [3], true, 5], ["حديث الكساء ليلة الجمعة", "دعاء الكِساء", 0, [5], true, 5],
  ["دعاء العهد", "دعاء العهد", 330, [], true], ["دعاء الصباح", "دعاء الصباح", 360, [], true],
  ["زيارة عاشوراء", "زيارة عاشوراء", 1260, [], true], ["سورة يس", "سورة يس", 345, [], true],
  ["سورة الكهف يوم الجمعة", "سورة الكهف", 600, [6], true], ["سورة الواقعة", "سورة الواقعة", 1320, [], true],
  ["سورة الملك قبل النوم", "سورة الملك", 1350, [], true], ["رواية اليوم", "hadith", 720, [], true],
  ["راجع ما حفظت", "", 1230, [], false],
];
const WEEK = ["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"];
// [title, open, minutes, weekdays, unread-only, minutes after maghrib (then the night's du'a: its weekday is the eve's)]
function remindersCard(c) {
  const have = c.reminders ?? [], clock = (m) => String(Math.floor(m / 60)).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0");
  const rows = [];
  const row = (r, on, custom) => {
    const box = h("input", { type: "checkbox", checked: on });
    const title = h("input.grow", { value: r.title ?? "", placeholder: "نص الإشعار" });
    const body = h("input.grow", { value: r.body ?? "", placeholder: "سطر ثانٍ (اختياري)" });
    const open = h("input", { value: r.open ?? "", placeholder: "اسم النص الذي يفتحه", style: "width:12rem" });
    const time = h("input", { type: "time", dir: "ltr", value: clock(r.time ?? 480), style: "width:7rem" });
    const night = h("input", { type: "checkbox", checked: r.after != null });
    const mins = h("input", { type: "number", min: "0", max: "180", dir: "ltr", value: String(r.after ?? 5), style: "width:4.5rem" });
    const day = h("select", { style: "width:auto" }, ...["كل يوم", ...WEEK].map((t, i) => h("option", { value: String(i), selected: String((r.days ?? [])[0] ?? 0) === String(i) }, t)));
    // A night begins at the maghrib of the day before: its name is the next weekday's («ليلة الجمعة» is Thursday evening).
    const fit = () => {
      [...day.options].forEach((o, i) => { o.textContent = i === 0 ? "كل يوم" : night.checked ? "ليلة " + WEEK[i % 7] : WEEK[i - 1]; });
      time.style.display = night.checked ? "none" : ""; after.style.display = night.checked ? "" : "none";
    };
    const after = h("span", {}, "بعد أذان المغرب بـ ", mins, " دقيقة");
    night.onchange = fit; setTimeout(fit);
    const unread = h("input", { type: "checkbox", checked: !!r.unread });
    rows.push({ box, title, body, open, time, day, unread, night, mins });
    return h("div.row", { style: "padding:.45rem 0;border-top:1px solid var(--line);flex-wrap:wrap;gap:.4rem" }, box, title, h("label", {}, night, " ليلة"), day, time, after,
      h("label", {}, unread, " لا يُرسل إن قُرئ"), ...(custom ? [body, open] : []));
  };
  const same = (a, b) => (a.open ?? "") === b[1] && (b[1] !== "" || a.title === b[0]);
  const ready = REMINDERS.map((p) => {
    const cur = have.find((r) => same(r, p));
    return row(cur ?? { title: p[0], open: p[1], time: p[2], days: p[3], unread: p[4], after: p[5] }, !!cur, false);
  });
  const own = h("div", {}, ...have.filter((r) => !REMINDERS.some((p) => same(r, p))).map((r) => row(r, true, true)));
  return h("div.card", {}, h("h2", {}, "التذكيرات"),
    h("p.hint", {}, "المعلَّم عليه يصل إلى الناس على أجهزتهم. غيّر النص واليوم والوقت كما تشاء، ثم انشر. من أوقف «تذكيرات أخرى» في تطبيقه لا تصله."),
    ...ready, own,
    h("div.row", { style: "margin-top:.8rem" }, h("button", { onclick: () => own.append(row({}, true, true)) }, "تذكير جديد تكتبه"), h("span.grow"),
      h("button.go", { onclick: () => {
        const out = [];
        for (const r of rows) {
          if (!r.box.checked) continue;
          const t = r.title.value.trim(), [hh, mm] = r.time.value.split(":").map(Number), n = r.night.checked;
          if (!t || (!n && !(hh >= 0))) return toast("لكل تذكير معلَّم نص ووقت");
          const d = Number(r.day.value), x = { title: t };
          if (n) x.after = Math.min(180, Math.max(0, Math.round(Number(r.mins.value) || 0))); else x.time = hh * 60 + mm;
          if (r.body.value.trim()) x.body = r.body.value.trim();
          if (r.open.value.trim()) x.open = r.open.value.trim();
          if (d) x.days = [d];
          if (r.unread.checked) x.unread = true;
          out.push(x);
        }
        saveConfig({ reminders: out.length ? out : null }, "نشر التذكيرات");
      } }, "انشر التذكيرات")));
}

function drawConfig() {
  const c = S.config;
  if (S.cfgSections === undefined || S.cfgV !== c.v) {
    // What is being changed here stays until it is published or dropped, unless someone else publishes first.
    // What is being changed in a card and not yet published stays; the rest shows what was published.
    S.cfgV = c.v;
    if (!S.cfgDirty || S.cfgSections === undefined) S.cfgSections = c.sections ? structuredClone(c.sections) : null;
    if (!S.cfgOccDirty || S.cfgOcc === undefined) S.cfgOcc = c.occasions ? structuredClone(c.occasions) : null;
    if (!S.cfgDoorsDirty || S.cfgDoors === undefined) S.cfgDoors = null;
    S.cfgText = undefined; S.cfgUntil = undefined; S.cfgFrom = undefined; if (!S.cfgWordsDirty || !S.cfgWords) S.cfgWords = { ...(c.words ?? {}) };
    if (!S.cfgAmalDirty || !S.cfgAmal) S.cfgAmal = { off: [...(c.amal?.off ?? [])], set: structuredClone(c.amal?.set ?? []) };
    if (!S.cfgTodayDirty || !S.cfgToday) S.cfgToday = { hide: [...(c.today?.hide ?? [])], extra: structuredClone(c.today?.extra ?? []) };
  }
  if (S.cfgSections === null || S.cfgOcc === null || S.cfgDoors === null) {
    $("main").replaceChildren(h("p.wait", {}, "جارٍ التحميل…"));
    Promise.all([shippedSections(), shippedOccasions(), shippedDoors()]).then(([s, o, dr]) => {
      if (S.cfgDoors === null) S.cfgDoors = { groups: structuredClone(c.doors?.groups?.length ? c.doors.groups : dr.groups), moved: { ...(c.doors?.moved ?? {}) } };
      if (S.cfgSections === null) { S.cfgSections = structuredClone(s); S.cfgFromApp = true; }
      if (S.cfgOcc === null) S.cfgOcc = structuredClone(o);
      if (S.tab === "app") drawConfig(); })
      .catch((e) => { if (S.tab === "app") $("main").replaceChildren(h("p.empty.err", {}, explain(e))); });
    return;
  }
  const n = c.notice;
  // Kept while typing, since the page is drawn again when anything else arrives (a report, say).
  S.cfgText ??= n?.text ?? "";
  S.cfgUntil ??= n?.until ? localDay(n.until) : "";
  const text = h("textarea", { rows: 3, maxlength: 300, placeholder: "مثال: تقبّل الله أعمالكم في شهر رجب", value: S.cfgText, oninput: (e) => { S.cfgText = e.target.value; } });
  const until = h("input", { type: "date", value: S.cfgUntil, style: "width:auto", oninput: (e) => { S.cfgUntil = e.target.value; } });
  S.cfgFrom ??= n?.from ? localDay(n.from) : "";
  const from = h("input", { type: "date", value: S.cfgFrom, style: "width:auto", oninput: (e) => { S.cfgFrom = e.target.value; } });
  const notice = h("div.card", {}, h("h2", {}, "رسالة في أعلى الصفحة الرئيسية"),
    h("p.hint", {}, "تظهر فوق بطاقة «اليوم» لكل المستخدمين عند فتحهم التطبيق التالي، ويستطيع كل واحد إغلاقها. لا تحتاج تحديثاً جديداً للتطبيق."),
    text, h("div.row", { style: "margin-top:.6rem;flex-wrap:wrap" }, h("label.hint", {}, "تظهر من يوم: "), from, h("label.hint", {}, "تختفي بعد يوم: "), until, h("span.grow"),
      n ? h("button.bad", { onclick: () => saveConfig({ notice: null }, "حذف الرسالة") }, "احذف الرسالة") : null,
      h("button.go", { onclick: () => {
        const t = text.value.trim();
        if (!t) return toast("اكتب الرسالة أولاً");
        saveConfig({ notice: { text: t, until: until.value ? new Date(until.value + "T23:59:59").getTime() : null, from: from.value ? new Date(from.value + "T00:00:00").getTime() : null } }, n ? "تعديل الرسالة" : "نشر رسالة");
      } }, n ? "انشر التعديل" : "انشر الرسالة")));

  // The Hijri date: Umm al-Qura moved by whole days, set once the crescent is sighted.
  const hj = c.hijri ?? 0;
  const hdate = (by) => new Intl.DateTimeFormat("ar-u-ca-islamic-umalqura-nu-arab", { day: "numeric", month: "long" }).format(new Date(Date.now() + by * DAY));
  const hijri = h("div.card", {}, h("h2", {}, "التاريخ الهجري"),
    h("p.hint", {}, "التطبيقان يحسبان التاريخ بتقويم أم القرى. اضبطه هنا أول كل شهر حسب ثبوت الهلال، فيتعدّل عند كل المستخدمين (إلا من اختار تعديلاً بنفسه في الإعدادات). تُبنى عليه أعمال الأيام في بطاقة «اليوم»."),
    h("div.row", { style: "flex-wrap:wrap;gap:.4rem" }, ...[-2, -1, 0, 1, 2].map((by) =>
      h(by === hj ? "button.go" : "button", { onclick: () => by === hj || saveConfig({ hijri: by }, `تعديل التاريخ الهجري: ${hdate(by)}`) },
        `${by === 0 ? "كما في أم القرى" : by < 0 ? (by === -1 ? "يوم قبله" : "يومان قبله") : (by === 1 ? "يوم بعده" : "يومان بعده")} — اليوم ${hdate(by)}`))));

  const list = S.cfgSections;
  const move = (i, by) => { const [x] = list.splice(i, 1); list.splice(i + by, 0, x); S.cfgDirty = true; drawConfig(); };
  const rows = list.map((s, i) => h("div.row", { style: "padding:.45rem 0;border-top:1px solid var(--line)" },
    h("input.grow", { value: s.name, "aria-label": "اسم القسم", oninput: (e) => { s.name = e.target.value; S.cfgDirty = true; mark(); } }),
    h("label.hint", { style: "display:flex;gap:.3rem;align-items:center" },
      h("input", { type: "checkbox", checked: !s.hidden, style: "width:auto;margin:0", onchange: (e) => { if (e.target.checked) delete s.hidden; else s.hidden = true; S.cfgDirty = true; mark(); } }), "ظاهر"),
    h("button", { disabled: i === 0, "aria-label": "قدّم", onclick: () => move(i, -1) }, "▲"),
    h("button", { disabled: i === list.length - 1, "aria-label": "أخّر", onclick: () => move(i, 1) }, "▼"),
    // The sub-sections (the small chips under the section), in their order.
    s.subs.length > 1 || s.subs[0]?.name ? h("div", { style: "width:100%;padding-inline-start:1.2rem" }, ...s.subs.map((u, k) => h("div.row", { style: "padding:.15rem 0" },
      h("input.grow", { value: u.name ?? "", "aria-label": "اسم القسم الفرعي", oninput: (e) => { u.name = e.target.value; S.cfgDirty = true; mark(); } }),
      h("button", { disabled: k === 0, "aria-label": "قدّم القسم الفرعي", onclick: () => { s.subs.splice(k - 1, 0, ...s.subs.splice(k, 1)); S.cfgDirty = true; drawConfig(); } }, "▲"),
      h("button", { disabled: k === s.subs.length - 1, "aria-label": "أخّر القسم الفرعي", onclick: () => { s.subs.splice(k + 1, 0, ...s.subs.splice(k, 1)); S.cfgDirty = true; drawConfig(); } }, "▼")))) : null));
  const state = h("span.grow.hint");
  const mark = () => { state.textContent = S.cfgDirty ? "تغييرات لم تُنشر بعد" : (c.sections ? "المعروض هو ما نُشر" : "المعروض هو ترتيب التطبيق الأصلي"); };
  mark();
  const sections = h("div.card", {}, h("h2", {}, "الأقسام في الصفحة الرئيسية"),
    h("p.hint", {}, "رتّب الأقسام وسمّها وأخفِ ما تشاء، ورتّب الأقسام الفرعية تحت كل قسم وسمّها. يطبّقها التطبيقان عند فتحهما التالي."),
    ...rows,
    h("div.row", { style: "padding:.6rem 0;border-top:1px solid var(--line)" },
      h("span.grow", {}, "«نصوصي»", h("span.hint", {}, " · قسم يضيف فيه القارئ نصوصه ويسمّعها")),
      h("button", { onclick: () => saveConfig({ userTexts: c.userTexts === false }, c.userTexts === false ? "إظهار «نصوصي»" : "إخفاء «نصوصي»") }, c.userTexts === false ? "مخفي · أظهِره" : "ظاهر · أخفِه")),
    h("div.row", { style: "margin-top:.8rem" }, state,
      c.sections ? h("button.bad", { onclick: () => saveConfig({ sections: null }, "العودة إلى أقسام التطبيق الأصلية") }, "العودة إلى الأصل") : null,
      S.cfgDirty ? h("button", { onclick: () => { S.cfgSections = undefined; S.cfgDirty = false; drawConfig(); } }, "تراجع") : null,
      h("button.go", { disabled: !S.cfgDirty && !!c.sections, onclick: () => {
        if (list.some((s) => !s.name.trim())) return toast("لكل قسم اسم");
        saveConfig({ sections: list.map((s) => ({ ...s, name: s.name.trim() })) }, "نشر ترتيب الأقسام");
      } }, "انشر الأقسام")));
  // Whole features, on for everyone unless switched off here.
  const off = c.off ?? [];
  const features = h("div.card", {}, h("h2", {}, "مزايا التطبيق"),
    h("p.hint", {}, "أوقف ميزة فتختفي من التطبيقين عند فتحهما التالي، وأعدها متى شئت. لا يُحذف شيء من حفظ القارئ."),
    ...[["quiz", "اختبرني", "تبويب الاختبار"], ["hadith", "الروايات", "تبويب الروايات"], ["amal", "الأعمال", "أعمال اليوم والليلة في بطاقة «اليوم»"], ["occasions", "مظاهر المناسبات", "بطاقة المناسبة ونافذتها ومظهر يوم الحزن"], ["reports", "البلاغات والاقتراحات", "«تواصل معنا» و«إبلاغ عن الكلمة»"], ["accounts", "الحسابات", "تسجيل الدخول من الإعدادات؛ من سجّل يبقى حسابه"], ["contribute", "ساهم بتسجيلاتك", "خيار إرسال التسجيلات في الإعدادات؛ عند إيقافه لا يُرسَل شيء"]].map(([k, name, what]) => {
      // "k" is off in both apps, "k@ios" / "k@android" in one.
      const now = off.includes(k) ? "all" : off.includes(k + "@ios") ? "ios" : off.includes(k + "@android") ? "android" : "";
      const names = { "": "تعمل", all: "موقوفة في التطبيقين", ios: "موقوفة في الآيفون فقط", android: "موقوفة في أندرويد فقط" };
      const sel = h("select", { style: "width:auto", "aria-label": name, onchange: (e) => {
        const rest = off.filter((x) => x !== k && x !== k + "@ios" && x !== k + "@android"), v = e.target.value;
        saveConfig({ off: v === "" ? rest : [...rest, v === "all" ? k : k + "@" + v] }, `${name}: ${names[v]}`);
      } }, ...Object.entries(names).map(([v, t]) => h("option", { value: v, selected: v === now }, t)));
      return h("div.row", { style: "padding:.45rem 0;border-top:1px solid var(--line)" },
        h("span.grow", {}, name, h("span.hint", {}, " · " + what)), sel);
    }));

  // What a reader who has not chosen for himself gets.
  const df = c.defaults ?? {};
  const size = h("input", { type: "number", min: 20, max: 56, placeholder: "٢٧", value: df.fontSize ?? "", style: "width:5rem" });
  const pick = (v, opts) => h("select", { style: "width:auto" }, ...opts.map(([val, t]) => h("option", { value: val, selected: String(v ?? "") === val }, t)));
  const tash = pick(df.showTashkeel, [["", "كما في التطبيق"], ["true", "ظاهر"], ["false", "مخفي"]]);
  const look = pick(df.appearance, [["", "كما في التطبيق"], ["auto", "تلقائي"], ["light", "فاتح"], ["dark", "داكن"]]);
  const font = pick(df.textFont, [["", "كما في التطبيق"], ["amiri", "أميري"], ["scheherazade", "شهرزاد"]]);
  const yesNo = (v) => pick(v, [["", "كما في التطبيق"], ["true", "مفعّل"], ["false", "موقوف"]]);
  const join = yesNo(df.joinLines), strict = yesNo(df.strict), hints = yesNo(df.useHints);
  const dfRow = (name, el) => h("div.row", { style: "padding:.45rem 0;border-top:1px solid var(--line)" }, h("span.grow", {}, name), el);
  const defaults = h("div.card", {}, h("h2", {}, "الإعدادات الافتراضية"),
    h("p.hint", {}, "ما يجده من لم يغيّر الإعداد بنفسه. من اختار شيئاً في إعدادات تطبيقه يبقى اختياره."),
    dfRow("حجم الخط (٢٠ – ٥٦)", size), dfRow("التشكيل", tash), dfRow("المظهر", look), dfRow("خط الأدعية", font), dfRow("الأسطر متصلة كالكتاب", join), dfRow("الوضع الصارم", strict), dfRow("التلميحات", hints),
    h("div.row", { style: "margin-top:.8rem" }, h("span.grow"),
      h("button.go", { onclick: () => {
        const d = {}, n = Number(size.value);
        if (size.value !== "") { if (!(n >= 20 && n <= 56)) return toast("حجم الخط بين ٢٠ و٥٦"); d.fontSize = n; }
        if (tash.value) d.showTashkeel = tash.value === "true";
        if (look.value) d.appearance = look.value;
        if (font.value) d.textFont = font.value;
        for (const [k, el] of [["joinLines", join], ["strict", strict], ["useHints", hints]]) if (el.value) d[k] = el.value === "true";
        saveConfig({ defaults: Object.keys(d).length ? d : null }, "نشر الإعدادات الافتراضية");
      } }, "انشر الإعدادات الافتراضية")));
  // The oldest version still fit to use.
  const mn = c.min ?? {};
  const vIn = (v) => h("input", { value: v ?? "", placeholder: "مثال: 1.2", style: "width:7rem", dir: "ltr" });
  const uIn = (v) => h("input.grow", { value: v ?? "", placeholder: "https://…", dir: "ltr" });
  const mi = vIn(mn.ios), ma = vIn(mn.android), ui = uIn(mn.iosUrl), ua = uIn(mn.androidUrl);
  const minCard = h("div.card", {}, h("h2", {}, "أقل إصدار مقبول"),
    h("p.hint", {}, "من كان إصداره أقدم من هذا تظهر له في أعلى الصفحة الرئيسية بطاقة «حدّث التطبيق» لا تُغلق، ومعها زر يفتح الرابط إن كتبته. اتركه فارغاً فلا يظهر شيء."),
    dfRow("الآيفون: الإصدار", mi), h("div.row", {}, ui), dfRow("أندرويد: الإصدار", ma), h("div.row", {}, ua),
    h("div.row", { style: "margin-top:.8rem" }, h("span.grow"), h("button.go", { onclick: () => {
      const m = {};
      for (const [k, el] of [["ios", mi], ["android", ma]]) { const v = el.value.trim(); if (v) { if (!/^\d+(\.\d+)*$/.test(v)) return toast("الإصدار أرقام بينها نقاط، مثل 1.2"); m[k] = v; } }
      for (const [k, el] of [["iosUrl", ui], ["androidUrl", ua]]) { const v = el.value.trim(); if (v) { if (!v.startsWith("https://")) return toast("الرابط يبدأ بـ https://"); m[k] = v; } }
      saveConfig({ min: Object.keys(m).length ? m : null }, "نشر أقل إصدار مقبول");
    } }, "انشر")));

  // The day's narration: one a day in turn, unless one is pinned here.
  const hd = c.hadithDay;
  const hTitle = h("input.grow", { value: hd?.title ?? "", placeholder: "عنوان الرواية كما في الأرشيف" });
  hTitle.setAttribute("list", "hadith-titles"); // (read-only as a property)
  const hUntil = h("input", { type: "date", value: hd?.until ? localDay(hd.until) : "", style: "width:auto" });
  const hadithDay = h("div.card", {}, h("h2", {}, "رواية اليوم"),
    h("p.hint", {}, "تظهر في أعلى تبويب «الروايات». التطبيق يختار رواية كل يوم بالدور، وإن ثبّتَّ واحدة هنا ظهرت هي حتى اليوم الذي تحدده أو حتى تلغي التثبيت. اكتب العنوان كما هو تماماً، وإلا بقي الدور كما كان."),
    h("datalist", { id: "hadith-titles" }, ...(S.shippedDoors?.items ?? []).map((x) => h("option", { value: x.title }))),
    h("div.row", {}, hTitle), h("div.row", { style: "margin-top:.6rem" }, h("label.hint", {}, "حتى يوم: "), hUntil, h("span.grow"),
      hd ? h("button.bad", { onclick: () => saveConfig({ hadithDay: null }, "إلغاء تثبيت رواية اليوم") }, "ألغِ التثبيت") : null,
      h("button.go", { onclick: () => {
        const t = hTitle.value.trim();
        if (!t) return toast("اكتب عنوان الرواية");
        saveConfig({ hadithDay: { title: t, until: hUntil.value ? new Date(hUntil.value + "T23:59:59").getTime() : null } }, "تثبيت رواية اليوم: " + t);
      } }, "ثبّتها")));

  // The tour's captions.
  const tr = c.tour ?? {};
  const tIn = TOUR.map(([id, name, own]) => [id, name, h("textarea", { rows: 2, maxlength: 240, placeholder: own, value: tr[id] ?? "" })]);
  const tourCard = h("div.card", {}, h("h2", {}, "نصوص الجولة التعريفية"),
    h("p.hint", {}, "الجولة التي يراها القارئ أول مرة. اكتب نصاً بدل نص التطبيق لأي خطوة، واترك الخانة فارغة ليبقى النص الأصلي (المكتوب بالرمادي)."),
    ...tIn.map(([, name, el]) => h("div", { style: "padding:.45rem 0;border-top:1px solid var(--line)" }, h("div.hint", {}, name), el)),
    h("div.row", { style: "margin-top:.8rem" }, h("span.grow"), h("button.go", { onclick: () => {
      const t = {};
      for (const [id, , el] of tIn) if (el.value.trim()) t[id] = el.value.trim();
      saveConfig({ tour: Object.keys(t).length ? t : null }, "نشر نصوص الجولة");
    } }, "انشر نصوص الجولة")));

  // The apps' own wording, each with what to say in its place.
  const wq = h("input", { type: "search", placeholder: "ابحث عن عبارة في التطبيق", value: S.cfgWordQ ?? "", oninput: (e) => { S.cfgWordQ = e.target.value; fill(); } });
  const wList = h("div"), wState = h("span.grow.hint");
  const wMark = () => { const n = Object.keys(S.cfgWords).length; wState.textContent = (n ? `${num(n)} عبارة معدّلة` : "لا عبارة معدّلة") + (S.cfgWordsDirty ? " · تغييرات لم تُنشر بعد" : ""); };
  const fill = () => {
    const q = (S.cfgWordQ ?? "").trim(), all = S.words ?? [];
    // What is changed comes first, then what the search finds.
    const hit = all.filter(([w]) => (q ? w.includes(q) || (S.cfgWords[w] ?? "").includes(q) : w in S.cfgWords));
    wList.replaceChildren(...hit.slice(0, 60).map(([w]) => h("div", { style: "padding:.45rem 0;border-top:1px solid var(--line)" },
      h("div.hint", {}, w),
      h("input", { value: S.cfgWords[w] ?? "", placeholder: "كما في التطبيق", maxlength: 400, "aria-label": "بدل: " + w, oninput: (e) => {
        const v = e.target.value.trim();
        if (v && v !== w) S.cfgWords[w] = v; else delete S.cfgWords[w];
        S.cfgWordsDirty = true; wMark();
      } }))),
      hit.length > 60 ? h("p.hint", {}, `و${num(hit.length - 60)} غيرها؛ ضيّق البحث.`) : null,
      !hit.length ? h("p.hint", {}, !S.words ? "جارٍ التحميل…" : q ? "لا عبارة بهذا اللفظ." : "ابحث عن العبارة التي تريد تغييرها.") : null);
    wMark();
  };
  if (!S.words) fetch("words.json", { cache: "no-cache" }).then((r) => r.json()).then((a) => { S.words = a; fill(); }).catch(() => { S.words = []; fill(); });
  fill();
  const wordsCard = h("div.card", {}, h("h2", {}, "عبارات التطبيق"),
    h("p.hint", {}, "كل ما يكتبه التطبيق من أزرار وعناوين ورسائل. ابحث عن العبارة واكتب بدلها ما تريد، واترك الخانة فارغة لتعود كما كانت. نصوص الأدعية والزيارات ليست هنا ولا تتغير من هنا."),
    wq, wList,
    h("div.row", { style: "margin-top:.8rem" }, wState,
      h("button.go", { onclick: () => saveConfig({ words: Object.keys(S.cfgWords).length ? S.cfgWords : null }, "نشر عبارات التطبيق") }, "انشر العبارات")));

  // The a'mal of one day at a time: the app's own (hidden or rewritten) and what was added.
  S.amalM ??= 1; S.amalN ??= 1;
  const am = S.cfgAmal, aid = (x) => `${x.m}|${x.n}|${x.k}|${x.title}`;
  const KINDS = [["night", "ليلة"], ["day", "يوم"], ["month", "طوال الشهر"], ["sahar", "كل سَحَر"]];
  const aList = h("div"), aState = h("span.grow.hint");
  const aMark = () => { aState.textContent = `مخفي: ${num(am.off.length)} · مضاف أو معدّل: ${num(am.set.length)}` + (S.cfgAmalDirty ? " · تغييرات لم تُنشر بعد" : ""); };
  const aTouch = () => { S.cfgAmalDirty = true; aMark(); };
  const aFill = () => {
    const here = (x) => x.m === S.amalM && x.n === S.amalN;
    const own = (S.amal ?? []).filter(here), mine = am.set.filter(here);
    aList.replaceChildren(
      ...own.map((x) => { const off = am.off.includes(aid(x)); return h("div.row", { style: "padding:.4rem 0;border-top:1px solid var(--line);flex-wrap:wrap" },
        h("span.grow", { style: off ? "text-decoration:line-through;opacity:.6" : "" }, x.title, h("span.hint", {}, " · " + (KINDS.find(([k]) => k === x.k)?.[1] ?? x.k))),
        h("button", { onclick: () => { if (off) am.off = am.off.filter((i) => i !== aid(x)); else am.off.push(aid(x)); aTouch(); aFill(); } }, off ? "أظهِره" : "أخفِه"),
        off ? null : h("button", { onclick: () => { am.off.push(aid(x)); am.set.push(structuredClone(x)); aTouch(); aFill(); } }, "عدّله")); }),
      ...mine.map((x) => h("div", { style: "padding:.5rem 0;border-top:1px solid var(--line)" },
        h("div.row", { style: "flex-wrap:wrap;gap:.4rem" },
          h("select", { style: "width:auto", "aria-label": "وقته", onchange: (e) => { x.k = e.target.value; aTouch(); } }, ...KINDS.map(([k, n]) => h("option", { value: k, selected: x.k === k }, n))),
          h("span.grow"), h("button.bad", { onclick: () => { am.set.splice(am.set.indexOf(x), 1); aTouch(); aFill(); } }, "حذف")),
        h("input", { value: x.title, maxlength: 200, placeholder: "عنوان العمل", style: "margin-top:.4rem", "aria-label": "عنوان العمل", oninput: (e) => { x.title = e.target.value; aTouch(); } }),
        h("textarea", { rows: 4, placeholder: "نصه أو شرحه، كل فقرة في سطر (اختياري)", style: "margin-top:.4rem", "aria-label": "نص العمل", value: (x.lines ?? []).join("\n"), oninput: (e) => { const l = e.target.value.split("\n").map((t) => t.trim()).filter(Boolean); if (l.length) x.lines = l; else delete x.lines; aTouch(); } }))),
      !own.length && !mine.length ? h("p.hint", {}, S.amal ? "لا أعمال في هذا اليوم." : "جارٍ التحميل…") : null);
    aMark();
  };
  if (!S.amal) fetch("../ios/Tasmee3/amal.json", { cache: "no-cache" }).then((r) => r.json()).then((a) => { S.amal = a.items; aFill(); }).catch(() => { S.amal = []; aFill(); });
  aFill();
  const amalCard = h("div.card", {}, h("h2", {}, "أعمال الأيام والليالي"),
    h("p.hint", {}, "اختر الشهر واليوم فتظهر أعماله. أخفِ عملاً، أو عدّله (يُخفى الأصل ويظهر ما تكتبه مكانه)، أو أضف عملاً جديداً. اليوم «٠» لما يُعمل طوال الشهر."),
    h("div.row", { style: "flex-wrap:wrap;gap:.4rem" },
      h("select", { style: "width:auto", "aria-label": "الشهر", onchange: (e) => { S.amalM = +e.target.value; aFill(); } }, ...HMONTHS.map((n, k) => h("option", { value: k + 1, selected: S.amalM === k + 1 }, n))),
      h("input", { type: "number", min: 0, max: 30, value: S.amalN, style: "width:4.5rem", "aria-label": "اليوم", oninput: (e) => { S.amalN = +e.target.value; aFill(); } }),
      h("span.grow"), h("button", { onclick: () => { am.set.push({ m: S.amalM, n: S.amalN, k: S.amalN === 0 ? "month" : "day", title: "" }); aTouch(); aFill(); } }, "أضف عملاً")),
    aList,
    h("div.row", { style: "margin-top:.8rem" }, aState,
      c.amal ? h("button.bad", { onclick: () => saveConfig({ amal: null }, "العودة إلى أعمال التطبيق الأصلية") }, "العودة إلى الأصل") : null,
      h("button.go", { onclick: () => {
        if (am.set.some((x) => !x.title.trim())) return toast("لكل عمل عنوان");
        if (am.set.some((x) => !(Number.isInteger(x.n) && x.n >= 0 && x.n <= 30))) return toast("اليوم رقم صحيح بين ٠ و٣٠");
        const set = am.set.map((x) => ({ ...x, title: x.title.trim() }));
        saveConfig({ amal: am.off.length || set.length ? { off: am.off, set } : null }, "نشر الأعمال");
      } }, "انشر الأعمال")));

  // The «اليوم» card: its own rows on or off, and rows more on a weekday or a Hijri date.
  const td = S.cfgToday, WEEK = ["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"];
  const tRows = td.extra.map((r, i) => h("div", { style: "padding:.5rem 0;border-top:1px solid var(--line)" },
    h("div.row", { style: "flex-wrap:wrap;gap:.4rem" },
      h("select", { style: "width:auto", "aria-label": "يوم الأسبوع", onchange: (e) => { if (e.target.value) r.weekday = +e.target.value; else delete r.weekday; } },
        h("option", { value: "", selected: !r.weekday }, "كل أيام الأسبوع"), ...WEEK.map((n, k) => h("option", { value: k + 1, selected: r.weekday === k + 1 }, n))),
      h("select", { style: "width:auto", "aria-label": "الشهر الهجري", onchange: (e) => { if (e.target.value) r.m = +e.target.value; else delete r.m; } },
        h("option", { value: "", selected: !r.m }, "كل الشهور"), ...HMONTHS.map((n, k) => h("option", { value: k + 1, selected: r.m === k + 1 }, n))),
      h("input", { type: "number", min: 1, max: 30, value: r.d ?? "", placeholder: "اليوم", style: "width:4.5rem", "aria-label": "اليوم من الشهر", oninput: (e) => { if (e.target.value) r.d = +e.target.value; else delete r.d; } }),
      h("span.grow"), h("button.bad", { onclick: () => { td.extra.splice(i, 1); S.cfgTodayDirty = true; drawConfig(); } }, "حذف")),
    h("input", { value: r.label, maxlength: 60, placeholder: "ما يُكتب فوقه، مثل: زيارة الليلة", style: "margin-top:.4rem", "aria-label": "العنوان الصغير", oninput: (e) => { r.label = e.target.value; } }),
    h("input", { value: r.title, maxlength: 200, placeholder: "عنوان النص كما في قائمة النصوص تماماً", style: "margin-top:.4rem", "aria-label": "عنوان النص", oninput: (e) => { r.title = e.target.value; } })));
  const todayCard = h("div.card", {}, h("h2", {}, "بطاقة «اليوم»"),
    h("p.hint", {}, "أظهِر أو أخفِ صفوف البطاقة الأصلية، وأضف صفوفاً تظهر في يوم من الأسبوع أو في تاريخ هجري (مثل زيارة مخصوصة في ليلة النصف من شعبان). الصف يفتح النص الذي تكتب عنوانه."),
    ...[["dua", "دعاء اليوم"], ["night", "دعاء الليلة"], ["ziyara", "زيارة اليوم"]].map(([k, n]) => h("label.row", { style: "padding:.3rem 0" },
      h("input", { type: "checkbox", style: "width:auto;margin:0", checked: !td.hide.includes(k), onchange: (e) => { td.hide = e.target.checked ? td.hide.filter((x) => x !== k) : [...td.hide, k]; } }), h("span.grow", {}, n))),
    h("div.row", {}, h("button", { onclick: () => { td.extra.push({ label: "", title: "" }); S.cfgTodayDirty = true; drawConfig(); } }, "أضف صفاً")),
    ...tRows,
    h("div.row", { style: "margin-top:.8rem" }, h("span.grow"), h("button.go", { onclick: () => {
      if (td.extra.some((r) => !r.label.trim() || !r.title.trim())) return toast("لكل صف عنوان صغير وعنوان نص");
      if (td.extra.some((r) => r.d !== undefined && !(Number.isInteger(r.d) && r.d >= 1 && r.d <= 30))) return toast("اليوم رقم صحيح بين ١ و٣٠");
      const extra = td.extra.map((r) => ({ ...r, label: r.label.trim(), title: r.title.trim() }));
      saveConfig({ today: td.hide.length || extra.length ? { hide: td.hide, extra } : null }, "نشر بطاقة «اليوم»");
    } }, "انشر بطاقة «اليوم»")));

  // The theme's main colours; the app's own are the starting values.
  const cl = c.colors ?? {};
  const cIn = COLORS.map(([k, name, light, dark]) => [k, name, light, dark,
    h("input", { type: "color", value: cl[k]?.light ?? light, "aria-label": name + " في الفاتح" }), h("input", { type: "color", value: cl[k]?.dark ?? dark, "aria-label": name + " في الداكن" })]);
  const colorsCard = h("div.card", {}, h("h2", {}, "ألوان التطبيق"),
    h("p.hint", {}, "الألوان الرئيسية في المظهرين الفاتح والداكن. تتغير عند القارئ في التشغيل التالي للتطبيق بعد وصول الإعدادات. انتبه لوضوح الكتابة فوق الخلفية."),
    h("div.row", { style: "padding:.2rem 0" }, h("span.grow"), h("span.hint", { style: "width:3.5rem;text-align:center" }, "فاتح"), h("span.hint", { style: "width:3.5rem;text-align:center" }, "داكن")),
    ...cIn.map(([, name, , , l, d]) => h("div.row", { style: "padding:.3rem 0;border-top:1px solid var(--line)" }, h("span.grow", {}, name), l, d)),
    h("div.row", { style: "margin-top:.8rem" }, h("span.grow"),
      c.colors ? h("button.bad", { onclick: () => saveConfig({ colors: null }, "العودة إلى ألوان التطبيق الأصلية") }, "العودة إلى الأصل") : null,
      h("button.go", { onclick: () => {
        const out = {};
        for (const [k, , light, dark, l, d] of cIn) {
          const e = {};
          if (l.value.toLowerCase() !== light.toLowerCase()) e.light = l.value.toUpperCase();
          if (d.value.toLowerCase() !== dark.toLowerCase()) e.dark = d.value.toUpperCase();
          if (Object.keys(e).length) out[k] = e;
        }
        saveConfig({ colors: Object.keys(out).length ? out : null }, "نشر ألوان التطبيق");
      } }, "انشر الألوان")));

  // A time for the next thing published from this page, and what waits for its time.
  const whenIn = h("input", { type: "datetime-local", value: S.cfgWhen ?? "", style: "width:auto", oninput: (e) => { S.cfgWhen = e.target.value; } });
  const laterCard = h("div.card", {}, h("h2", {}, "النشر المجدول"),
    h("p.hint", {}, "حدّد موعداً هنا، ثم انشر أي شيء من هذه الصفحة (رسالة، مفتاح، عبارات…): يُحفظ ولا يبدأ في التطبيقين إلا في موعده. الموعد يُستعمل مرة واحدة ثم يُمسح. تنبيه: التغيير المجدول يحمل قسمه كاملاً كما كان لحظة الجدولة (كل العبارات، أو كل المفاتيح)، فما تنشره في القسم نفسه قبل الموعد يُستبدل عند حلوله."),
    h("div.row", {}, h("label.hint", {}, "موعد النشر التالي: "), whenIn, h("button", { onclick: () => { S.cfgWhen = ""; whenIn.value = ""; } }, "امسح الموعد")),
    ...(c.later ?? []).map((e) => h("div.row", { style: "padding:.45rem 0;border-top:1px solid var(--line)" },
      h("span.grow", {}, e.what ?? "تغيير", h("span.hint", {}, " · " + when(e.from))),
      h("button.bad", { onclick: () => saveLater(e, "إلغاء تغيير مجدول: " + (e.what ?? "")) }, "ألغِه"))),
    !(c.later ?? []).length ? h("p.hint", {}, "لا شيء ينتظر موعده.") : null);

  // The home screen as these settings make it, now or at a chosen time.
  const pv = h("div.phone"), pvWhen = h("input", { type: "datetime-local", style: "width:auto", oninput: () => drawPhone() });
  const drawPhone = () => {
    const at = pvWhen.value ? new Date(pvWhen.value).getTime() : Date.now(), v = settled(c, at), w = (t) => v.words?.[t] ?? t;
    const off = (k) => (v.off ?? []).includes(k), nt = v.notice;
    const showNotice = nt?.text && (!nt.until || at <= nt.until) && (!nt.from || at >= nt.from);
    const secs = (v.sections ?? S.cfgSections ?? []).filter((x) => !x.hidden).map((x) => x.name);
    const tabs = [["النصوص", true], ["القرآن الكريم", true], ["الروايات", !off("hadith")], ["اختبرني", !off("quiz")], ["الإعدادات", true]].filter(([, on]) => on).map(([t]) => w(t));
    pv.replaceChildren(
      h("div.ph-title", {}, w("تسميع")),
      h("div.ph-search", {}, w("ابحث عن دعاء أو زيارة")),
      h("div.ph-chips", {}, ...[w("الكل"), "★ " + w("المفضلة"), ...(v.userTexts === false ? [] : [w("نصوصي")]), ...secs].map((t) => h("span", {}, t))),
      v.min?.ios || v.min?.android ? h("div.ph-card.teal", {}, w("يتوفر إصدار أحدث من التطبيق. حدّثه لتصلك الإصلاحات والمزايا الجديدة."), h("div.hint", {}, `لمن إصداره أقدم من ${[v.min.ios && "الآيفون " + v.min.ios, v.min.android && "أندرويد " + v.min.android].filter(Boolean).join("، ")}`)) : null,
      showNotice ? h("div.ph-card.teal", {}, "📣 " + nt.text) : null,
      h("div.ph-card", {}, h("b", {}, w("اليوم")), h("div", {}, w("دعاء اليوم")), h("div", {}, w("زيارة اليوم")), off("amal") ? null : h("div", {}, w("أعمال اليوم والليلة"))),
      h("div.ph-tabs", {}, ...tabs.map((t) => h("span", {}, t))));
  };
  drawPhone();
  const preview = h("div.card", {}, h("h2", {}, "معاينة الصفحة الرئيسية"),
    h("p.hint", {}, "شكل تقريبي للصفحة الرئيسية بحسب ما نُشر: الأقسام والرسالة والمزايا والعبارات. اختر وقتاً لترى أثر ما جدولتَه. ما لم تنشره بعد لا يظهر هنا."),
    h("div.row", {}, h("label.hint", {}, "كما ستكون في: "), pvWhen), pv);

  // Each card folds under its title, so the page is a short list; what is open stays open when the page is drawn again.
  S.cfgOpen ??= {};
  const cards = [preview, laterCard, notice, hijri, features, remindersCard(c), defaults, minCard, hadithDay, tourCard, wordsCard, colorsCard, todayCard, amalCard, sections, occasionsCard(c), doorsCard(c)];
  for (const card of cards) {
    const t = card.querySelector("h2"), k = t.textContent;
    card.classList.add("fold"); card.classList.toggle("shut", !S.cfgOpen[k]);
    t.tabIndex = 0; t.setAttribute("role", "button"); t.setAttribute("aria-expanded", String(!!S.cfgOpen[k]));
    t.onclick = () => { S.cfgOpen[k] = !S.cfgOpen[k]; card.classList.toggle("shut", !S.cfgOpen[k]); t.setAttribute("aria-expanded", String(!!S.cfgOpen[k])); };
    t.onkeydown = (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); t.onclick(); } };
  }
  $("main").replaceChildren(h("p.hint", {}, c.v ? `الإصدار ${num(c.v)}${c.at ? " · " + when(c.at) : ""}` : "لم يُنشر شيء من هنا بعد."), ...cards);
}

// The theme colours the panel may change: [name in the apps, label, light, dark] (ios/Tasmee3/Theme.swift).
const COLORS = [["bg", "الخلفية", "#F6F1E6", "#0E1416"], ["card", "البطاقات", "#FFFCF5", "#151D20"], ["ink", "الكتابة", "#1F2A28", "#EDE9E0"],
  ["teal", "اللون الأخضر الرئيسي", "#1A745E", "#5FC2A6"], ["tealBg", "خلفية خضراء فاتحة", "#D8ECE4", "#14302A"], ["gold", "الذهبي", "#8E6610", "#E9C46A"], ["tealCard", "بطاقة «أكمل من حيث توقّفت»", "#1F5A4B", "#16352F"]];

// The tour's steps and the app's own captions (ios/Tasmee3/Tour.swift), shown as the placeholder.
const TOUR = [["chips", "الصفحة الرئيسية: الأقسام", "هذه أقسام النصوص: الأدعية والزيارات والمناجاة وغيرها. و«المفضلة» تجمع ما علّمته بالنجمة."], ["today", "الصفحة الرئيسية: بطاقة «اليوم»", "بطاقة «اليوم»: دعاء اليوم وزيارته، وأعمال هذا اليوم من الشهر الهجري."], ["row", "الصفحة الرئيسية: صف النص", "اضغط أي نص لتفتحه وتسمّعه من حفظك. وفي القائمة نجمة بجانب كل نص تضيفه إلى المفضلة، ومعها نسبة ما أتممته."], ["tab.quran", "الشريط: القرآن الكريم", "القرآن الكريم: سمّع السور أو الأجزاء."], ["tab.hadith", "الشريط: الروايات", "الروايات: احفظ روايات أهل البيت عليهم السلام وراجعها."], ["tab.quiz", "الشريط: اختبرني", "اختبرني: أسئلة من مواضع متفرقة مما تحفظ."], ["tab.settings", "الشريط: الإعدادات", "الإعدادات: حجم الخط والمظهر والإشعارات. ومنها تعيد هذه الجولة متى شئت."], ["mic", "القراءة: الميكروفون", "اضغط الميكروفون واقرأ من حفظك، فتظهر كل كلمة تنطقها صحيحة."], ["chip.peek", "القراءة: عرض النص", "هذا الزر يعرض النص كاملاً لتقرأه أو تراجعه قبل التسميع، ثم يخفيه."], ["chip.hint", "القراءة: تلميح", "«تلميح» يُظهر أول حرف من الكلمة التالية إذا نسيتها."], ["chip.range", "القراءة: النطاق", "«النطاق» لتسميع مقاطع محددة فقط، أو للبدء من موضع تختاره."], ["reveal", "القراءة: اكشف الكلمة", "«اكشف الكلمة» تُظهر الكلمة التالية إذا توقفت عندها."]];

/** [cfg] with every scheduled change (`later: [{from, set, what}]`) that is due at [at] laid over it, as the apps do. */
function settled(cfg, at = Date.now()) {
  const out = { ...cfg }, later = [...(cfg.later ?? [])].sort((a, b) => a.from - b.from);
  for (const e of later) if (e.from <= at) for (const [k, v] of Object.entries(e.set ?? {})) { if (v === null) delete out[k]; else out[k] = v; }
  out.later = later.filter((e) => e.from > at);
  if (!out.later.length) delete out.later;
  return out;
}

/** Publishes a change to published/config, now or at the time set in «النشر المجدول»; the log says what. */
async function saveConfig(change, what) {
  try {
    await F.runTransaction(db, async (t) => {
      const ref = F.doc(db, "published", "config"), cur = await t.get(ref);
      // What was scheduled and is now due becomes part of the config itself.
      const now = settled(cur.exists() ? JSON.parse(cur.data().json) : { v: 0, notice: null, sections: null });
      const at = S.cfgWhen ? new Date(S.cfgWhen).getTime() : 0;
      const next = at > Date.now()
        ? { ...now, later: [...(now.later ?? []), { from: at, set: change, what }], v: now.v + 1, at: Date.now() }
        : { ...now, ...change, v: now.v + 1, at: Date.now() };
      if (at > Date.now()) what = `${what} (مجدول: ${when(at)})`;
      t.set(ref, { json: JSON.stringify(next) });
      note(t, { what: "config", title: what, v: next.v, json: { fields: [[what, "", JSON.stringify(change).slice(0, 4000)]] } });
    });
    // Only the card that was published is done with; what is being changed in the others stays.
    for (const [k, flag] of [["sections", "cfgDirty"], ["occasions", "cfgOccDirty"], ["doors", "cfgDoorsDirty"], ["words", "cfgWordsDirty"], ["amal", "cfgAmalDirty"], ["today", "cfgTodayDirty"]]) if (k in change) S[flag] = false;
    if ("sections" in change) S.cfgSections = undefined;
    toast(S.cfgWhen && new Date(S.cfgWhen).getTime() > Date.now() ? "حُفظ، ويبدأ في موعده" : "نُشر، ويظهر في التطبيقين عند فتحهما التالي");
    S.cfgWhen = "";
  } catch (e) { toast(explain(e)); }
}

/** Replaces what is scheduled (after one is cancelled). */
async function saveLater(gone, what) {
  try {
    await F.runTransaction(db, async (t) => {
      // What is already due stays in force: it is folded in before the one entry is taken out.
      const ref = F.doc(db, "published", "config"), now = settled(JSON.parse((await t.get(ref)).data().json));
      const later = (now.later ?? []).filter((e) => !(e.from === gone.from && e.what === gone.what));
      const next = { ...now, later, v: now.v + 1, at: Date.now() };
      if (!later.length) delete next.later;
      t.set(ref, { json: JSON.stringify(next) });
      note(t, { what: "config", title: what, v: next.v, json: { fields: [[what, "", ""]] } });
    });
    toast("أُلغي");
  } catch (e) { toast(explain(e)); }
}

// ---------- accounts

const DAY = 86400000, MOST = 2000;
const GROUPS = {
  all: ["كل الحسابات", "المسجّلون في التطبيقين", () => true],
  active: ["النشطة", "استخدمت التطبيق خلال آخر ٧ أيام", (a) => Date.now() - a.seen <= 7 * DAY],
  live: ["الفعّالة", "استخدمته خلال آخر ٣٠ يوماً", (a) => Date.now() - a.seen <= 30 * DAY],
  idle: ["غير الفعّالة", "لم تستخدمه منذ أكثر من ٣٠ يوماً", (a) => Date.now() - a.seen > 30 * DAY],
};
const BY = { "google.com": "Google", password: "البريد وكلمة المرور" };
const day = (ms) => new Date(ms).toLocaleDateString("ar-KW", { dateStyle: "medium" });

/** Read only once this tab is opened. */
function drawAccounts() {
  const main = $("main");
  if (!S.accounts) {
    main.replaceChildren(h("p.wait", {}, "جارٍ التحميل…"));
    if (S.accounts === null) {
      S.accounts = undefined;
      stops.push(F.onSnapshot(F.collection(db, "helpers"),
        (s) => { S.helpers = s.docs.map((d) => d.id); S.helperCan = Object.fromEntries(s.docs.map((d) => [d.id, d.data().can ?? null])); if (S.tab === "accounts" && S.accounts) drawAccounts(); }, (e) => toast(explain(e))));
      stops.push(F.onSnapshot(F.query(F.collection(db, "accounts"), F.orderBy("seen", "desc"), F.limit(MOST)),
        (s) => { S.accounts = s.docs.map((d) => ({ ...d.data(), id: d.id })); if (S.tab === "accounts") drawAccounts(); },
        (e) => { S.accounts = null; if (S.tab === "accounts") main.replaceChildren(h("p.empty.err", {}, explain(e))); }));
    }
    return;
  }
  if (!$("people")) main.replaceChildren(h("div.tiles", { id: "tiles" }), helpersCard(),
    h("input", { type: "search", placeholder: "ابحث بالبريد الإلكتروني", "aria-label": "بحث", value: S.whoQuery, oninput: (e) => { S.whoQuery = e.target.value; drawAccounts(); } }),
    h("div", { id: "people" }), h("p.hint", {}, "يظهر هنا من سجّل الدخول من الإصدار الأخير للتطبيق. من يستخدم التطبيق من دون حساب لا يُحسب."));
  $("helpers").replaceChildren(...(S.helpers.length ? S.helpers.map((e) => h("div.row.helper", { style: "flex-wrap:wrap" }, h("bdi.grow", {}, e),
    ...PARTS.map(([k, name]) => h("label.hint", { style: "display:flex;gap:.3rem;align-items:center" },
      h("input", { type: "checkbox", style: "width:auto;margin:0", checked: !S.helperCan?.[e] || S.helperCan[e].includes(k), onchange: async (ev) => {
        const now = S.helperCan?.[e] ?? PARTS.map(([p]) => p);
        const next = ev.target.checked ? [...new Set([...now, k])] : now.filter((p) => p !== k);
        try { await F.updateDoc(F.doc(db, "helpers", e), { can: next }); toast("حُفظت صلاحيات المساعد"); }
        catch (err) { ev.target.checked = !ev.target.checked; toast(explain(err)); }
      } }), name)),
    h("button.bad", { onclick: () => dismiss(e) }, "سحب الصلاحية")))
    : [h("p.hint", {}, "لم تُضف أحداً بعد.")]));
  const held = document.activeElement?.dataset?.who;
  $("tiles").replaceChildren(...Object.entries(GROUPS).map(([k, [label, about, has]]) => {
    const n = S.accounts.filter(has).length;
    const b = h("button.tile", { "aria-pressed": String(S.who === k), onclick: () => { S.who = k; drawAccounts(); } },
      h("span", {}, label), h("strong", {}, (S.accounts.length === MOST && n === MOST ? "+" : "") + num(n)), h("small", {}, about));
    b.dataset.who = k;
    return b;
  }));
  if (held) document.querySelector(`[data-who=${held}]`)?.focus();
  const q = S.whoQuery.trim().toLowerCase();
  const shown = S.accounts.filter(GROUPS[S.who][2]).filter((a) => !q || a.email.toLowerCase().includes(q));
  $("people").replaceChildren(shown.length ? h("div.scroll", {}, h("table", {},
    h("thead", {}, h("tr", {}, ["البريد الإلكتروني", "الحالة", "آخر استخدام", "تاريخ التسجيل", "طريقة الدخول", "الجهاز", "لوحة التحكم"].map((t) => h("th", { scope: "col" }, t)))),
    h("tbody", {}, shown.map((a) => h("tr", {}, h("td", {}, h("bdi", {}, a.email)),
      h("td", {}, GROUPS.active[2](a) ? h("span.tag.green", {}, "نشط") : GROUPS.live[2](a) ? h("span.tag", {}, "فعّال") : h("span.tag.grey", {}, "غير فعّال")),
      h("td", {}, when(a.seen)), h("td", {}, day(a.created)), h("td", {}, a.by.split(" ").map((b) => BY[b] ?? b).join("، ")), h("td", {}, a.app === "iOS" ? "آيفون" : "أندرويد"),
      h("td", {}, a.id === S.user.uid ? "المدير" : S.helpers.includes(a.email) ? h("span.tag.green", {}, "مساعد") : h("button.bare", { onclick: () => invite(a.email) }, "إعطاء الصلاحية"))))))) :
    h("p.empty", {}, S.accounts.length ? "لا توجد نتائج" : "لا توجد حسابات بعد."));
}

// ---------- helpers

function helpersCard() {
  const input = h("input", { type: "email", dir: "ltr", placeholder: "name@gmail.com", "aria-label": "بريد المساعد", autocomplete: "off" });
  return h("form.card", { onsubmit: async (e) => { e.preventDefault(); if (await invite(input.value)) input.value = ""; }, noValidate: true },
    h("h2", {}, "المساعدون في لوحة التحكم"), h("div", { id: "helpers" }),
    h("div.row", { style: "margin-top:.8rem" }, h("div.grow", {}, input), h("button.main", { type: "submit" }, "إضافة مساعد")),
    h("p.hint", {}, "اختر لكل مساعد ما يدخله من اللوحة: النصوص، البلاغات، أرشيف الروايات، إعدادات التطبيق. لا يرى أحد منهم الحسابات، ولا يضيف مساعدين."));
}

async function invite(typed) {
  const email = typed.trim().toLowerCase();
  if (!/^[^\s@/]+@[^\s@/]+\.[^\s@/]+$/.test(email)) { toast("تأكد من كتابة البريد الإلكتروني."); return false; }
  if (email === S.user.email) { toast("هذا بريدك، وأنت مدير اللوحة."); return false; }
  if (S.helpers.includes(email)) { toast("هذا البريد مضاف من قبل."); return true; }
  const ok = await ask("إعطاء صلاحية لوحة التحكم؟", [h("p", {}, h("bdi", {}, email)), h("p", {}, "سيتمكّن من تعديل النصوص وحذفها ونشرها لكل المستخدمين، ومن معالجة البلاغات.")],
    [["إعطاء الصلاحية", true, "go"], ["إلغاء", null]]);
  if (!ok) return false;
  try { await F.setDoc(F.doc(db, "helpers", email), { at: Date.now() }); } catch (e) { toast(explain(e)); return false; }
  const link = location.origin + location.pathname;
  if (await ask("أُضيف المساعد", [h("p", {}, "أرسل إليه رابط اللوحة، ويدخل بزر Google مستخدماً هذا البريد نفسه."), h("p", { dir: "ltr" }, link)], [["نسخ الرابط", true, "main"], ["إغلاق", null]]))
    navigator.clipboard.writeText(link).then(() => toast("نُسخ الرابط"), () => toast("تعذّر النسخ. انسخ الرابط من شريط العنوان."));
  return true;
}

async function dismiss(email) {
  if (!(await ask("سحب الصلاحية؟", h("p", {}, "لن يتمكّن ", h("bdi", {}, email), " من استخدام لوحة التحكم. ما عدّله من قبل يبقى كما هو."), [["سحب الصلاحية", true, "bad"], ["إلغاء", null]]))) return;
  try { await F.deleteDoc(F.doc(db, "helpers", email)); toast("سُحبت الصلاحية"); } catch (e) { toast(explain(e)); }
}

// ---------- the log

/** Records a change along with it: both are saved, or neither. [w] is a batch or a transaction. */
function note(w, entry) {
  const e = { ...entry, at: F.serverTimestamp(), by: S.user.email, name: S.user.displayName ?? "" };
  if (e.json) e.json = JSON.stringify(e.json);
  w.set(F.doc(F.collection(db, "log")), e);
}

/** What a save changed: whole fields, and the segments taken out and put in (as many as fit). */
function changes(a, b) {
  const fields = [];
  if (a.title !== b.title) fields.push(["العنوان", a.title, b.title]);
  if (a.cat !== b.cat) fields.push(["التصنيف", a.cat, b.cat]);
  if (a.hidden !== b.hidden) fields.push(["الظهور في التطبيق", a.hidden ? "مخفي" : "ظاهر", b.hidden ? "مخفي" : "ظاهر"]);
  if (!a.text) return { fields, count: b.text.split("\n").length };
  const all = a.text === b.text ? [] : diff(a.text.split("\n"), b.text.split("\n")), lines = [];
  let size = 0;
  // Firestore rejects an array inside an array, and more than 1 MB: hence the JSON and the limit.
  for (const l of all) { size += l[1].length; if (size > 100000) break; lines.push(l); }
  return { fields, lines, more: all.length - lines.length };
}

const DID = {
  new: ["أضاف", "green"], edit: ["عدّل", ""], delete: ["حذف", "red"], restore: ["استعاد", "green"], up: ["قدّم", "grey"], down: ["أخّر", "grey"],
  report: ["عالج بلاغاً", "grey"], reopen: ["أعاد فتح بلاغ", "grey"],
  category: ["غيّر اسم تصنيف إلى", ""], import: ["استورد نصوص التطبيق", "grey"], publish: ["نشر للمستخدمين", "green"], hadithAdd: ["أضاف روايات من الأرشيف", "green"], hadithBack: ["أعاد روايات إلى الأرشيف", "red"], config: ["غيّر إعدادات التطبيق:", ""], back: ["رجع إلى إصدار سابق ونشره", "red"],
};
const person = (e) => h("span", {}, e.name ? h("b", {}, e.name, " ") : null, h("bdi", {}, e.by));

/** An entry's details; nothing from one that was written badly, which must not break the whole list. */
const written = (e) => { try { return JSON.parse(e.json) ?? {}; } catch { return {}; } };

function logDetails(e) {
  const j = written(e), out = [];
  for (const [label, a, b] of j.fields ?? []) out.push(h("p.hint", {}, label), a ? h("p.del", {}, a) : null, h("p.add", {}, b));
  if (j.lines?.length) out.push(h("p.hint", {}, "النص"), ...j.lines.map(([c, t]) => h("p." + c, {}, t)));
  if (j.more) out.push(h("p.hint", {}, `و${num(j.more)} مقطعاً آخر`));
  if (j.count) out.push(h("p.hint", {}, `عدد المقاطع: ${num(j.count)}`));
  for (const [t, s] of j.texts ?? []) out.push(h("p", {}, t, h("span.tag" + (TAG[s][1] ? "." + TAG[s][1] : ""), {}, s === "gone" ? "أُزيل" : TAG[s][0])));
  return out.filter(Boolean);
}

let stopLog;
function watchLog() {
  stopLog?.();
  stopLog = F.onSnapshot(F.query(F.collection(db, "log"), F.orderBy("at", "desc"), F.limit(S.logMost)), (s) => {
    S.log = s.docs.map((d) => { const e = d.data({ serverTimestamps: "estimate" }); return { ...e, key: d.id, at: e.at.toMillis() }; });
    if (S.tab === "log") drawLog();
  }, (e) => { stopLog = null; S.log = null; if (S.tab === "log") $("main").replaceChildren(h("p.empty.err", {}, explain(e))); });
  stops.push(() => { stopLog?.(); stopLog = null; });
}

/** Read only once this tab is opened. */
function drawLog() {
  if (!S.log) {
    $("main").replaceChildren(h("p.wait", {}, "جارٍ التحميل…"));
    if (!stopLog) watchLog();
    return;
  }
  if (!$("log")) $("main").replaceChildren(h("div.row", {},
    h("div.grow", {}, h("select", { id: "logWho", "aria-label": "الشخص", onchange: (e) => { S.logWho = e.target.value; drawLog(); } })),
    h("div.grow", {}, h("input", { type: "search", placeholder: "ابحث بعنوان النص", "aria-label": "بحث", value: S.logQuery, oninput: (e) => { S.logQuery = e.target.value; drawLog(); } }))),
    h("div", { id: "log" }));
  const people = new Map(S.log.map((e) => [e.by, e.name]).reverse());
  if (S.logWho && !people.has(S.logWho)) people.set(S.logWho, "");
  $("logWho").replaceChildren(h("option", { value: "" }, "كل الأشخاص"), ...[...people].map(([by, name]) => h("option", { value: by }, name ? `${name} (${by})` : by)));
  $("logWho").value = S.logWho;
  const q = plain(S.logQuery.trim());
  const has = (e) => !q || plain(String(e.title ?? "")).includes(q) || (e.what === "publish" && (written(e).texts ?? []).some(([t]) => plain(t).includes(q)));
  const shown = S.log.filter((e) => (!S.logWho || e.by === S.logWho) && has(e));
  const open = new Set([...document.querySelectorAll("#log details[open]")].map((d) => d.dataset.key));
  const out = [];
  let last = "";
  for (const e of shown) {
    const d = day(e.at);
    if (d !== last) out.push(h("div.cat", {}, last = d));
    let more = [];
    try { more = logDetails(e); } catch {}
    const [did, cls] = DID[e.what] ?? [e.what, "grey"], draft = e.id && S.drafts.get(e.id);
    const box = more.length ? h("details", { open: open.has(e.key) }, h("summary", {}, "عرض التفاصيل"), h("div.diff", {}, more)) : null;
    if (box) box.dataset.key = e.key;
    out.push(h("div.card.entry", {},
      h("div.row", {}, h("span.tag" + (cls ? "." + cls : ""), {}, did),
        e.what === "back" ? h("b", {}, `الإصدار ${num(e.title)}`) : e.title ? h("b.name", {}, e.title) : null, e.v ? h("span.hint", {}, `صار الإصدار ${num(e.v)}`) : null,
        draft && !draft.deleted ? h("button.bare", { onclick: () => { S.tab = "texts"; S.cat = ""; S.query = ""; S.open = null; draw(); openText(draft.id); } }, "فتح النص") : null),
      h("div.hint", {}, person(e), " · ", new Date(e.at).toLocaleTimeString("ar-KW", { timeStyle: "short" })), box));
  }
  if (!out.length) out.push(h("p.empty", {}, S.log.length ? "لا توجد نتائج" : "لا توجد تعديلات مسجّلة بعد. يبدأ السجل من الآن، ولا يشمل ما قبله."));
  if (S.log.length >= S.logMost) out.push(h("button", { onclick: () => { S.logMost += 300; watchLog(); } }, "عرض الأقدم"));
  $("log").replaceChildren(...out);
}
