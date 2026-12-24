// Keep the native disclosure when hints are absent, denied or ambiguous.
(async () => {
  const menu = document.querySelector(".downloads");
  const trigger = menu.querySelector("summary");
  document.addEventListener("click", event => {
    if (!trigger.contains(event.target)) menu.open = false;
  });
  document.addEventListener("keydown", event => {
    if (event.key === "Escape" && menu.open) {
      menu.open = false;
      trigger.focus();
    }
  });
  menu.addEventListener("focusout", event => {
    if (!menu.contains(event.relatedTarget)) menu.open = false;
  });

  const data = navigator.userAgentData;
  const platform = data?.platform || navigator.platform || "";
  const agent = navigator.userAgent || "";
  const unsupported = data?.mobile || /Win|Linux|Android|iPhone|iPad|iPod|CrOS|Chrome OS/i.test(platform + " " + agent)
    || (/Mac/i.test(platform + agent) && navigator.maxTouchPoints > 1);
  const link = document.createElement("a");
  link.className = "download";
  link.innerHTML = trigger.innerHTML;
  if (unsupported) {
    link.href = "/release";
    link.querySelector("span").textContent = "Releases";
  } else {
    // MacIntel is also reported on Apple silicon.
    if (data?.platform !== "macOS" || !data.getHighEntropyValues) return;
    try {
      const { architecture } = await data.getHighEntropyValues(["architecture"]);
      const arch = architecture === "arm" ? "arm64" : architecture === "x86" ? "x86_64" : null;
      if (!arch || menu.open || menu.matches(":focus-within")) return;
      const choice = menu.querySelector(`a[href="/download/${arch}"]`);
      link.href = choice.href;
      link.title = "Download for " + choice.textContent;
      link.setAttribute("aria-label", link.title);
    } catch {
      return;
    }
  }
  menu.replaceWith(link);
})();
