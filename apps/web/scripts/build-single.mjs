// Build PlaneChat single-file release + Vercel deploy drop + web/ mirror.
//
// planechat.html: everything inline, no external requests. Host over
// https, open in Bluefy (iOS) or Chrome/Edge. deploy/ is a separate
// static drop for Vercel (index + manifest + service worker + icons).
// Size-optimised for iPhone/Bluefy: generated CSS/JS is minified
// by the tokenizer below (strings/templates/regex kept verbatim,
// whitespace/comments dropped); source stays readable. The repo-root
// index.html is the same deploy drop. Edit apps/web source only.

import {
  readFileSync, writeFileSync, mkdirSync, cpSync, existsSync,
} from "node:fs";
import { createHash } from "node:crypto";
import { fileURLToPath } from "node:url";
import path from "node:path";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const repoRoot = path.join(root, "..", "..");
const read = (rel) => readFileSync(path.join(root, rel), "utf8");

export const MODULE_ORDER = [
  "js/protocol.js",
  "js/storage.js",
  "js/transport.js",
  "js/airdrop.js",
  "js/qol.js",
  "js/relay-guide.js",
  "js/app.js",
];
export const CSS_ORDER = ["css/app.css"];

function stripModuleSyntax(source, rel) {
  const out = source
    .replace(/^import[\s\S]*?from\s+"[^"]+";[ \t]*\n/gm, "")
    .replace(/^export\s*\{[^}]*\};[ \t]*\n/gm, "")
    .replace(/^export\s+(?=(?:const|let|var|function|class|async\s+function)\b)/gm, "");
  if (/^\s*(?:import|export)\b/m.test(out)) {
    throw new Error(`${rel}: leftover import/export syntax after strip`);
  }
  return out;
}

function assertNoNameCollisions(parts) {
  const seen = new Map();
  for (const { rel, code } of parts) {
    for (const [, name] of code.matchAll(
      /^(?:const|let|var|function|class|async\s+function)\s+([A-Za-z_$][\w$]*)/gm)) {
      if (seen.has(name)) {
        throw new Error(
          `top-level name collision: ${name} in ${seen.get(name)} and ${rel}`);
      }
      seen.set(name, rel);
    }
  }
}

