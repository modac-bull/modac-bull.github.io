// 글마다 1200x630 OG 이미지를 assets/images/og/<slug>.png 로 만든다.
// 사용: node scripts/og-images.mjs [--force]   (기본은 없는 이미지만 생성, --force는 전부 다시)
// 렌더: 로컬 Chrome headless + Noto Sans KR. _includes/seo.html 이 같은 slug 규칙으로 이미지를 찾는다.
import { readdirSync, readFileSync, writeFileSync, existsSync, mkdirSync, mkdtempSync } from "node:fs";
import { join, basename } from "node:path";
import { tmpdir } from "node:os";
import { pathToFileURL } from "node:url";
import { execFileSync } from "node:child_process";
import assert from "node:assert";

const ROOT = new URL("..", import.meta.url).pathname;
const CHROME = process.env.CHROME ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const OUT = join(ROOT, "assets/images/og");
const force = process.argv.includes("--force");

// Jekyll slugify(default 모드)와 같은 규칙: 글자·숫자가 아닌 연속 문자를 "-"로, 양끝 "-" 제거, 소문자
export const slugify = (s) =>
  s.replace(/[^\p{M}\p{L}\p{Nd}]+/gu, "-").replace(/^-+|-+$/g, "").toLowerCase();

assert.equal(slugify('2023-09-01-"프레임워크없는 프론트엔드개발" 책을 읽고'), "2023-09-01-프레임워크없는-프론트엔드개발-책을-읽고");
assert.equal(slugify("2023-09-20-Next.js + TS"), "2023-09-20-next-js-ts");

const esc = (s) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

function frontMatter(src) {
  const fm = src.match(/^---\n([\s\S]*?)\n---/)?.[1] ?? "";
  const raw = fm.match(/^title:\s*(.+)$/m)?.[1].trim() ?? "";
  // shortcut: YAML 한 줄 따옴표 제목만 처리한다. 여러 줄 제목을 쓰게 되면 YAML 파서로 바꾼다.
  const title = raw.replace(/^(["'])(.*)\1$/, "$2").replace(/''/g, "'").replace(/\\"/g, '"');
  const category = fm.match(/^categories:\s*\n\s*-\s*(.+)$/m)?.[1].trim() ?? "";
  return { title, category };
}

const logo = pathToFileURL(join(ROOT, "assets/images/logo_v1.svg")).href;
const html = ({ title, category }) => `<!doctype html><html lang="ko"><meta charset="utf-8"><style>
  * { margin: 0; box-sizing: border-box; }
  body { width: 1200px; height: 630px; padding: 72px 80px; display: flex; flex-direction: column;
         font-family: "Noto Sans KR", sans-serif; background: #fff; color: #111; border-left: 24px solid #111; }
  .cat { font-size: 30px; font-weight: 700; letter-spacing: .04em; color: #555; text-transform: uppercase; }
  h1 { margin-top: 28px; font-weight: 800; line-height: 1.3; word-break: keep-all;
       font-size: ${title.length > 40 ? 54 : title.length > 24 ? 62 : 72}px;
       display: -webkit-box; -webkit-line-clamp: 4; -webkit-box-orient: vertical; overflow: hidden; }
  footer { margin-top: auto; display: flex; align-items: center; gap: 18px; font-size: 28px; font-weight: 500; color: #333; }
  footer img { width: 56px; height: 56px; }
</style><body><div class="cat">${esc(category)}</div><h1>${esc(title)}</h1>
<footer><img src="${logo}" alt=""><span>modac-blog · 이지훈</span></footer></body></html>`;

mkdirSync(OUT, { recursive: true });
const tmp = mkdtempSync(join(tmpdir(), "og-"));
let made = 0;
for (const file of readdirSync(join(ROOT, "_posts")).filter((f) => /^\d{4}-\d{2}-\d{2}-.*\.md$/.test(f))) {
  const out = join(OUT, `${slugify(basename(file, ".md"))}.png`);
  if (existsSync(out) && !force) continue;
  const meta = frontMatter(readFileSync(join(ROOT, "_posts", file), "utf8"));
  if (!meta.title) throw new Error(`title 없음: ${file}`);
  const page = join(tmp, "og.html");
  writeFileSync(page, html(meta));
  execFileSync(CHROME, ["--headless", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
    "--allow-file-access-from-files", "--window-size=1200,630", `--screenshot=${out}`, pathToFileURL(page).href],
    { stdio: "ignore" });
  made++;
  console.log(basename(out));
}
console.log(`${made}개 생성`);
