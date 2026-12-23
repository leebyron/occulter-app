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
let frame, timer;
function pose(level) {
  const i = Math.min(35, Math.max(0, Math.round(level * 28)));
  eyes.style.backgroundPosition = (i % 6) * 20 + "% " + Math.floor(i / 6) * 20 + "%";
}
function stop() {
  clearTimeout(timer);
  cancelAnimationFrame(frame);
  pose(1);
}
function blink(sleepy = false) {
  stop();
  if (motion.matches) {
    pose(0);
    timer = setTimeout(() => pose(1), 270);
    return;
  }
  const start = performance.now();
  const close = sleepy ? 880 : 110;
  const wake = close + (sleepy ? 550 : 45);
  function draw(now) {
    const elapsed = Math.max(0, now - start);
    if (elapsed < close) {
      pose(.5 + .5 * Math.cos(Math.PI * elapsed / close));
    } else if (elapsed < wake) {
      pose(0);
    } else {
      // Same overshoot and small settling movement as the menu bar eyes.
      const u = Math.min(1, (elapsed - wake) / 380) - 1;
      const phase = Math.max(0, Math.min(1, (u + .43) / .40));
      pose(1 + 3.67*u*u*u + 2.67*u*u - .095 * Math.sin(Math.PI * phase) ** 2);
      if (!u) return;
    }
    frame = requestAnimationFrame(draw);
  }
  frame = requestAnimationFrame(draw);
}
button.disabled = false;
button.addEventListener("click", () => blink(true));
motion.addEventListener("change", stop);
document.addEventListener("visibilitychange", stop);
if (!motion.matches) timer = setTimeout(() => blink(), 1900);

// A Mac user agent doesn't reliably distinguish Apple silicon from Intel.
// Show the chip requirement on every platform. Keep the direct link usable without JS.
const mac = /Macintosh|Mac OS X/.test(navigator.userAgent) &&
  !/iPhone|iPad|iPod|Android/.test(navigator.userAgent) && navigator.maxTouchPoints < 2;
if (!mac) {
  const link = document.querySelector(".download");
  link.href = "/release";
  link.removeAttribute("type");
  link.querySelector("span").textContent = "Get Occulter for Mac";
}