const minCss = (s) => s.replace(/\/\*[\s\S]*?\*\//g, "")
  .replace(/\s+/g, " ").replace(/\s*([{}:;,>])\s*/g, "$1")
  .replace(/;}/g, "}").replace(/(^|[:\s(,])0\./g, "$1.")
  .replace(/\b0(px|em|rem)\b/g, "0")
  .replace(/#ffffff\b/gi, "#fff").replace(/#000000\b/gi, "#000")
  .replace(/font-weight:700/g, "font-weight:bold")
  .replace(/font-weight:400/g, "font-weight:normal")
  .replace(/outline:none/g, "outline:0")
  .replace(/background:transparent/g, "background:0 0")
  .trim();
// Tokenizer minifier: keeps string/template/regex literals verbatim,
// drops comments and whitespace that the grammar does not need.
// No identifier mangling, so generated code stays debuggable.
const REGEX_AFTER = new Set(["return", "typeof", "case", "delete",
  "void", "in", "of", "instanceof", "new", "throw", "else", "do",
  "yield", "await"]);
const OPERATORS = [">>>=", "**=", "&&=", "||=", "??=", "...", "===",
  "!==", ">>>", "<<=", ">>=", "**", "=>", "==", "!=", "<=", ">=",
  "&&", "||", "??", "?.", "++", "--", "+=", "-=", "*=", "/=", "%=",
  "&=", "|=", "^=", "<<", ">>"];
function scanQuoted(s, i) { // ' or " string starting at i
  const q = s[i];
  for (i += 1; i < s.length; i += 1) {
    if (s[i] === "\\") i += 1;
    else if (s[i] === q) return i + 1;
  }
  throw new Error("unterminated string in minify");
}
function scanTemplate(s, i) { // `...${...}...` starting at i
  for (i += 1; i < s.length; i += 1) {
    if (s[i] === "\\") i += 1;
    else if (s[i] === "`") return i + 1;
    else if (s[i] === "$" && s[i + 1] === "{") {
      let depth = 1;
      for (i += 2; i < s.length && depth; i += 1) {
        const c = s[i];
        if (c === "'" || c === '"') i = scanQuoted(s, i) - 1;
        else if (c === "`") i = scanTemplate(s, i) - 1;
        else if (c === "{") depth += 1;
        else if (c === "}") depth -= 1;
      }
      i -= 1;
    }
  }
  throw new Error("unterminated template in minify");
}
function scanRegex(s, i) { // /.../flags starting at i
  let inClass = false;
  for (i += 1; i < s.length; i += 1) {
    const c = s[i];
    if (c === "\\") i += 1;
    else if (c === "[") inClass = true;
    else if (c === "]") inClass = false;
    else if (c === "/" && !inClass) {
      i += 1;
      while (/[a-z]/i.test(s[i] || "")) i += 1;
      return i;
    } else if (c === "\n") break;
  }
  throw new Error("unterminated regex in minify");
}
function minJs(s) {
  const tokens = [];
  let prev = null; // {kind, text}
  const push = (kind, text) => {
    tokens.push(text);
    prev = { kind, text };
  };
  for (let i = 0; i < s.length;) {
    const c = s[i];
    if (/\s/.test(c)) { i += 1; continue; }
    if (c === "/" && s[i + 1] === "/") {
      while (i < s.length && s[i] !== "\n") i += 1;
      continue;
    }
    if (c === "/" && s[i + 1] === "*") {
      const end = s.indexOf("*/", i + 2);
      if (end < 0) throw new Error("unterminated comment in minify");
      i = end + 2;
      continue;
    }
    if (c === "'" || c === '"') {
      const end = scanQuoted(s, i);
      push("string", s.slice(i, end)); i = end; continue;
    }
    if (c === "`") {
      const end = scanTemplate(s, i);
      push("string", s.slice(i, end)); i = end; continue;
    }
    if (/[A-Za-z_$]/.test(c)) {
      let end = i + 1;
      while (/[\w$]/.test(s[end] || "")) end += 1;
      let word = s.slice(i, end);
      // true/false -> !0/!1 (word tokens only; strings verbatim,
      // and no source uses them as property names/keys).
      if (prev?.text !== "." && word === "true") word = "!0";
      else if (prev?.text !== "." && word === "false") word = "!1";
      push("word", word); i = end; continue;
    }
    if (/[0-9]/.test(c) || (c === "." && /[0-9]/.test(s[i + 1] || ""))) {
      const m = s.slice(i).match(
        /^(?:0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+(?:[eE][+-]?\d+)?)/);
      push("word", m[0]); i += m[0].length; continue;
    }
    if (c === "/" && (!prev || prev.kind === "punct" &&
        ![")", "]", "}", "++", "--"].includes(prev.text) ||
        prev.kind === "word" && REGEX_AFTER.has(prev.text))) {
      const end = scanRegex(s, i);
      push("string", s.slice(i, end)); i = end; continue;
    }
    const op = OPERATORS.find((o) => s.startsWith(o, i)) || c;
    push("punct", op); i += op.length;
  }
  let out = "";
  for (let i = 0; i < tokens.length; i += 1) {
    const t = tokens[i];
    if (t === ";" && tokens[i + 1] === "}") continue;
    const last = out[out.length - 1] || "";
    if (last && ((/[\w$]/.test(last) && /[\w$]/.test(t[0])) ||
        (last === "+" && t[0] === "+") || (last === "-" && t[0] === "-") ||
        (last === "/" && (t[0] === "/" || t[0] === "*")) ||
        (last === "<" && t[0] === "!"))) out += " ";
    out += t;
  }
  return out;
}

export function buildSingleFile() {
  const version = JSON.parse(read("package.json")).version;
  const css = minCss(CSS_ORDER.map((rel) => read(rel)).join("\n"));
  const parts = MODULE_ORDER.map((rel) => ({
    rel, code: stripModuleSyntax(read(rel), rel),
  }));
  assertNoNameCollisions(parts);
  const js = minJs(parts.map(({ code }) => code).join("\n"))
    .replace(/<\/script/gi, "<\\/script");

  let html = read("index.html");
  // Single file: no external manifest/icon/css/js references.
  html = html
    .replace(/<link rel="manifest"[^>]*>\n/, "")
    .replace(/<link rel="icon"[^>]*>\n/, "")
    .replace(/<link rel="apple-touch-icon"[^>]*>\n/, "")
    .replace(/<!--[^]*?-->/g, "").replace(/>\s+</g, "><")
    .replace(/\s{2,}/g, " ")
    .replace(/ (class|id|role|lang|for|type|name|maxlength|placeholder|pattern|inputmode|autocomplete|accept|aria-label|aria-modal|aria-labelledby|aria-expanded|aria-live|aria-pressed)="([A-Za-z0-9_./:#*,-]+)"/g, " $1=$2");
  const cssLinks = CSS_ORDER
    .map((rel) => `<link rel="stylesheet" href="${rel}">`).join("\n");
  if (!html.includes(cssLinks)) throw new Error("css links not found");
  html = html.replace(cssLinks, `<style>\n${css}\n</style>`);
  const scriptTag = '<script type=module src="js/app.js"></script>';
  if (!html.includes(scriptTag)) throw new Error("script tag not found");
  html = html.replace(scriptTag,
    `<script>\n"use strict";\n(() => {\n${js}\n})();\n</script>`);


  const banner = `<!-- PlaneChat v${version} generated. -->\n`;
  html = html.replace("<!DOCTYPE html>", `<!DOCTYPE html>\n${banner}`);
  const urls = html.match(/https?:\/\/[^"'\s]+/g) || [];
  if (urls.some((u) => !u.startsWith(
      "https://apps.apple.com/au/app/bluefy-web-ble-browser/"))) {
    throw new Error("single file: only the Bluefy App Store link allowed");
  }
  if (/<(?:script|link|img)[^>]+(?:src|href)=/.test(html)) {
    throw new Error("single file still references an external resource");
  }
  return { html, version };
}

export function sha256(text) {
  return createHash("sha256").update(text, "utf8").digest("hex");
}

function main() {
  const { html, version } = buildSingleFile();
  writeFileSync(path.join(root, "planechat.html"), html);
  const digest = sha256(html);
  writeFileSync(path.join(root, "SHA256SUMS"),
    `${digest}  planechat.html\n`);

  // Deploy drop: PWA shell around the single file.
  const deploy = path.join(root, "deploy");
  mkdirSync(path.join(deploy, "icons"), { recursive: true });
  const deployIndex = html.replace(
    '<meta name=theme-color media="(prefers-color-scheme: dark)" content="#000000">',
    '<meta name=theme-color media="(prefers-color-scheme: dark)" content="#000000">\n' +
    '<link rel="manifest" href="manifest.webmanifest">\n' +
    '<link rel="icon" href="icons/icon.svg" type="image/svg+xml">\n' +
    '<link rel="apple-touch-icon" href="icons/icon-192.png">');
  writeFileSync(path.join(deploy, "index.html"), deployIndex);
  writeFileSync(path.join(repoRoot, "index.html"), deployIndex);
  writeFileSync(path.join(deploy, "SHA256SUMS"),
    `${sha256(deployIndex)}  index.html\n`);
  for (const rel of ["manifest.webmanifest", "sw.js", "vercel.json"]) {
    writeFileSync(path.join(deploy, rel), read(rel));
  }
  cpSync(path.join(root, "icons"), path.join(deploy, "icons"),
    { recursive: true });

  console.log(
    `built planechat.html v${version} (${html.length} bytes)\n` +
    `sha256 ${digest}\nwrote SHA256SUMS, deploy/`);
}

if (process.argv[1] &&
    path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
