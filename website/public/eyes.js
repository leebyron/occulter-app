// A fixed night sky, with the brightest stars well away from the type.
const sky = document.querySelector(".sky");
let seed = 113;
function random() {
  seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
  return seed / 4294967296;
}
for (let i = 0; i < 155; i++) {
  const x = random(), y = random();
  if (Math.abs(x - .5) < .17 && y > .29) continue;
  const dot = document.createElement("i");
  dot.style.left = x * 100 + "%";
  dot.style.top = y * 90 + "%";
  dot.style.setProperty("--star", .7 + random() ** 4 * 1.7 + "px");
  dot.style.setProperty("--alpha", .13 + random() ** 3 * .6);
  sky.append(dot);
}

const button = document.querySelector(".eclipse");
const eyes = button.querySelector(".eyes");
const motion = matchMedia("(prefers-reduced-motion: reduce)");
let frame, awake = false, current = 0;
function pose(level) {
  current = level;
  const i = Math.min(35, Math.max(0, Math.round(level * 28)));
  eyes.style.backgroundPosition = (i % 6) * 20 + "% " + Math.floor(i / 6) * 20 + "%";
}
function animate(open, blink = false) {
  cancelAnimationFrame(frame);
  awake = open;
  button.setAttribute("aria-label", open ? "Blink" : "Wake up");
  if (motion.matches || document.hidden) {
    pose(open ? 1 : 0);
    return;
  }
  const start = performance.now();
  const initial = current;
  const close = blink ? 180 : 0;
  const wake = blink ? close + 90 : 0;
  function draw(now) {
    const elapsed = Math.max(0, now - start);
    if (!open || elapsed < close) {
      const t = Math.min(1, elapsed / (close || 260));
      pose(initial * (.5 + .5 * Math.cos(Math.PI * t)));
      if (!open && t === 1) return;
    } else if (elapsed < wake) {
      pose(0);
    } else {
      // Match the small overshoot of the menu bar eyes.
      const u = Math.min(1, (elapsed - wake) / 420) - 1;
      const phase = Math.max(0, Math.min(1, (u + .43) / .40));
      const spring = 3.67*u*u*u + 2.67*u*u - .095 * Math.sin(Math.PI * phase) ** 2;
      pose(1 + spring * (blink ? 1 : 1 - initial));
      if (!u) return;
    }
    frame = requestAnimationFrame(draw);
  }
  frame = requestAnimationFrame(draw);
}
function syncScroll() {
  if (!awake && scrollY >= 24) animate(true);
  else if (awake && scrollY <= 0) animate(false);
}
button.disabled = false;
button.addEventListener("click", () => animate(true, awake));
window.addEventListener("scroll", syncScroll, {passive:true});
window.addEventListener("pageshow", syncScroll);
function settle() {
  cancelAnimationFrame(frame);
  pose(awake ? 1 : 0);
}
motion.addEventListener("change", settle);
document.addEventListener("visibilitychange", settle);
syncScroll();

// A Mac user agent doesn't reliably distinguish Apple silicon from Intel.
// Keep the direct link usable without JS.
const mac = /Macintosh|Mac OS X/.test(navigator.userAgent) &&
  !/iPhone|iPad|iPod|Android/.test(navigator.userAgent) && navigator.maxTouchPoints < 2;
if (!mac) {
  const link = document.querySelector(".download");
  link.href = "/release";
  link.removeAttribute("type");
  link.querySelector("span").textContent = "Get Occulter for Mac";
}
