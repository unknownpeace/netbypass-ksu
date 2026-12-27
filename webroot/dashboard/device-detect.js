/* Lightweight offline device platform detector (pure JS + inline SVGs, zero emojis) */
(function initDashDeviceDetect() {
  const SVGS = {
    phone: `<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="5" y="2" width="14" height="20" rx="3"/><line x1="12" y1="18" x2="12.01" y2="18"/></svg>`,
    pc: `<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="2" y="3" width="20" height="14" rx="2"/><line x1="8" y1="21" x2="16" y2="21"/><line x1="12" y1="17" x2="12" y2="21"/></svg>`,
    console: `<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="2" y="6" width="20" height="12" rx="5"/><path d="M6 12h4M8 10v4"/><circle cx="15.5" cy="11" r="1" fill="currentColor" stroke="none"/><circle cx="17.5" cy="13" r="1" fill="currentColor" stroke="none"/></svg>`,
    tv: `<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="2" y="5" width="20" height="14" rx="2"/><line x1="8" y1="21" x2="16" y2="21"/><line x1="12" y1="19" x2="12" y2="21"/></svg>`,
    sbc: `<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="6" y="6" width="12" height="12" rx="2"/><rect x="9" y="9" width="6" height="6"/><path d="M9 1v5M15 1v5M9 18v5M15 18v5M1 9h5M1 15h5M18 9h5M18 15h5"/></svg>`,
    device: `<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3.6 9h16.8M3.6 15h16.8M12 3a13 13 0 0 1 0 18M12 3a13 13 0 0 0 0 18"/></svg>`
  };

  // Curated popular OUI prefixes (XX:XX:XX uppercase)
  const OUI = {
    // Single-board computers / IoT
    "B8:27:EB": { kind: "sbc", label: "Raspberry Pi" },
    "DC:A6:32": { kind: "sbc", label: "Raspberry Pi" },
    "E4:5F:01": { kind: "sbc", label: "Raspberry Pi" },
    "D8:3A:DD": { kind: "sbc", label: "Raspberry Pi" },
    "2C:CF:67": { kind: "sbc", label: "Raspberry Pi" },
    "24:0A:C4": { kind: "sbc", label: "ESP / IoT" },
    "30:AE:A4": { kind: "sbc", label: "ESP / IoT" },
    "84:CC:A8": { kind: "sbc", label: "ESP / IoT" },
    "A4:CF:12": { kind: "sbc", label: "ESP / IoT" },
    "AC:67:B2": { kind: "sbc", label: "ESP / IoT" },
    "EC:62:60": { kind: "sbc", label: "ESP / IoT" },
    "7C:DF:A1": { kind: "sbc", label: "ESP / IoT" },
    // Consoles
    "00:D9:D1": { kind: "console", label: "PlayStation" },
    "0C:FE:45": { kind: "console", label: "PlayStation" },
    "28:3F:69": { kind: "console", label: "PlayStation" },
    "70:9E:29": { kind: "console", label: "PlayStation" },
    "F8:46:1C": { kind: "console", label: "PlayStation" },
    "FC:0F:E6": { kind: "console", label: "PlayStation" },
    "98:5F:D3": { kind: "console", label: "Xbox" },
    "7C:ED:8D": { kind: "console", label: "Xbox" },
    "00:50:F2": { kind: "console", label: "Xbox" },
    "00:17:AB": { kind: "console", label: "Nintendo" },
    "34:AF:2C": { kind: "console", label: "Nintendo" },
    "98:B6:E9": { kind: "console", label: "Nintendo" },
    "E0:E7:51": { kind: "console", label: "Nintendo" },
    "58:2F:40": { kind: "console", label: "Nintendo" },
    // Smart TV
    "00:1E:75": { kind: "tv", label: "LG TV" },
    "64:BC:0C": { kind: "tv", label: "LG TV" },
    "B4:E6:2A": { kind: "tv", label: "LG TV" },
    "2C:2B:F9": { kind: "tv", label: "LG TV" },
    "00:12:FB": { kind: "tv", label: "Samsung TV" },
    "50:B7:C3": { kind: "tv", label: "Samsung TV" },
    "68:27:37": { kind: "tv", label: "Samsung TV" },
    "84:A4:66": { kind: "tv", label: "Samsung TV" },
    "D8:31:34": { kind: "tv", label: "Roku TV" },
    "B8:3E:59": { kind: "tv", label: "Roku TV" },
    "98:E0:D9": { kind: "tv", label: "Apple TV" },
    // PC / Wi-Fi adapters
    "90:DE:80": { kind: "pc", label: "ПК (Realtek/USB)" },
    "00:E0:4C": { kind: "pc", label: "ПК (Realtek)" },
    "D8:CB:8A": { kind: "pc", label: "ПК / Ноутбук" },
    "00:1A:7D": { kind: "pc", label: "ПК (Adapter)" },
    "A4:34:D9": { kind: "pc", label: "ПК (Intel)" },
    "3C:7C:3F": { kind: "pc", label: "ПК (ASUS)" },
    "D4:3D:7E": { kind: "pc", label: "ПК (MSI)" },
    "F4:4D:30": { kind: "pc", label: "ПК (Intel)" },
    "B4:2E:99": { kind: "pc", label: "ПК (Gigabyte)" },
    // Phones
    "28:6A:BA": { kind: "phone", label: "iPhone / iPad" },
    "3C:06:30": { kind: "phone", label: "iPhone / iPad" },
    "64:A2:F9": { kind: "phone", label: "OnePlus" },
    "A4:50:46": { kind: "phone", label: "Xiaomi" },
    "28:6C:07": { kind: "phone", label: "Xiaomi" },
    "34:CE:00": { kind: "phone", label: "Xiaomi" },
    "50:64:2B": { kind: "phone", label: "Xiaomi" }
  };

  function isRandomizedMac(mac) {
    if (!mac || mac.length < 2) return false;
    const b0 = parseInt(mac.slice(0, 2), 16);
    return Number.isFinite(b0) && (b0 & 0x02) !== 0;
  }

  function detect(client, conns) {
    const mac = String(client?.mac || "").toUpperCase();
    const iface = String(client?.iface || "");
    const hosts = (conns || []).map((c) => `${c?.metadata?.host || ""} ${c?.rulePayload || ""}`).join(" ").toLowerCase();

    if (client?.ip === "198.18.0.1") {
      return { kind: "phone", label: "Этот смартфон", color: "#a78bfa", svg: SVGS.phone, confidence: "high" };
    }

    // 1. Live traffic fingerprint (strongest platform clue)
    if (/playstation|sonyentertainmentnetwork|psn\.com/i.test(hosts)) {
      return { kind: "console", label: "PlayStation", color: "#60a5fa", svg: SVGS.console, confidence: "high" };
    }
    if (/xboxlive|xbox\.com|xboxservices/i.test(hosts)) {
      return { kind: "console", label: "Xbox", color: "#22c55e", svg: SVGS.console, confidence: "high" };
    }
    if (/nintendo\.net|nintendoswitch/i.test(hosts)) {
      return { kind: "console", label: "Nintendo", color: "#f87171", svg: SVGS.console, confidence: "high" };
    }
    if (/tizen|samsungcloudsolution|webos|lgtvsdp|roku\.com|androidtv|smartshare/i.test(hosts)) {
      return { kind: "tv", label: "Smart TV", color: "#fbbf24", svg: SVGS.tv, confidence: "high" };
    }
    if (/msftconnecttest|windowsupdate|delivery\.mp\.microsoft|msftncsi/i.test(hosts)) {
      return { kind: "pc", label: "Windows ПК", color: "#38bdf8", svg: SVGS.pc, confidence: "high" };
    }
    if (/raspberrypi|raspbian|debian\.org|ubuntu\.com|archlinux/i.test(hosts) && !/windows/i.test(hosts)) {
      return { kind: "sbc", label: "Одноплатник / Linux", color: "#fb7185", svg: SVGS.sbc, confidence: "probable" };
    }

    // 2. Curated OUI lookup
    const prefix = mac.slice(0, 8);
    if (OUI[prefix]) {
      const m = OUI[prefix];
      const colors = { phone: "#a78bfa", pc: "#38bdf8", console: "#60a5fa", tv: "#fbbf24", sbc: "#fb7185" };
      return { kind: m.kind, label: m.label, color: colors[m.kind] || "#94a3b8", svg: SVGS[m.kind] || SVGS.device, confidence: "high" };
    }

    // 3. Interface / randomized MAC heuristics
    if (/^(rndis|ncm|usb|eth)/.test(iface)) {
      return { kind: "pc", label: "ПК / USB-клиент", color: "#38bdf8", svg: SVGS.pc, confidence: "probable" };
    }
    if (isRandomizedMac(mac)) {
      if (/icloud\.com|apple\.com|mzstatic\.com/i.test(hosts)) {
        return { kind: "phone", label: "iPhone / iPad (вероятно)", color: "#cbd5e1", svg: SVGS.phone, confidence: "probable" };
      }
      return { kind: "phone", label: "Смартфон / планшет (вероятно)", color: "#a78bfa", svg: SVGS.phone, confidence: "probable" };
    }

    return { kind: "device", label: "Устройство", color: "#94a3b8", svg: SVGS.device, confidence: "unknown" };
  }

  function makeDeviceBadge(info) {
    const wrap = document.createElement("span");
    wrap.className = "dash-dev-ico";
    wrap.style.color = info.color;
    wrap.style.background = `${info.color}1a`;
    wrap.style.borderColor = `${info.color}40`;
    const confText = info.confidence === "high" ? "точно" : (info.confidence === "probable" ? "вероятно" : "неизвестно");
    wrap.title = `${info.label} (${confText})`;
    wrap.innerHTML = info.svg;
    return wrap;
  }

  window.DashDevice = { detect, makeDeviceBadge, SVGS };
})();
