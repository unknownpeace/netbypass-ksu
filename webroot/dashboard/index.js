/* Unified Panel entry point — connects Groups, Clients & Analyzer inside #tab-network */
(function initDashboard() {
  window.NetBypassDashboard = {
    onSubtab(subtab) {
      if (subtab === "groups") window.DashGroups?.load();
      if (subtab === "clients") window.DashClients?.load();
      else window.DashClients?.stopLive?.();
      window.DashAnalyzer?.pauseIfHidden();
    },
    onVisibilityChange(hidden) {
      if (hidden) {
        window.DashClients?.stopLive?.();
        window.DashAnalyzer?.stopStream?.();
      } else if (state.tab === "network") {
        window.NetBypassDashboard.onSubtab(state.subtab);
      }
    },
    openGroups() {
      if (typeof switchTab === "function") switchTab("network");
      if (typeof switchSubtab === "function") switchSubtab("groups");
      window.DashGroups?.load();
    },
    openClients() {
      if (typeof switchTab === "function") switchTab("network");
      if (typeof switchSubtab === "function") switchSubtab("clients");
      window.DashClients?.load();
    },
    openAnalyzer(ip = "") {
      if (typeof switchTab === "function") switchTab("network");
      if (typeof switchSubtab === "function") switchSubtab("analyzer");
      window.DashAnalyzer?.setFilterIp(ip);
    }
  };
})();
