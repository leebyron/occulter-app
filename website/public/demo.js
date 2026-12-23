// All actions are local to the illustration. No OS or credential APIs.
(() => {
  const demo = document.querySelector(".demo");
  const get = selector => demo.querySelector(selector);
  const screen = get(".screen"), status = get(".status"), panel = get(".panel");
  const stay = get(".stay"), hide = get(".hide"), black = get(".black");
  const auth = get(".auth"), cursor = get(".pointer"), play = get(".play");
  const reduce = matchMedia("(prefers-reduced-motion: reduce)");
  let visible = false, manual = false, paused = reduce.matches;
  let step = 0, timer, confirmation;
  const date = new Intl.DateTimeFormat("en-US", {weekday:"short",month:"short",day:"numeric"});
  const time = new Intl.DateTimeFormat("en-US", {hour:"numeric",minute:"2-digit"});
  let minuteTimer;
  function clock() {
    clearTimeout(minuteTimer);
    const now = new Date();
    if (visible && !document.hidden) minuteTimer = setTimeout(clock, 60000 - now.getTime() % 60000);
    const day = document.createElement("span");
    day.textContent = date.format(now).replace(",", "");
    get("time").replaceChildren(day, time.format(now).replace(/\s/, "\u202f"));
  }
  function alignMenu() {
    screen.style.setProperty("--anchor", status.offsetLeft - 3 + "px");
  }
  new ResizeObserver(alignMenu).observe(get("time"));
  new ResizeObserver(alignMenu).observe(screen);
  function menu(open) {
    panel.hidden = !open;
    status.setAttribute("aria-expanded", open);
    stay.classList.remove("over");
    hide.classList.remove("over");
  }
  function awake(on) {
    stay.setAttribute("aria-pressed", on);
    hide.disabled = !on;
    status.querySelector(".eyes").style.backgroundPosition = on ? "80% 80%" : "0% 0%";
  }
  function stage(name) {
    clearTimeout(confirmation);
    menu(false);
    screen.dataset.stage = name;
    status.disabled = name !== "desktop";
    black.hidden = name !== "dark";
    auth.hidden = name !== "auth";
    auth.classList.remove("success");
    auth.querySelector("span").textContent = "Touch ID";
    if (name === "auth") {
      status.querySelector(".eyes").style.backgroundPosition = "20% 40%";
      confirmation = setTimeout(confirmTouch, 1100);
    }
    if (name === "desktop") awake(!hide.disabled);
    clock();
  }
  function confirmTouch() {
    auth.classList.add("success");
    auth.querySelector("span").textContent = "Done";
    confirmation = setTimeout(() => {
      stage("desktop");
    }, 700);
  }
  function move(x,y) {
    cursor.style.setProperty("--x",x);
    cursor.style.setProperty("--y",y);
  }
  function pointAt(item, x) {
    const rect = item.getBoundingClientRect();
    const bounds = screen.getBoundingClientRect();
    move(bounds.right - rect.left - x - 19 + "px", rect.top - bounds.top + rect.height/2 - 2 + "px");
  }
  // Each entry gives the time to linger after the action.
  const loop = [
    [900, () => { stage("desktop"); awake(false); move("65%","72%"); }],
    [790, () => pointAt(status, 21)],
    [520, () => menu(true)],
    [620, () => pointAt(stay, 108)],
    [540, () => stay.classList.add("over")],
    [950, () => awake(true)],
    [500, () => { stay.classList.remove("over"); pointAt(hide, 115); }],
    [680, () => hide.classList.add("over")],
    [1650, () => stage("dark")],
    [3000, () => { stage("auth"); move("22%","73%"); }],
    [1350, () => move("65%","72%")],
  ];
  function run() {
    const [delay, action] = loop[step];
    action();
    step = (step+1) % loop.length;
    timer = setTimeout(run, delay);
  }
  function playback() {
    clock();
    clearTimeout(timer);
    const playing = visible && !document.hidden && !manual && !paused;
    cursor.toggleAttribute("hidden", !playing);
    play.classList.toggle("paused", paused || manual);
    play.setAttribute("aria-label", paused || manual ? "Play demo" : "Pause demo");
    if (playing) run();
    else {
      stay.classList.remove("over");
      hide.classList.remove("over");
    }
  }
  function takeOver() {
    if (manual) return;
    manual = true;
    playback();
  }
  function resume() {
    manual = false;
    step = 0;
    playback();
  }
  play.onclick = () => {
    paused = !(paused || manual);
    if (paused) playback();
    else resume();
  };
  screen.addEventListener("pointerenter", event => {
    if (event.pointerType === "mouse") takeOver();
  });
  screen.addEventListener("pointerdown", takeOver);
  screen.addEventListener("focusin", takeOver);
  demo.addEventListener("pointerleave", event => {
    if (event.pointerType === "mouse" && manual && !screen.querySelector(":focus-visible")) resume();
  });
  screen.addEventListener("keydown", event => {
    if (event.key === "Escape" && !panel.hidden) { menu(false); status.focus(); }
  });
  status.onclick = () => menu(panel.hidden);
  stay.onclick = () => awake(hide.disabled);
  hide.onclick = event => { stage("dark"); if (!event.detail) black.focus(); };
  black.onclick = () => stage("auth");
  screen.onclick = event => { if (!event.target.closest(".bar button, .panel")) menu(false); };
  reduce.onchange = () => { paused = reduce.matches; playback(); };
  document.addEventListener("visibilitychange", playback);
  stage("desktop");
  awake(false);
  demo.hidden = false;
  playback();
  new IntersectionObserver(([entry]) => {
    visible = entry.intersectionRatio >= .5;
    playback();
  }, {threshold:.5}).observe(demo);
})();
