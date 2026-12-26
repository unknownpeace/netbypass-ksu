/* System tab internal subtab switcher (Status / Settings / Logs) */
(function initSystemFX() {
  const btns = document.querySelectorAll("#sysSubtabs .subtab");
  const panels = {
    status: $("sys-sub-status"),
    settings: $("sys-sub-settings"),
    logs: $("sys-sub-logs")
  };
  if (!btns.length) return;

  function switchSysSub(name) {
    const key = panels[name] ? name : "status";
    btns.forEach((b) => b.classList.toggle("active", b.dataset.sysSub === key));
    Object.entries(panels).forEach(([k, el]) => {
      if (el) el.classList.toggle("active", k === key);
    });
  }

  btns.forEach((b) => {
    b.addEventListener("click", () => {
      vib();
      switchSysSub(b.dataset.sysSub);
    });
  });

  window.NetBypassSystem = { switchSysSub };
})();
