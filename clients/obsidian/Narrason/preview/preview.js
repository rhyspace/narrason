const toolbar = document.querySelector("#toolbar");
const narrate = document.querySelector("#narrate");
const pause = document.querySelector("#player-pause");
const address = document.querySelector("#address");
const status = document.querySelector("#save-status");
const characterIcon = document.querySelector("#character-icon");
const timeIcon = document.querySelector("#time-icon");

const previewIcons = {
  "list-check": '<path d="M11 5h10"/><path d="M11 12h10"/><path d="M11 19h10"/><path d="m3 5 2 2 4-4"/><path d="m3 12 2 2 4-4"/><path d="m3 19 2 2 4-4"/>',
  "list-plus": '<path d="M11 12H3"/><path d="M16 6H3"/><path d="M16 18H3"/><path d="M19 9v6"/><path d="M22 12h-6"/>',
  play: '<polygon points="6 3 20 12 6 21 6 3"/>',
  pause: '<rect width="4" height="16" x="6" y="4"/><rect width="4" height="16" x="14" y="4"/>',
};

function setPreviewIcon(element, name) {
  element.innerHTML = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round">${previewIcons[name]}</svg>`;
}

narrate.addEventListener("click", () => {
  const isNarrating = narrate.classList.toggle("is-narrating");
  toolbar.classList.toggle("is-visible", isNarrating);
  narrate.setAttribute("aria-label", isNarrating ? "停止朗读当前笔记" : "用 Narrason 朗读");
  setPreviewIcon(characterIcon, isNarrating ? "list-plus" : "list-check");
});
pause.addEventListener("click", () => {
  pause.textContent = pause.textContent === "Ⅱ" ? "▶" : "Ⅱ";
  setPreviewIcon(timeIcon, pause.textContent === "Ⅱ" ? "play" : "pause");
});
narrate.addEventListener("contextmenu", (event) => {
  event.preventDefault();
  toolbar.classList.add("is-menu-open");
});
document.addEventListener("pointerdown", (event) => {
  if (!toolbar.contains(event.target) && !narrate.contains(event.target)) toolbar.classList.remove("is-menu-open");
});
address.addEventListener("input", () => {
  status.textContent = "已自动保存";
  status.classList.add("is-saved");
});
document.querySelector("#test-connection").addEventListener("click", (event) => {
  event.currentTarget.textContent = "已连接";
  status.textContent = "已连接，发现 3 个讲述人格";
  status.classList.add("is-saved");
});
for (const id of ["persona", "speed", "ratio"]) {
  document.querySelector(`#${id}`).addEventListener("change", (event) => {
    const suffix = id === "persona" ? "" : id === "speed" ? "x" : "c";
    document.querySelector(`#${id}-label`).textContent = `${event.target.value}${suffix}`;
  });
}
