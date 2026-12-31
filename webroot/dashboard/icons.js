/* Local domain/rule -> service classifier with crisp inline SVG marks (offline, zero emojis) */
(function initDashIcons() {
  const SVGS = {
    telegram: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M11.944 0A12 12 0 0 0 0 12a12 12 0 0 0 12 12 12 12 0 0 0 12-12A12 12 0 0 0 12 0a12 12 0 0 0-.056 0zm4.962 7.224c.1-.002.321.023.465.14a.506.506 0 0 1 .171.325c.016.093.036.306.02.472-.18 1.898-.962 6.502-1.36 8.627-.168.9-.499 1.201-.82 1.23-.696.065-1.225-.46-1.9-.902-1.056-.693-1.653-1.124-2.678-1.8-1.185-.78-.417-1.21.258-1.91.177-.184 3.247-2.977 3.307-3.23.007-.032.014-.15-.056-.212s-.174-.041-.249-.024c-.106.024-1.793 1.14-5.061 3.345-.48.33-.913.49-1.302.48-.428-.008-1.252-.241-1.865-.44-.752-.245-1.349-.374-1.297-.789.027-.216.325-.437.893-.663 3.498-1.524 5.83-2.529 6.998-3.014 3.332-1.386 4.025-1.627 4.476-1.635z"/></svg>`,
    youtube: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.377.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.377-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814zM9.545 15.568V8.432L15.818 12l-6.273 3.568z"/></svg>`,
    ai: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2l2.4 6.6L21 11l-6.6 2.4L12 20l-2.4-6.6L3 11l6.6-2.4L12 2z"/><path d="M19 3l.8 2.2L22 6l-2.2.8L19 9l-.8-2.2L16 6l2.2-.8L19 3z"/></svg>`,
    openai: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3.2"/><path d="M12 2.5a4.5 4.5 0 0 1 4.2 3 4.5 4.5 0 0 1 4 6.3 4.5 4.5 0 0 1-3.1 6.7 4.5 4.5 0 0 1-5.1 3 4.5 4.5 0 0 1-4.2-3 4.5 4.5 0 0 1-4-6.3 4.5 4.5 0 0 1 3.1-6.7A4.5 4.5 0 0 1 12 2.5z"/></svg>`,
    claude: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" aria-hidden="true"><path d="M12 3v18M3 12h18M5.6 5.6l12.8 12.8M18.4 5.6L5.6 18.4"/><circle cx="12" cy="12" r="2.2" fill="currentColor" stroke="none"/></svg>`,
    gemini: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12 1.5C12.9 7.8 16.2 11.1 22.5 12 16.2 12.9 12.9 16.2 12 22.5 11.1 16.2 7.8 12.9 1.5 12 7.8 11.1 11.1 7.8 12 1.5z"/></svg>`,
    perplexity: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v18M5 8l7 5 7-5M5 16l7-5 7 5"/><rect x="5" y="8" width="14" height="8" rx="1"/></svg>`,
    deepseek: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 13c2-5 6.5-8 12-7 2 .4 3.8 1.5 5 3-1.5 3.5-4.5 6-9 7-3.5.8-6.2-.2-8-3z"/><circle cx="14.5" cy="10.5" r="1" fill="currentColor" stroke="none"/><path d="M5 15l-2 3"/></svg>`,
    grok: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><line x1="6.5" y1="17.5" x2="17.5" y2="6.5"/></svg>`,
    game: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="2" y="6" width="20" height="12" rx="5"/><path d="M6 12h4M8 10v4"/><circle cx="15.5" cy="11" r="1" fill="currentColor" stroke="none"/><circle cx="17.5" cy="13" r="1" fill="currentColor" stroke="none"/></svg>`,
    spotify: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12 0C5.4 0 0 5.4 0 12s5.4 12 12 12 12-5.4 12-12S18.66 0 12 0zm5.521 17.34c-.24.359-.66.48-1.021.24-2.82-1.74-6.36-2.101-10.561-1.141-.418.122-.779-.179-.899-.539-.12-.421.18-.78.54-.9 4.56-1.021 8.52-.6 11.64 1.32.42.18.479.659.301 1.02zm1.44-3.3c-.301.42-.841.6-1.262.3-3.239-1.98-8.159-2.58-11.939-1.38-.479.12-1.02-.12-1.14-.6-.12-.48.12-1.021.6-1.141C9.6 9.9 15 10.561 18.72 12.84c.361.181.54.78.241 1.2zm.12-3.36C15.24 8.4 8.82 8.16 5.16 9.301c-.6.179-1.2-.181-1.38-.721-.18-.601.18-1.2.72-1.381 4.26-1.26 11.28-1.02 15.721 1.621.539.3.719 1.02.419 1.56-.299.421-1.02.599-1.559.3z"/></svg>`,
    netflix: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M5.398 0v.006c3.028 8.556 5.37 15.175 8.348 23.596 2.344.058 4.85.398 4.854.398-2.8-7.924-5.923-16.747-8.487-24zm8.489 0v9.63L18.6 22.951c-.043-7.86-.004-15.913.002-22.95zM5.398 1.05V24c1.873-.225 2.81-.312 4.715-.398v-9.22z"/></svg>`,
    whatsapp: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12.04 2C6.58 2 2.13 6.45 2.13 11.91c0 1.75.46 3.45 1.32 4.95L2.05 22l5.25-1.38c1.45.79 3.08 1.21 4.74 1.21 5.46 0 9.91-4.45 9.91-9.91C21.95 6.45 17.5 2 12.04 2zm5.79 14.01c-.24.68-1.42 1.3-1.95 1.38-.5.08-1.13.11-1.82-.11-.42-.13-.96-.31-1.65-.61-2.9-1.25-4.79-4.17-4.94-4.37-.14-.19-1.18-1.57-1.18-3 0-1.42.75-2.12 1.01-2.41.27-.29.58-.36.77-.36h.56c.18 0 .42-.07.66.5.24.58.82 2 .89 2.15.07.14.12.31.02.5-.1.19-.14.31-.29.48-.14.17-.3.38-.43.51-.14.14-.29.3-.13.58.17.29.75 1.24 1.61 2 1.11.99 2.04 1.29 2.33 1.44.29.14.46.12.63-.07.17-.19.72-.84.91-1.13.19-.29.38-.24.65-.14.27.1 1.68.79 1.97.94.29.14.48.22.55.34.07.12.07.69-.17 1.37z"/></svg>`,
    discord: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M20.317 4.37a19.791 19.791 0 0 0-4.885-1.515.074.074 0 0 0-.079.037c-.21.375-.444.864-.608 1.25a18.27 18.27 0 0 0-5.487 0 12.64 12.64 0 0 0-.617-1.25.077.077 0 0 0-.079-.037A19.736 19.736 0 0 0 3.677 4.37a.07.07 0 0 0-.032.027C.533 9.046-.32 13.58.099 18.057a.082.082 0 0 0 .031.057 19.9 19.9 0 0 0 5.993 3.03.078.078 0 0 0 .084-.028c.462-.63.874-1.295 1.226-1.994a.076.076 0 0 0-.041-.106 13.107 13.107 0 0 1-1.872-.892.077.077 0 0 1-.008-.128 10.2 10.2 0 0 0 .372-.292.074.074 0 0 1 .077-.01c3.928 1.793 8.18 1.793 12.062 0a.074.074 0 0 1 .078.01c.12.098.246.198.373.292a.077.077 0 0 1-.006.127 12.299 12.299 0 0 1-1.873.892.077.077 0 0 0-.041.107c.36.698.772 1.362 1.225 1.993a.076.076 0 0 0 .084.028 19.839 19.839 0 0 0 6.002-3.03.077.077 0 0 0 .032-.054c.5-5.177-.838-9.674-3.549-13.66a.061.061 0 0 0-.031-.028zM8.02 15.33c-1.183 0-2.157-1.085-2.157-2.419 0-1.333.956-2.419 2.157-2.419 1.21 0 2.176 1.096 2.157 2.42 0 1.333-.956 2.418-2.157 2.418zm7.975 0c-1.183 0-2.157-1.085-2.157-2.419 0-1.333.955-2.419 2.157-2.419 1.21 0 2.176 1.096 2.157 2.42 0 1.333-.946 2.418-2.157 2.418z"/></svg>`,
    instagram: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="5"/><circle cx="12" cy="12" r="4"/><circle cx="17.5" cy="6.5" r="1" fill="currentColor" stroke="none"/></svg>`,
    tiktok: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M19.59 6.69a4.83 4.83 0 0 1-3.77-4.25V2h-3.45v13.67a2.89 2.89 0 0 1-5.2 1.74 2.89 2.89 0 0 1 2.31-4.64 2.93 2.93 0 0 1 .88.13V9.4a6.84 6.84 0 0 0-1-.05A6.33 6.33 0 0 0 5 20.1a6.34 6.34 0 0 0 10.86-4.43v-7a8.16 8.16 0 0 0 4.77 1.52v-3.4a4.85 4.85 0 0 1-1-.1z"/></svg>`,
    twitch: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M11.571 4.714h1.715v5.143H11.57zm4.715 0H18v5.143h-1.714zM6 0L1.714 4.286v15.428h5.143V24l4.286-4.286h3.428L22.286 12V0zm14.571 11.143l-3.428 3.428h-3.429l-3 3v-3H6.857V1.714h13.714Z"/></svg>`,
    github: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"/></svg>`,
    x: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M18.901 1.153h3.68l-8.04 9.19L24 22.846h-7.406l-5.8-7.584-6.638 7.584H.474l8.6-9.83L0 1.154h7.594l5.243 6.932ZM17.61 20.644h2.039L6.486 3.24H4.298Z"/></svg>`,
    google: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12.48 10.92v3.28h7.84c-.24 1.84-.853 3.187-1.787 4.133-1.147 1.147-2.933 2.4-6.053 2.4-4.827 0-8.6-3.893-8.6-8.72s3.773-8.72 8.6-8.72c2.6 0 4.507 1.027 5.907 2.347l2.307-2.307C18.747 1.44 16.133 0 12.48 0 5.867 0 .307 5.387.307 12s5.56 12 12.173 12c3.573 0 6.267-1.173 8.373-3.36 2.16-2.16 2.84-5.213 2.84-7.667 0-.76-.053-1.467-.173-2.053H12.48z"/></svg>`,
    cloudflare: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M16.5088 16.8447c.1475-.5068.0908-.9707-.1553-1.3154-.2246-.3164-.6045-.499-1.0615-.5205l-8.6592-.1123a.1559.1559 0 0 1-.1333-.0713.158.158 0 0 1-.0146-.1465.212.212 0 0 1 .1914-.1465l8.7363-.1123c1.0352-.0488 2.1602-.8867 2.5537-1.9121l.499-1.3018c.0205-.0566.0283-.1191.0146-.1826-.5625-2.5439-2.835-4.4424-5.5566-4.4424-2.5078 0-4.6367 1.6172-5.4023 3.8652-.4912-.3662-1.124-.5615-1.8057-.499-1.2109.1123-2.1816 1.083-2.2939 2.2939-.0283.3164 0 .6182.0771.9062C1.4775 13.3477 0 14.8721 0 16.7529c0 .1689.0146.3379.0352.499a.157.157 0 0 0 .1553.1406h16.1787a.193.193 0 0 0 .1826-.1406z"/></svg>`,
    apple: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12.152 6.896c-.948 0-2.415-1.078-3.96-1.04-2.04.027-3.91 1.183-4.961 3.014-2.117 3.675-.546 9.103 1.519 12.09 1.013 1.454 2.208 3.09 3.792 3.039 1.52-.065 2.09-.987 3.935-.987 1.831 0 2.35.987 3.96.948 1.637-.026 2.676-1.48 3.676-2.948 1.156-1.688 1.636-3.325 1.662-3.415-.039-.013-3.182-1.221-3.22-4.857-.026-3.04 2.48-4.494 2.597-4.559-1.429-2.09-3.623-2.324-4.39-2.376-2-.156-3.675 1.09-4.61 1.09zM15.53 3.83c.843-1.012 1.4-2.427 1.245-3.83-1.207.052-2.662.805-3.532 1.818-.78.896-1.454 2.338-1.273 3.714 1.338.104 2.715-.688 3.559-1.701"/></svg>`,
    bank: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="12 3 3 8 21 8"/><line x1="5" y1="8" x2="5" y2="17"/><line x1="10" y1="8" x2="10" y2="17"/><line x1="14" y1="8" x2="14" y2="17"/><line x1="19" y1="8" x2="19" y2="17"/><line x1="3" y1="20" x2="21" y2="20"/></svg>`,
    sber: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20.3 8.8A9 9 0 1 1 15.8 4"/><polyline points="8.2 11.4 12 14.1 20.6 7.8"/></svg>`,
    tbank: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 5.5v6.2c0 4.9 3.2 8.3 7.5 9.8 4.3-1.5 7.5-4.9 7.5-9.8V5.5L12 2.5z"/><path d="M8.5 8.5h7M12 8.5v7.5" stroke-width="2.3"/></svg>`,
    vtb: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" aria-hidden="true"><line x1="6" y1="7" x2="19.5" y2="7"/><line x1="4.5" y1="12" x2="18" y2="12"/><line x1="3" y1="17" x2="16.5" y2="17"/></svg>`,
    alfabank: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7.2 16L12 4.5 16.8 16M9 12h6"/><line x1="5.5" y1="19.5" x2="18.5" y2="19.5" stroke-width="2.5"/></svg>`,
    gpb: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M19.5 12a7.5 7.5 0 1 1-2.5-5.6"/><path d="M12.5 12h7"/></svg>`,
    sovcombank: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" aria-hidden="true"><path d="M5 14a7 7 0 0 1 14 0"/><path d="M19 10a7 7 0 0 1-14 0" opacity=".55"/></svg>`,
    raiffeisen: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" aria-hidden="true"><line x1="6" y1="6" x2="18" y2="18"/><line x1="18" y1="6" x2="6" y2="18"/></svg>`,
    ozonbank: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="5.5" width="18" height="13" rx="3"/><circle cx="9.2" cy="12" r="2.6"/><line x1="14.5" y1="12" x2="18" y2="12"/></svg>`,
    ru: `<svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true"><path d="M5 4.5h14a3 3 0 0 1 3 3v2H2v-2a3 3 0 0 1 3-3z" fill="#f8fafc"/><rect x="2" y="9.5" width="20" height="5" fill="#2563eb"/><path d="M2 14.5h20v2a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3v-2z" fill="#ef4444"/><rect x="2" y="4.5" width="20" height="15" rx="3" fill="none" stroke="rgba(255,255,255,.18)" stroke-width="0.9"/></svg>`,
    yandex: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M16 4v16"/><path d="M16 12h-3a4.2 4.2 0 1 1 0-8h3"/><path d="M12.5 12L7.5 20"/></svg>`,
    yalice: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 6.8l4.4 8.2a1.2 1.2 0 0 1-1.1 1.8H8.7a1.2 1.2 0 0 1-1.1-1.8L12 6.8z" fill="currentColor" stroke="none"/></svg>`,
    note: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 18V6l11-2v12"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="17.5" cy="16" r="2.5"/></svg>`,
    car: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4.5 14l2-6.5h11l2 6.5"/><rect x="3" y="13.5" width="18" height="5" rx="2"/><circle cx="7.5" cy="16" r="1" fill="currentColor" stroke="none"/><circle cx="16.5" cy="16" r="1" fill="currentColor" stroke="none"/></svg>`,
    cloud: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6.5 18h11a4 4 0 0 0 .8-7.9A5.5 5.5 0 0 0 7.7 8.4 3.5 3.5 0 0 0 6.5 18z"/></svg>`,
    adult18: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M8.5 9.5v5.5M14.2 10.6a1.4 1.4 0 1 1 0 2.8 1.4 1.4 0 0 1 0-2.8zm0 2.8a1.6 1.6 0 1 1 0 3.2 1.6 1.6 0 0 1 0-3.2" stroke-width="1.6"/></svg>`,
    playstation: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9.5 18V5.5l4.8 1.8c2 .8 2.7 2.4 2.2 4-.5 1.5-2 2.2-3.8 1.6l-1.4-.5"/><path d="M3 16.5l4.8-1.8M21 15.8l-5 1.8c-1.8.6-3.8.5-5.5-.2"/></svg>`,
    xbox: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M6.4 6.6c2.6 1.6 5.6 5.4 5.6 5.4s3-3.8 5.6-5.4"/><path d="M6.2 17.6C8.2 14.3 12 12 12 12s3.8 2.3 5.8 5.6"/></svg>`,
    nintendo: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="7.2" height="16" rx="3.4"/><circle cx="6.6" cy="9.2" r="1.3" fill="currentColor" stroke="none"/><path d="M14 4h2.8a3.8 3.8 0 0 1 3.8 3.8v8.4a3.8 3.8 0 0 1-3.8 3.8H14V4z" fill="currentColor" stroke="none"/><circle cx="17.2" cy="14.5" r="1.5" fill="#0b0b12" stroke="none"/></svg>`,
    steam: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="15.5" cy="8.5" r="4"/><circle cx="15.5" cy="8.5" r="1.6"/><circle cx="7.5" cy="16.5" r="2.6"/><path d="M12.2 10.6l-3 3.7M3 13.5l4.4 2.2"/></svg>`,
    epicgames: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><path d="M5 3h14v13.5L12 21l-7-4.5V3z"/><path d="M9.5 8h5M9.5 11.5h4M9.5 15h5M9.5 8v7"/></svg>`,
    battlenet: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" aria-hidden="true"><ellipse cx="12" cy="12" rx="9" ry="3.8" transform="rotate(0 12 12)"/><ellipse cx="12" cy="12" rx="9" ry="3.8" transform="rotate(60 12 12)"/><ellipse cx="12" cy="12" rx="9" ry="3.8" transform="rotate(120 12 12)"/></svg>`,
    ea: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4.5 9h5M4 12h4.5M3.5 15h5.5M14.5 15L17.5 9l3 6M15.6 13.2h3.8"/></svg>`,
    ubisoft: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="M12 7a5 5 0 1 1-4.8 6.4"/><circle cx="12" cy="12" r="1.8" fill="currentColor" stroke="none"/></svg>`,
    facebook: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M14 9h3V5.5h-3c-2.5 0-4 1.5-4 4V12H7.5v3.5H10V21h3.5v-5.5h3l.5-3.5h-3.5V9.8c0-.5.2-.8.5-.8z"/></svg>`,
    threads: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M16.5 12c0 3.2-2.1 5.5-5 5.5-2.6 0-4.3-1.6-4.3-3.8 0-2 1.6-3.4 4-3.4 2.1 0 3.7.8 4.9 2.1"/><path d="M19.5 12a7.5 7.5 0 1 0-2.6 5.7M10 8.2c2.8-1 6.2.1 6.5 3.8"/></svg>`,
    signal: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9" stroke-dasharray="2.5 2.5"/><path d="M7.5 16.5l1-3A4.5 4.5 0 1 1 11 16.4l-3.5.1z" stroke-width="1.8"/></svg>`,
    pinterest: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M10.2 17.5l1.6-6.2M9.5 12.2a3.2 3.2 0 1 1 5.6 1.5c-.6.8-1.6 1.3-2.6 1"/></svg>`,
    linkedin: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="3.5"/><line x1="8" y1="10.5" x2="8" y2="16.5"/><circle cx="8" cy="7.5" r=".8" fill="currentColor" stroke="none"/><path d="M12 16.5v-6m0 2c0-1.6 1.2-2.5 2.6-2.5 1.4 0 2.4.9 2.4 2.5v4"/></svg>`,
    snapchat: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3.5c2.8 0 4.6 2 4.6 5.2v2.1l1.8.8c.4.2.3.8-.2.9l-1.6.4c.5 2.2 1.8 3.6 3.1 4.1.4.2.3.8-.2.9-1.8.3-2.7.9-3.2 1.5-.3.4-.8.5-1.3.3-1-.4-2-.6-3-.6s-2 .2-3 .6c-.5.2-1 .1-1.3-.3-.5-.6-1.4-1.2-3.2-1.5-.5-.1-.6-.7-.2-.9 1.3-.5 2.6-1.9 3.1-4.1l-1.6-.4c-.5-.1-.6-.7-.2-.9l1.8-.8V8.7c0-3.2 1.8-5.2 4.6-5.2z"/></svg>`,
    bluesky: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12 10.6C10.5 7.7 7.1 3.7 4.4 3.7c-1.8 0-2 1.5-2 2.4 0 1.4.8 6.4 1.3 7.3 1.4 2.3 4.1 2.2 6.5 1.2-2.8.8-5.3 2.5-3.4 4.8 1.9 2.2 4.3-.3 5.2-2.5.9 2.2 3.3 4.7 5.2 2.5 1.9-2.3-.6-4-3.4-4.8 2.4 1 5.1 1.1 6.5-1.2.5-.9 1.3-5.9 1.3-7.3 0-.9-.2-2.4-2-2.4-2.7 0-6.1 4-7.6 6.9z"/></svg>`,
    gitlab: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linejoin="round" aria-hidden="true"><path d="M12 20.5L3.2 14l2.1-9.5L8.2 11h7.6l2.9-6.5L20.8 14 12 20.5z"/></svg>`,
    docker: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 13h14c2 0 3.2-.8 4-2.2-1-.6-2.2-.6-3.2 0 .1-.9-.3-1.7-1-2.2M4 13c0 4 3 7 8 7s8-3 8-7"/><rect x="5" y="9.5" width="3" height="2.8"/><rect x="9" y="9.5" width="3" height="2.8"/><rect x="13" y="9.5" width="3" height="2.8"/><rect x="9" y="6" width="3" height="2.8"/></svg>`,
    dropbox: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linejoin="round" aria-hidden="true"><polygon points="7 4 12 7.2 7 10.5 2 7.2"/><polygon points="17 4 22 7.2 17 10.5 12 7.2"/><polygon points="7 10.5 12 13.8 7 17 2 13.8"/><polygon points="17 10.5 22 13.8 17 17 12 13.8"/><polyline points="7 17.8 12 21 17 17.8"/></svg>`,
    mega: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M7.5 15V9l4.5 4.2L16.5 9v6"/></svg>`,
    notion: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="3.5" width="16" height="17" rx="2.5"/><path d="M8.5 16.5v-9l7 9v-9"/></svg>`,
    figma: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" aria-hidden="true"><circle cx="14.5" cy="12" r="2.6"/><path d="M9.5 4h2.5v5.2H9.5a2.6 2.6 0 1 1 0-5.2zM12 4h2.5a2.6 2.6 0 1 1 0 5.2H12V4zM9.5 9.2H12v5.2H9.5a2.6 2.6 0 1 1 0-5.2zM9.5 14.4H12v2.6a2.6 2.6 0 1 1-2.5-2.6z"/></svg>`,
    paypal: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 20l2-14h6a3.5 3.5 0 0 1 0 7H8.2"/><path d="M10.5 20l1.4-9.5h4.8a3.2 3.2 0 0 1 0 6.4h-5.6" opacity=".65"/></svg>`,
    ozon: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.6" aria-hidden="true"><circle cx="12" cy="12" r="7.5"/></svg>`,
    wb: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 7.5l2.2 9 2.6-6.5 2.6 6.5 2.2-9"/><path d="M15.2 7.5h3.2a2 2 0 0 1 0 4h-3.2m0 0h3.6a2.2 2.2 0 0 1 0 4.5h-3.6V7.5"/></svg>`,
    avito: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><circle cx="8" cy="15.5" r="4"/><circle cx="16.5" cy="9" r="4.5" opacity=".82"/><circle cx="16" cy="17.2" r="2.6" opacity=".68"/><circle cx="8.2" cy="7.5" r="2.2" opacity=".55"/></svg>`,
    okru: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="7.5" r="3.4"/><path d="M7.5 13.5c2.6 1.8 6.4 1.8 9 0M12 14.8L8.2 20M12 14.8l3.8 5.2"/></svg>`,
    hhru: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9.5" stroke-width="1.6"/><path d="M7.8 8v8M7.8 12.2c1.2-1.4 3.4-1.2 3.4 1V16M13.5 8v8m0-3.8c1.2-1.4 3.4-1.2 3.4 1V16"/></svg>`,
    magnit: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 18V6.5l7 7 7-7V18"/></svg>`,
    pyaterochka: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9" stroke-width="1.7"/><path d="M15 7.5H9.8l-.6 4.2c2.8-1 5.8.2 5.8 2.8 0 1.8-1.4 3-3.4 3-1.3 0-2.4-.5-3-1.3"/></svg>`,
    rustore: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3.5" y="3.5" width="17" height="17" rx="4.5"/><path d="M8.5 16.5v-9h4a2.4 2.4 0 0 1 0 4.8h-4m3.4 0l3.1 4.2"/></svg>`,
    soundcloud: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" aria-hidden="true"><path d="M3 16v-2M6 16v-4.5M9 16v-6"/><path d="M12 16.5h6.5a3 3 0 0 0 .3-6 4.2 4.2 0 0 0-6.8-2.6V16.5z"/></svg>`,
    tidal: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><polygon points="6 7 9 10 6 13 3 10"/><polygon points="12 7 15 10 12 13 9 10"/><polygon points="18 7 21 10 18 13 15 10"/><polygon points="12 13 15 16 12 19 9 16"/></svg>`,
    deezer: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><path d="M4 18h3M9 18h3M14 18h3M19 18h2M4 14h3M9 14h3M14 14h3M19 14h2M9 10h3M14 10h3M19 10h2M14 6h3"/></svg>`,
    kick: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M4.5 3h5.2v5.4h2.5V6h2.6V3H20v6.2h-2.5v2.6h-2.4v.4h2.4v2.6H20V21h-5.2v-3h-2.6v-2.4H9.7V21H4.5V3z"/></svg>`,
    vimeo: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M21.4 7.3c-.1 2-1.5 4.8-4.2 8.2-2.8 3.6-5.2 5.4-7.1 5.4-1.2 0-2.2-1.1-3-3.3L5.4 11.7c-.6-2.2-1.3-3.3-2-3.3-.2 0-.7.3-1.7 1L.7 8c1.1-.9 2.1-1.9 3.2-2.8 1.4-1.2 2.5-1.9 3.2-2 1.7-.2 2.7 1 3.1 3.5.4 2.7.7 4.4.9 5 .5 2.2 1 3.3 1.6 3.3.5 0 1.2-.8 2.1-2.3.9-1.5 1.4-2.7 1.5-3.5.1-1.3-.4-1.9-1.5-1.9-.5 0-1.1.1-1.7.4 1.1-3.6 3.2-5.4 6.4-5.3 2.3.1 3.4 1.6 3.2 4.9z"/></svg>`,
    crunchyroll: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M18.2 12a6.2 6.2 0 1 1-4-5.8 3.2 3.2 0 1 0 3.7 4.6" fill="currentColor" stroke="none"/></svg>`,
    kinopoisk: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="4" stroke-width="1.8"/><path d="M8.5 7v10M8.5 12l7-5M8.5 12l7 5"/></svg>`,
    slack: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" aria-hidden="true"><line x1="9" y1="4" x2="9" y2="20"/><line x1="15" y1="4" x2="15" y2="20"/><line x1="4" y1="9" x2="20" y2="9"/><line x1="4" y1="15" x2="20" y2="15"/></svg>`,
    zoom: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><rect x="2.5" y="6" width="13.5" height="12" rx="3"/><polygon points="16 10.5 21.5 7.5 21.5 16.5 16 13.5"/></svg>`,
    viber: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="3" width="16" height="15" rx="5"/><path d="M8.5 18L7 21.5l4-3.5M10.5 8.5c0 2.6 1.9 4.5 4.5 4.5M12.8 7.8a3.2 3.2 0 0 1 2.4 2.4"/></svg>`,
    speedtest: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4.2 17.5a9 9 0 1 1 15.6 0"/><line x1="12" y1="14" x2="16.5" y2="9.5"/><circle cx="12" cy="14" r="1.4" fill="currentColor" stroke="none"/></svg>`,
    canva: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M15.2 9.4a4 4 0 1 0 .2 5.4"/></svg>`,
    boosty: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="13 2.5 5.5 13.5 11.5 13.5 10.5 21.5 18.5 10.5 12.5 10.5"/></svg>`,
    patreon: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><rect x="4" y="4" width="3.6" height="16" rx="1"/><circle cx="14.5" cy="9.8" r="5.5"/></svg>`,
    onlyfans: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" aria-hidden="true"><circle cx="9.2" cy="12" r="5"/><path d="M15.8 17V7.5h4.2M15.8 12h3.4"/></svg>`,
    badge: (txt, fs = 8) => `<svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true"><rect x="2" y="4" width="20" height="16" rx="4" fill="none" stroke="currentColor" stroke-width="1.8"/><text x="12" y="15" text-anchor="middle" font-family="system-ui,sans-serif" font-weight="800" font-size="${fs}" fill="currentColor">${txt}</text></svg>`,
    vk: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12.785 16.241s.288-.032.436-.194c.136-.148.132-.427.132-.427s-.02-1.304.587-1.496c.596-.19 1.362 1.259 2.174 1.815.613.42 1.08.328 1.08.328l2.17-.03s1.135-.07.597-.964c-.044-.073-.314-.662-1.618-1.872-1.366-1.268-1.183-1.063.462-3.256.999-1.332 1.399-2.145 1.274-2.494-.12-.332-.855-.244-.855-.244l-2.443.015s-.181-.025-.316.056c-.132.079-.217.263-.217.263s-.387 1.032-.903 1.91c-1.088 1.852-1.524 1.95-1.702 1.835-.414-.268-.311-1.076-.311-1.65 0-1.793.272-2.541-.529-2.735-.266-.064-.461-.107-1.14-.114-.872-.009-1.61.003-2.027.207-.278.136-.492.44-.362.457.162.022.528.099.722.363.25.341.241 1.107.241 1.107s.144 2.111-.336 2.373c-.33.18-.782-.187-1.753-1.868-.497-.86-.872-1.81-.872-1.81s-.072-.177-.202-.272c-.157-.115-.376-.151-.376-.151l-2.323.015s-.349.01-.477.162c-.114.135-.009.413-.009.413s1.82 4.258 3.881 6.404c1.89 1.969 4.035 1.839 4.035 1.839z"/></svg>`,
    cart: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="9" cy="20" r="1.5"/><circle cx="17" cy="20" r="1.5"/><path d="M3 4h2l2.4 11h11l2-7.5H6"/></svg>`,
    store: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 2L3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4z"/><line x1="3" y1="6" x2="21" y2="6"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>`,
    food: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2L3 20l9-3 9 3L12 2z"/><circle cx="11" cy="12" r="1" fill="currentColor" stroke="none"/><circle cx="14" cy="14" r="1" fill="currentColor" stroke="none"/></svg>`,
    video: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="5" width="18" height="14" rx="3"/><polygon points="10 9 16 12 10 15 10 9" fill="currentColor" stroke="none"/></svg>`,
    carrier: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4.9 19.1C1 15.2 1 8.8 4.9 4.9M7.8 16.2c-2.3-2.3-2.3-6.1 0-8.5M19.1 4.9c3.9 3.9 3.9 10.3 0 14.2M16.2 7.8c2.3 2.3 2.3 6.1 0 8.5"/><circle cx="12" cy="12" r="2" fill="currentColor" stroke="none"/></svg>`,
    gov: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><path d="M9 12h6M12 9v6"/></svg>`,
    chat: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>`,
    art: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="3"/><circle cx="8.5" cy="8.5" r="1.5"/><polyline points="21 15 16 10 5 21"/></svg>`,
    pixiv: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7.5 20.5V5.5a9.2 9.2 0 0 1 6.2-1.8c3.6 0 6.3 2.3 6.3 5.7 0 3.5-2.8 5.9-6.5 5.9-2.2 0-4.2-.8-5.5-2"/><path d="M5.5 7.5c.7-.8 1.3-1.5 2-2M5.5 20.5h4.2"/></svg>`,
    habr: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="4" stroke-width="1.8"/><path d="M8.5 7.5v9M15.5 7.5v9M8.5 12h7"/></svg>`,
    pornhub: `<svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true"><rect x="2" y="4.5" width="20" height="15" rx="3.5" fill="currentColor"/><path d="M7.2 15.8V8.2h2.7a2.2 2.2 0 0 1 0 4.4H7.2M13.6 8.2v7.6M13.6 11.9h3.2M16.8 8.2v7.6" fill="none" stroke="#0b0b12" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    funpay: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="4"/><path d="M8.5 16V8.5h6M8.5 12h4.5"/></svg>`,
    proton: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="5" width="18" height="14" rx="3"/><path d="M3.5 7l8.5 6.2L20.5 7"/></svg>`,
    copilot: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7.5 17.5C5 17.5 3.5 15.6 4 13l1.2-4.8C5.8 6 7.5 4.8 9.6 4.8c2.4 0 3.7 1.8 4.4 4.2l1 3.2c.6 2 1.6 3.3 3.2 3.3"/><path d="M16.5 6.5C19 6.5 20.5 8.4 20 11l-1.2 4.8c-.6 2.2-2.3 3.4-4.4 3.4-2.4 0-3.7-1.8-4.4-4.2l-1-3.2"/></svg>`,
    notebooklm: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="3.5" width="16" height="17" rx="3"/><path d="M8 14.5a4 4 0 0 1 8 0M10 14.5a2 2 0 0 1 4 0"/><circle cx="12" cy="8.5" r="1.2" fill="currentColor" stroke="none"/></svg>`,
    gdrive: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><polygon points="8.5 3.5 15.5 3.5 21.5 14 18 20 6 20 2.5 14"/><line x1="8.5" y1="3.5" x2="15" y2="14.5"/><line x1="2.5" y1="14" x2="21.5" y2="14"/></svg>`,
    gmail: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="5" width="18" height="14" rx="2.5"/><path d="M3.5 6.5l8.5 6.5 8.5-6.5"/></svg>`,
    gphotos: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linejoin="round" aria-hidden="true"><path d="M12 12V4a4 4 0 0 1 4 4v4h-4z"/><path d="M12 12h8a4 4 0 0 1-4 4h-4v-4z"/><path d="M12 12v8a4 4 0 0 1-4-4v-4h4z"/><path d="M12 12H4a4 4 0 0 1 4-4h4v4z"/></svg>`,
    vkvideo: `<svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true"><rect x="2.5" y="4.5" width="19" height="15" rx="4.5" fill="currentColor"/><polygon points="10 8.5 16.5 12 10 15.5" fill="#0b0b12"/></svg>`,
    rutube: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3.5" width="18" height="17" rx="4" stroke-width="1.8"/><path d="M8.5 16.5v-9h4.6a2.7 2.7 0 0 1 0 5.4H8.5M12.5 12.9l3.3 3.6"/><circle cx="17.8" cy="6.8" r="1.2" fill="currentColor" stroke="none"/></svg>`,
    torrent: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 10l5 5 5-5"/><path d="M12 15V3"/><path d="M5 19h14"/></svg>`,
    adblock: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><line x1="8.5" y1="8.5" x2="15.5" y2="15.5"/></svg>`,
    reddit: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="13.5" r="7"/><circle cx="9.5" cy="13" r="1" fill="currentColor" stroke="none"/><circle cx="14.5" cy="13" r="1" fill="currentColor" stroke="none"/><path d="M9.5 16.5c1.5 1 3.5 1 5 0M12 6.5l2-3.5 3 1"/><circle cx="18" cy="4.5" r="1.2"/></svg>`,
    wiki: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 6l4 12 3-9 3 9 4-12M19 6l2 0M1 6l4 0"/></svg>`,
    map: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 21s-6-5.2-6-10a6 6 0 1 1 12 0c0 4.8-6 10-6 10z"/><circle cx="12" cy="11" r="2"/></svg>`,
    microsoft: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><rect x="3" y="3" width="8.5" height="8.5" rx="1"/><rect x="12.5" y="3" width="8.5" height="8.5" rx="1"/><rect x="3" y="12.5" width="8.5" height="8.5" rx="1"/><rect x="12.5" y="12.5" width="8.5" height="8.5" rx="1"/></svg>`,
    clock: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><polyline points="12 7 12 12 15 15"/></svg>`,
    tunnel: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/></svg>`,
    bell: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9"/><path d="M13.73 21a2 2 0 0 1-3.46 0"/></svg>`,
    playstore: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4.5 3.5l15 8.5-15 8.5V3.5z"/><path d="M4.5 3.5L14 12l-9.5 8.5M14 12l5.5 0"/></svg>`,
    bluearchive: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="7.5"/><line x1="12" y1="2.2" x2="12" y2="6.2"/><line x1="12" y1="17.8" x2="12" y2="21.8"/><line x1="2.2" y1="12" x2="6.2" y2="12"/><line x1="17.8" y1="12" x2="21.8" y2="12"/><circle cx="12" cy="12" r="1.8" fill="currentColor" stroke="none"/></svg>`,
    endfield: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="12 2.5 21 12 12 21.5 3 12"/><polygon points="12 7.5 16.5 12 12 16.5 7.5 12" fill="currentColor" stroke="none"/></svg>`,
    roblox: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path fill-rule="evenodd" d="M6.4 2.5L21.5 6.4 17.6 21.5 2.5 17.6 6.4 2.5zm4.6 7.1l-.9 3.6 3.6.9.9-3.6-3.6-.9z"/></svg>`,
    genshin: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.2c.9 5 3.8 7.9 8.8 9.8-5 1.9-7.9 4.8-8.8 9.8-.9-5-3.8-7.9-8.8-9.8 5-1.9 7.9-4.8 8.8-9.8z"/><polygon points="12 8.2 15.8 12 12 15.8 8.2 12" fill="currentColor" stroke="none"/></svg>`,
    hsr: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3l1.9 5.4L19.5 10l-5.6 1.6L12 17l-1.9-5.4L4.5 10l5.6-1.6L12 3z" fill="currentColor" stroke="none"/><path d="M3.5 18.5c3.8 2.4 13.2 1.2 17-4.5"/></svg>`,
    zzz: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="4" stroke-width="1.8"/><path d="M7.5 8.5h9l-9 7h9"/></svg>`,
    minecraft: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><rect x="3.5" y="3.5" width="17" height="17" rx="2.5"/><rect x="7" y="7.5" width="3.2" height="3.2" fill="currentColor" stroke="none"/><rect x="13.8" y="7.5" width="3.2" height="3.2" fill="currentColor" stroke="none"/><path d="M10.2 11.5h3.6v2.2h1.6v3.3h-1.8v-1.6h-3.2V17H8.6v-3.3h1.6v-2.2z" fill="currentColor" stroke="none"/></svg>`,
    nte: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M18.2 12c0 2.2-1.7 3.8-3.8 3.8-2.6 0-4.2-7.6-6.8-7.6-2.1 0-3.8 1.6-3.8 3.8s1.7 3.8 3.8 3.8c2.6 0 4.2-7.6 6.8-7.6 2.1 0 3.8 1.6 3.8 3.8z"/></svg>`,
    wuwa: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 13c2.5-4.5 4.5-4.5 6 0s3.5 4.5 6 0 3.5-4.5 6 0"/><path d="M3 17.5c3-2 6 2 9 0s6 2 9 0" stroke-width="1.5" opacity=".7"/></svg>`,
    arknights: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="12 3 20.5 19.5 15.5 19.5 12 12.2 8.5 19.5 3.5 19.5"/><line x1="7" y1="15.8" x2="17" y2="15.8"/></svg>`,
    crosshair: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="7.5"/><line x1="12" y1="2.5" x2="12" y2="6.5"/><line x1="12" y1="17.5" x2="12" y2="21.5"/><line x1="2.5" y1="12" x2="6.5" y2="12"/><line x1="17.5" y1="12" x2="21.5" y2="12"/><circle cx="12" cy="12" r="1.4" fill="currentColor" stroke="none"/></svg>`,
    crown: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 18l1.8-10 4.5 4L12 6l2.7 6 4.5-4L21 18H3z"/></svg>`,
    star: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><polygon points="12 2.8 14.9 8.8 21.5 9.7 16.7 14.3 17.8 20.9 12 17.8 6.2 20.9 7.3 14.3 2.5 9.7 9.1 8.8"/></svg>`,
    hourglass: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 3h12M6 21h12M7.5 3c0 4.5 9 4.5 9 9s-9 4.5-9 9M16.5 3c0 4.5-9 4.5-9 9s9 4.5 9 9"/></svg>`,
    flame: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5c2.5 3.5 6.5 6 6.5 11.2a6.5 6.5 0 0 1-13 0c0-3 1.7-5.5 3.2-7.1.2 1.8 1.4 3 1.4 3s1.2-3.4 1.9-7.1z"/></svg>`,
    globe: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3.6 9h16.8M3.6 15h16.8M12 3a13 13 0 0 1 0 18M12 3a13 13 0 0 0 0 18"/></svg>`
  };

  // Order matters: more specific endpoints (e.g. AI on googleapis, WhatsApp on .net) before generic Google/RU!
  const SERVICES = [
    { key: "openai", label: "ChatGPT", svg: SVGS.openai, color: "#10b981", re: /openai\.com|chatgpt\.com|oaistatic|oaiusercontent/i },
    { key: "claude", label: "Claude", svg: SVGS.claude, color: "#f97316", re: /anthropic\.com|claude\.ai/i },
    { key: "notebooklm", label: "NotebookLM", svg: SVGS.notebooklm, color: "#34d399", re: /notebooklm/i },
    { key: "copilot", label: "Copilot", svg: SVGS.copilot, color: "#38bdf8", re: /copilot\.(microsoft|cloud\.microsoft)|sydney\.bing\.com/i },
    { key: "gemini", label: "Gemini", svg: SVGS.gemini, color: "#38bdf8", re: /gemini\.google|generativelanguage|aicode\.googleapis|daily-cloudcode-pa|robinfrontend-pa|antigravity|ai\.google/i },
    { key: "perplexity", label: "Perplexity", svg: SVGS.perplexity, color: "#2dd4bf", re: /perplexity\.ai|pplx\.ai/i },
    { key: "deepseek", label: "DeepSeek", svg: SVGS.deepseek, color: "#60a5fa", re: /deepseek\.com/i },
    { key: "grok", label: "Grok", svg: SVGS.grok, color: "#e2e8f0", re: /grok\.com|x\.ai/i },
    { key: "ai", label: "AI", svg: SVGS.ai, color: "#2dd4bf", re: /cursor\.sh|cursor\.com|mistral\.ai|cohere\.ai|huggingface\.co|openrouter\.ai/i },
    { key: "telegram", label: "Telegram", svg: SVGS.telegram, color: "#38bdf8", re: /telegram|t\.me|tdesktop|telegra\.ph/i },
    { key: "youtube", label: "YouTube", svg: SVGS.youtube, color: "#f43f5e", re: /youtube|youtu\.be|googlevideo|ytimg|ggpht/i },
    { key: "whatsapp", label: "WhatsApp", svg: SVGS.whatsapp, color: "#25d366", re: /whatsapp\.(com|net)|wa\.me/i },
    { key: "spotify", label: "Spotify", svg: SVGS.spotify, color: "#22c55e", re: /spotify|scdn\.co/i },
    { key: "netflix", label: "Netflix", svg: SVGS.netflix, color: "#ef4444", re: /netflix|nflx/i },
    { key: "roblox", label: "Roblox", svg: SVGS.roblox, color: "#f87171", re: /roblox|rbxcdn|arkoselabs/i },
    { key: "genshin", label: "Genshin", svg: SVGS.genshin, color: "#7dd3fc", re: /genshin|yuanshen|ys\.mihoyo|hk4e/i },
    { key: "hsr", label: "Star Rail", svg: SVGS.hsr, color: "#c084fc", re: /starrail|hkrpg/i },
    { key: "zzz", label: "ZZZ", svg: SVGS.zzz, color: "#facc15", re: /zenless|nap-os/i },
    { key: "minecraft", label: "Minecraft", svg: SVGS.minecraft, color: "#4ade80", re: /minecraft|mojang\.com/i },
    { key: "nte", label: "NTE", svg: SVGS.nte, color: "#f472b6", re: /neverness|hottagames/i },
    { key: "wuwa", label: "Wuthering Waves", svg: SVGS.wuwa, color: "#e2e8f0", re: /wutheringwaves|kurogame/i },
    { key: "arknights", label: "Arknights", svg: SVGS.arknights, color: "#94a3b8", re: /arknights|yostar/i },
    { key: "nikke", label: "NIKKE", svg: SVGS.crosshair, color: "#fb7185", re: /nikke-en|nikke\.com/i },
    { key: "r1999", label: "Reverse: 1999", svg: SVGS.hourglass, color: "#fbbf24", re: /reverse1999|bluepoch/i },
    { key: "fgo", label: "FGO", svg: SVGS.gov, color: "#60a5fa", re: /fategrandorder|fate-go/i },
    { key: "brawlstars", label: "Brawl Stars", svg: SVGS.star, color: "#facc15", re: /brawlstars/i },
    { key: "clashroyale", label: "Clash Royale", svg: SVGS.crown, color: "#38bdf8", re: /clashroyale/i },
    { key: "clashofclans", label: "Clash of Clans", svg: SVGS.crown, color: "#fb923c", re: /clashofclans/i },
    { key: "pubg", label: "PUBG Mobile", svg: SVGS.crosshair, color: "#f59e0b", re: /pubgmobile|igamecj/i },
    { key: "codm", label: "CoD Mobile", svg: SVGS.crosshair, color: "#cbd5e1", re: /callofduty/i },
    { key: "standoff2", label: "Standoff 2", svg: SVGS.crosshair, color: "#ef4444", re: /standoff2|axlebolt/i },
    { key: "freefire", label: "Free Fire", svg: SVGS.flame, color: "#f97316", re: /freefire|garena/i },
    { key: "mlbb", label: "MLBB", svg: SVGS.game, color: "#60a5fa", re: /mobilelegends|moonton/i },
    { key: "wildrift", label: "Wild Rift", svg: SVGS.game, color: "#38bdf8", re: /wildrift|riotgames/i },
    { key: "hok", label: "Honor of Kings", svg: SVGS.crown, color: "#facc15", re: /honorofkings/i },
    { key: "bluearchive", label: "Blue Archive", svg: SVGS.bluearchive, color: "#38bdf8", re: /bluearchive|nexon\.com/i },
    { key: "endfield", label: "Endfield", svg: SVGS.endfield, color: "#facc15", re: /endfield\.gryphline|gryphline\.com/i },
    { key: "steam", label: "Steam", svg: SVGS.steam, color: "#60a5fa", re: /steam|steampowered|steamcommunity/i },
    { key: "epicgames", label: "Epic Games", svg: SVGS.epicgames, color: "#e2e8f0", re: /epicgames\.com|unrealengine\.com/i },
    { key: "battlenet", label: "Battle.net", svg: SVGS.battlenet, color: "#00aeff", re: /battle\.net|blizzard\.com/i },
    { key: "ea", label: "EA", svg: SVGS.ea, color: "#ff4747", re: /(^|[\s.])ea\.com(\s|$)|origin\.com/i },
    { key: "ubisoft", label: "Ubisoft", svg: SVGS.ubisoft, color: "#60a5fa", re: /ubisoft\.com|ubi\.com/i },
    { key: "playstation", label: "PlayStation", svg: SVGS.playstation, color: "#0070d1", re: /playstation\.(com|net)|sonyentertainmentnetwork\.com/i },
    { key: "xbox", label: "Xbox", svg: SVGS.xbox, color: "#22c55e", re: /xbox\.(com|net)|xboxlive\.com|xboxservices\.com/i },
    { key: "nintendo", label: "Nintendo", svg: SVGS.nintendo, color: "#e60012", re: /nintendo\.(com|net|co\.jp)/i },
    { key: "discord", label: "Discord", svg: SVGS.discord, color: "#818cf8", re: /discord|discordapp/i },
    { key: "threads", label: "Threads", svg: SVGS.threads, color: "#e2e8f0", re: /threads\.(net|com)/i },
    { key: "facebook", label: "Facebook", svg: SVGS.facebook, color: "#1877f2", re: /facebook\.(com|net)|fb\.com|fbcdn\.net|messenger\.com/i },
    { key: "instagram", label: "Instagram", svg: SVGS.instagram, color: "#ec4899", re: /instagram|cdninstagram/i },
    { key: "signal", label: "Signal", svg: SVGS.signal, color: "#3a76f0", re: /signal\.org|whispersystems\.org/i },
    { key: "viber", label: "Viber", svg: SVGS.viber, color: "#7360f2", re: /viber\.com/i },
    { key: "element", label: "Matrix", svg: SVGS.badge("MX", 8.5), color: "#0dbd8b", re: /matrix\.org|element\.io/i },
    { key: "slack", label: "Slack", svg: SVGS.slack, color: "#e01e5a", re: /slack\.com|slack-edge\.com|slack-msgs\.com/i },
    { key: "teams", label: "Teams", svg: SVGS.badge("T", 10.5), color: "#6264a7", re: /teams\.(microsoft|live)\.com/i },
    { key: "zoom", label: "Zoom", svg: SVGS.zoom, color: "#2d8cff", re: /zoom\.(us|com)|zoomgov\.com/i },
    { key: "wechat", label: "WeChat", svg: SVGS.badge("WX", 8), color: "#07c160", re: /wechat\.com|weixin\.qq\.com/i },
    { key: "line", label: "LINE", svg: SVGS.badge("LN", 8), color: "#06c755", re: /(^|[\s.])line\.me(\s|$)|line-scdn\.net/i },
    { key: "bluesky", label: "Bluesky", svg: SVGS.bluesky, color: "#0085ff", re: /bsky\.(app|social|network)/i },
    { key: "pinterest", label: "Pinterest", svg: SVGS.pinterest, color: "#e60023", re: /pinterest\.|pinimg\.com/i },
    { key: "snapchat", label: "Snapchat", svg: SVGS.snapchat, color: "#fffc00", re: /snapchat\.com|(^|[\s.])snap\.com(\s|$)|sc-cdn\.net/i },
    { key: "linkedin", label: "LinkedIn", svg: SVGS.linkedin, color: "#0a66c2", re: /linkedin\.com|licdn\.com/i },
    { key: "tumblr", label: "Tumblr", svg: SVGS.badge("t", 11.5), color: "#60a5fa", re: /tumblr\.com|txmblr\.com/i },
    { key: "mastodon", label: "Mastodon", svg: SVGS.badge("M", 10.5), color: "#6364ff", re: /mastodon\.social|mstdn\.social/i },
    { key: "tiktok", label: "TikTok", svg: SVGS.tiktok, color: "#f472b6", re: /tiktok|musical\.ly|byteoversea|tiktokcdn/i },
    { key: "twitch", label: "Twitch", svg: SVGS.twitch, color: "#a855f7", re: /twitch|ttvnw/i },
    { key: "pixiv", label: "Pixiv", svg: SVGS.pixiv, color: "#0ea5e9", re: /pixiv\.net|pximg\.net/i },
    { key: "habr", label: "Habr", svg: SVGS.habr, color: "#77a2b6", re: /habr\.com|habr\.ru|habrastorage\.org/i },
    { key: "pornhub", label: "Pornhub", svg: SVGS.pornhub, color: "#ff9900", re: /pornhub\.com|phncdn\.com|phprcdn\.com/i },
    { key: "xvideos", label: "XVideos", svg: SVGS.badge("XV", 8.5), color: "#ef4444", re: /xvideos\.(com|red)|xv-cdn\.net/i },
    { key: "xnxx", label: "XNXX", svg: SVGS.badge("XX", 8.5), color: "#3b82f6", re: /xnxx\.(com|tv)|xnxx-cdn\.com/i },
    { key: "xhamster", label: "xHamster", svg: SVGS.badge("xH", 8.5), color: "#f43f5e", re: /xhamster\.(com|desi|one)|xhcdn\.com/i },
    { key: "onlyfans", label: "OnlyFans", svg: SVGS.onlyfans, color: "#00aff0", re: /onlyfans\.com|onlyfans\.cdn/i },
    { key: "chaturbate", label: "Chaturbate", svg: SVGS.badge("CB", 8.5), color: "#fb923c", re: /chaturbate\.com|highwebmedia\.com/i },
    { key: "stripchat", label: "Stripchat", svg: SVGS.badge("SC", 8.5), color: "#f43f5e", re: /stripchat\.com|strpst\.com/i },
    { key: "redtube", label: "RedTube", svg: SVGS.badge("RT", 8.5), color: "#ef4444", re: /redtube\.com|rdtcdn\.com/i },
    { key: "youporn", label: "YouPorn", svg: SVGS.badge("YP", 8.5), color: "#ec4899", re: /youporn\.com|ypncdn\.com/i },
    { key: "spankbang", label: "SpankBang", svg: SVGS.badge("SB", 8.5), color: "#facc15", re: /spankbang\.com|sb-cd\.com/i },
    { key: "eporner", label: "Eporner", svg: SVGS.badge("EP", 8.5), color: "#ef4444", re: /eporner\.com/i },
    { key: "funpay", label: "FunPay", svg: SVGS.funpay, color: "#38bdf8", re: /funpay\.(com|ru)/i },
    { key: "donationalerts", label: "DonationAlerts", svg: SVGS.bell, color: "#f59e0b", re: /donationalerts\.(com|ru)|dalink\.to/i },
    { key: "yoomoney", label: "ЮMoney", svg: SVGS.badge("ЮM", 7.8), color: "#8b5cf6", re: /yoomoney\.ru|yookassa\.ru/i },
    { key: "boosty", label: "Boosty", svg: SVGS.boosty, color: "#f15f2c", re: /boosty\.to/i },
    { key: "patreon", label: "Patreon", svg: SVGS.patreon, color: "#ff424d", re: /patreon\.com|patreonusercontent\.com/i },
    { key: "paypal", label: "PayPal", svg: SVGS.paypal, color: "#0070ba", re: /paypal\.com|paypalobjects\.com/i },
    { key: "proton", label: "Proton Mail", svg: SVGS.proton, color: "#a78bfa", re: /proton\.me|protonmail\.(com|ch)|(^|[\s.])pm\.me(\s|$)/i },
    { key: "github", label: "GitHub", svg: SVGS.github, color: "#cbd5e1", re: /github|githubusercontent/i },
    { key: "gitlab", label: "GitLab", svg: SVGS.gitlab, color: "#fc6d26", re: /gitlab\.com|gitlab-static\.net/i },
    { key: "docker", label: "Docker", svg: SVGS.docker, color: "#2496ed", re: /docker\.(io|com)/i },
    { key: "npm", label: "npm", svg: SVGS.badge("npm", 6.8), color: "#cb3837", re: /npmjs\.(org|com)/i },
    { key: "pypi", label: "PyPI", svg: SVGS.badge("PY", 8.5), color: "#3776ab", re: /pypi\.org|pythonhosted\.org/i },
    { key: "fdroid", label: "F-Droid", svg: SVGS.badge("FD", 8.5), color: "#1976d2", re: /f-droid\.org/i },
    { key: "apkmirror", label: "APKMirror", svg: SVGS.badge("APK", 6.8), color: "#ff8b14", re: /apkmirror\.com/i },
    { key: "dropbox", label: "Dropbox", svg: SVGS.dropbox, color: "#0061ff", re: /dropbox\.com|dropboxstatic\.com/i },
    { key: "mega", label: "MEGA", svg: SVGS.mega, color: "#d9272e", re: /mega\.(nz|co\.nz|io)/i },
    { key: "notion", label: "Notion", svg: SVGS.notion, color: "#e2e8f0", re: /notion\.(so|site)/i },
    { key: "figma", label: "Figma", svg: SVGS.figma, color: "#a259ff", re: /figma\.com/i },
    { key: "canva", label: "Canva", svg: SVGS.canva, color: "#00c4cc", re: /canva\.com/i },
    { key: "atlassian", label: "Atlassian", svg: SVGS.badge("AT", 8.5), color: "#2684ff", re: /atlassian\.(net|com)|trello\.com/i },
    { key: "speedtest", label: "Speedtest", svg: SVGS.speedtest, color: "#38bdf8", re: /speedtest\.net|ookla\.com/i },
    { key: "reddit", label: "Reddit", svg: SVGS.reddit, color: "#fb923c", re: /reddit\.com|redd\.it|redditstatic|redditmedia/i },
    { key: "wiki", label: "Wikipedia", svg: SVGS.wiki, color: "#e2e8f0", re: /wikipedia\.org|wikimedia\.org/i },
    { key: "onedrive", label: "OneDrive", svg: SVGS.cloud, color: "#0078d4", re: /onedrive\.(live\.)?com|1drv\.com|sharepoint\.com/i },
    { key: "microsoft", label: "Microsoft", svg: SVGS.microsoft, color: "#38bdf8", re: /microsoft\.com|windows\.(com|net)|live\.com|office\.(com|net)|msftconnecttest|msftncsi|bing\.com/i },
    { key: "2gis", label: "2ГИС", svg: SVGS.map, color: "#4ade80", re: /2gis\.(ru|com|kz)/i },
    { key: "x", label: "X", svg: SVGS.x, color: "#e2e8f0", re: /(^|[\s.])(x\.com|twitter\.com|twimg\.com)(\s|$)/i },
    { key: "cloudflare", label: "Cloudflare", svg: SVGS.cloudflare, color: "#fb923c", re: /cloudflare|1\.1\.1\.1/i },
    { key: "applemusic", label: "Apple Music", svg: SVGS.note, color: "#fa2d48", re: /music\.apple\.com|itunes\.apple\.com/i },
    { key: "soundcloud", label: "SoundCloud", svg: SVGS.soundcloud, color: "#ff5500", re: /soundcloud\.com|sndcdn\.com/i },
    { key: "deezer", label: "Deezer", svg: SVGS.deezer, color: "#a855f7", re: /deezer\.com|dzcdn\.net/i },
    { key: "tidal", label: "Tidal", svg: SVGS.tidal, color: "#e2e8f0", re: /tidal\.com/i },
    { key: "zvuk", label: "Звук", svg: SVGS.badge("ЗВ", 7.8), color: "#38bdf8", re: /zvuk\.com|sber-zvuk/i },
    { key: "mtsmusic", label: "МТС Музыка", svg: SVGS.badge("МТС", 6.2), color: "#ef4444", re: /music\.mts\.ru/i },
    { key: "kick", label: "Kick", svg: SVGS.kick, color: "#53fc18", re: /kick\.com/i },
    { key: "vimeo", label: "Vimeo", svg: SVGS.vimeo, color: "#38bdf8", re: /vimeo\.com|vimeocdn\.com/i },
    { key: "crunchyroll", label: "Crunchyroll", svg: SVGS.crunchyroll, color: "#f47521", re: /crunchyroll\.com|vrv\.co/i },
    { key: "disneyplus", label: "Disney+", svg: SVGS.badge("D+", 9), color: "#3b82f6", re: /disneyplus\.com|bamgrid\.com/i },
    { key: "maxhbo", label: "Max", svg: SVGS.badge("MAX", 6.4), color: "#60a5fa", re: /(^|[\s.])max\.com(\s|$)|hbomax\.com/i },
    { key: "primevideo", label: "Prime Video", svg: SVGS.badge("PV", 8.5), color: "#00a8e1", re: /primevideo\.com|aiv-cdn\.net/i },
    { key: "bilibili", label: "Bilibili", svg: SVGS.badge("BL", 8.5), color: "#fb7299", re: /bilibili\.com|biliapi\.net|bilivideo\.com/i },
    { key: "ivi", label: "Иви", svg: SVGS.badge("ivi", 8.5), color: "#ea003d", re: /ivi\.ru|iviru\.cdnvideo/i },
    { key: "okko", label: "Okko", svg: SVGS.badge("okko", 6), color: "#8b5cf6", re: /okko\.tv|okkoapi\.tv/i },
    { key: "wink", label: "Wink", svg: SVGS.badge("WK", 8), color: "#ff5a1f", re: /wink\.ru/i },
    { key: "kion", label: "Kion", svg: SVGS.badge("KN", 8), color: "#ef4444", re: /kion\.ru/i },
    { key: "premier", label: "Premier", svg: SVGS.badge("PR", 8), color: "#facc15", re: /premier\.one/i },
    { key: "startru", label: "START", svg: SVGS.badge("ST", 8), color: "#f43f5e", re: /(^|[\s.])start\.ru(\s|$)/i },
    { key: "amediateka", label: "Amediateka", svg: SVGS.badge("AM", 7.8), color: "#38bdf8", re: /amediateka\.ru/i },
    { key: "apple", label: "Apple", svg: SVGS.apple, color: "#d1d5db", re: /apple\.com|icloud\.com|mzstatic/i },
    { key: "torrent", label: "Torrent", svg: SVGS.torrent, color: "#94a3b8", re: /tracker|bittorrent|announce/i },
    // Russian banks, retail, work-profile apps & services
    { key: "sber", label: "Сбер", svg: SVGS.sber, color: "#22c55e", re: /sberbank|sber\.ru|sberpay/i },
    { key: "tbank", label: "Т-Банк", svg: SVGS.tbank, color: "#facc15", re: /tbank\.ru|tinkoff|t-bank/i },
    { key: "vtb", label: "ВТБ", svg: SVGS.vtb, color: "#38bdf8", re: /vtb\.ru|vtb24/i },
    { key: "alfabank", label: "Альфа-Банк", svg: SVGS.alfabank, color: "#ef4444", re: /alfabank/i },
    { key: "gpb", label: "Газпромбанк", svg: SVGS.gpb, color: "#60a5fa", re: /gazprombank|gpb\.ru/i },
    { key: "sovcombank", label: "Совкомбанк", svg: SVGS.sovcombank, color: "#f43f5e", re: /sovcombank|halvacard/i },
    { key: "raiffeisen", label: "Райффайзен", svg: SVGS.raiffeisen, color: "#facc15", re: /raiffeisen/i },
    { key: "ozonbank", label: "Ozon Банк", svg: SVGS.ozonbank, color: "#3b82f6", re: /ozonbank|finance\.ozon\.ru/i },
    { key: "bank", label: "Банк РФ", svg: SVGS.bank, color: "#22c55e", re: /psbank|nspk\.ru|mironline|open\.ru/i },
    { key: "rustore", label: "RuStore", svg: SVGS.rustore, color: "#38bdf8", re: /rustore\.ru/i },
    { key: "magnit", label: "Магнит", svg: SVGS.magnit, color: "#ef4444", re: /magnit\.ru/i },
    { key: "pyaterochka", label: "Пятёрочка", svg: SVGS.pyaterochka, color: "#22c55e", re: /5ka\.ru|x5\.ru|pyaterochka/i },
    { key: "dodo", label: "Додо", svg: SVGS.food, color: "#fb923c", re: /dodopizza|dodois\.io/i },
    { key: "yalice", label: "Алиса", svg: SVGS.yalice, color: "#a855f7", re: /alice\.yandex|quasar\.yandex|uniproxy\.alice|dialogs\.yandex/i },
    { key: "ymusic", label: "Яндекс Музыка", svg: SVGS.note, color: "#facc15", re: /music\.yandex/i },
    { key: "kinopoisk", label: "Кинопоиск", svg: SVGS.kinopoisk, color: "#fb923c", re: /kinopoisk\.ru|api\.ott\.yandex/i },
    { key: "ygo", label: "Яндекс Go", svg: SVGS.car, color: "#facc15", re: /(taxi|go)\.yandex|tc\.mobile\.yandex/i },
    { key: "ymarket", label: "Яндекс Маркет", svg: SVGS.store, color: "#facc15", re: /market\.yandex|beru\.ru/i },
    { key: "ymaps", label: "Яндекс Карты", svg: SVGS.map, color: "#f43f5e", re: /(maps|api-maps|navi)\.yandex/i },
    { key: "yeda", label: "Яндекс Еда", svg: SVGS.food, color: "#facc15", re: /(eda|lavka)\.yandex|foodfox/i },
    { key: "ydisk", label: "Яндекс Диск", svg: SVGS.cloud, color: "#38bdf8", re: /(disk|cloud-api)\.yandex/i },
    { key: "ymail", label: "Яндекс Почта", svg: SVGS.gmail, color: "#ef4444", re: /(mail|imap|smtp)\.yandex/i },
    { key: "ypay", label: "Яндекс Пэй", svg: SVGS.ozonbank, color: "#facc15", re: /(pay|bank)\.yandex/i },
    { key: "yandex", label: "Яндекс", svg: SVGS.yandex, color: "#facc15", re: /yandex|ya\.ru|yastatic|dzen\.ru/i },
    { key: "vkmusic", label: "VK Музыка", svg: SVGS.note, color: "#3b82f6", re: /music\.vk\.(com|ru)|vkmusic/i },
    { key: "vkvideo", label: "VK Видео", svg: SVGS.vkvideo, color: "#3b82f6", re: /vkvideo\.ru/i },
    { key: "okru", label: "OK", svg: SVGS.okru, color: "#ee8208", re: /(^|[\s.])(ok\.ru|mycdn\.me)(\s|$)/i },
    { key: "vk", label: "VK", svg: SVGS.vk, color: "#3b82f6", re: /(^|[\s.])(vk\.com|vk\.ru|userapi\.com|mail\.ru)(\s|$)/i },
    { key: "max", label: "MAX", svg: SVGS.badge("MAX", 6.4), color: "#818cf8", re: /oneme\.ru|oneme\.app/i },
    { key: "rutube", label: "Rutube", svg: SVGS.rutube, color: "#f43f5e", re: /rutube\.ru|rutubelist\.ru/i },
    { key: "ozon", label: "Ozon", svg: SVGS.ozon, color: "#005bff", re: /ozon\.ru|ozone\.ru/i },
    { key: "wb", label: "Wildberries", svg: SVGS.wb, color: "#cb11ab", re: /wildberries\.ru|wb\.ru|wbbasket\.ru/i },
    { key: "avito", label: "Avito", svg: SVGS.avito, color: "#00aaff", re: /avito\.ru|avito\.st/i },
    { key: "samokat", label: "Самокат", svg: SVGS.badge("СМ", 7.8), color: "#ff335f", re: /samokat\.ru/i },
    { key: "kuper", label: "Купер", svg: SVGS.badge("КП", 7.8), color: "#22c55e", re: /kuper\.ru/i },
    { key: "vkusvill", label: "ВкусВилл", svg: SVGS.badge("ВВ", 7.8), color: "#22c55e", re: /vkusvill\.ru/i },
    { key: "lenta", label: "Лента", svg: SVGS.badge("ЛН", 7.8), color: "#3b82f6", re: /lenta\.com/i },
    { key: "dnsshop", label: "DNS", svg: SVGS.badge("DNS", 6.4), color: "#fb923c", re: /dns-shop\.ru/i },
    { key: "mvideo", label: "М.Видео", svg: SVGS.badge("МВ", 7.6), color: "#ef4444", re: /mvideo\.ru/i },
    { key: "citilink", label: "Ситилинк", svg: SVGS.badge("СТ", 7.8), color: "#fb923c", re: /citilink\.ru/i },
    { key: "cdek", label: "СДЭК", svg: SVGS.badge("CDK", 6.2), color: "#22c55e", re: /cdek\.ru/i },
    { key: "hhru", label: "hh.ru", svg: SVGS.hhru, color: "#ef4444", re: /(^|[\s.])hh\.ru(\s|$)/i },
    { key: "cian", label: "Циан", svg: SVGS.map, color: "#0468ff", re: /cian\.ru/i },
    { key: "autoru", label: "Auto.ru", svg: SVGS.car, color: "#ef4444", re: /auto\.ru/i },
    { key: "dromru", label: "Drom", svg: SVGS.car, color: "#f97316", re: /drom\.ru/i },
    { key: "aptekaru", label: "Apteka.ru", svg: SVGS.badge("AP", 8.2), color: "#22c55e", re: /apteka\.ru/i },
    { key: "gov", label: "Госуслуги", svg: SVGS.gov, color: "#60a5fa", re: /gosuslugi\.ru|gu-st\.ru|\.gov\.ru(\s|$)|fss\.ru|mos\.ru|nalog\.ru|gibdd\.ru|mvd\.ru|kremlin\.ru|government\.ru|cbr\.ru|emias\.info|pochta\.ru|rzd\.ru/i },
    { key: "carrier", label: "Связь РФ", svg: SVGS.carrier, color: "#38bdf8", re: /yota\.ru|rt\.ru|rostelecom|rostel|mts\.ru|beeline\.ru|megafon\.ru|tele2\.ru|t2\.ru/i },
    { key: "ntp", label: "NTP", svg: SVGS.clock, color: "#fbbf24", re: /pool\.ntp\.org|(^|[\s.])ntp\.org(\s|$)|time\.google\.com|time\.apple\.com|time\.windows\.com|time\.cloudflare\.com/i },
    { key: "mtalk", label: "FCM Push", svg: SVGS.bell, color: "#fbbf24", re: /mtalk4?\.google\.com|alt\d*-mtalk\.google\.com/i },
    { key: "playstore", label: "Google Play", svg: SVGS.playstore, color: "#34d399", re: /(^|[\s.])play(-fe|-lh)?\.(google|googleapis|googleusercontent)\.com|android\.clients\.google\.com|gvt1\.com/i },
    { key: "gdrive", label: "Google Диск", svg: SVGS.gdrive, color: "#34d399", re: /drive\.google\.com|drivefrontend-pa\.googleapis\.com|docs\.google\.com/i },
    { key: "gmail", label: "Gmail", svg: SVGS.gmail, color: "#f87171", re: /mail\.google\.com|gmail\.googleapis\.com|(imap|smtp)\.gmail\.com|(^|[\s.])gmail\.com(\s|$)/i },
    { key: "gphotos", label: "Google Фото", svg: SVGS.gphotos, color: "#fbbf24", re: /photos\.google\.com|photosdata-pa\.googleapis\.com|photoslibrary\.googleapis\.com/i },
    { key: "google", label: "Google", svg: SVGS.google, color: "#60a5fa", re: /google|googleapis|gstatic|gmail|android\.com|android\.clients\.google/i },
    { key: "ru", label: "РФ трафик", svg: SVGS.ru, color: "#60a5fa", re: /\.(ru|рф|su)(\s|$)|2gis\.(ru|com)/i }
  ];

  const BY_KEY = new Map(SERVICES.map((s) => [s.key, s]));
  const RU_KEYS = new Set([
    "habr", "yoomoney", "2gis", "zvuk", "mtsmusic",
    "ivi", "okko", "wink", "kion", "premier", "startru", "amediateka",
    "sber", "tbank", "vtb", "alfabank", "gpb", "sovcombank", "raiffeisen", "ozonbank", "bank",
    "rustore", "magnit", "pyaterochka", "dodo",
    "yalice", "ymusic", "kinopoisk", "ygo", "ymarket", "ymaps", "yeda", "ydisk", "ymail", "ypay", "yandex",
    "vkmusic", "vkvideo", "okru", "vk", "max", "rutube",
    "ozon", "wb", "avito", "samokat", "kuper", "vkusvill", "lenta", "dnsshop", "mvideo",
    "citilink", "cdek", "hhru", "cian", "autoru", "dromru", "aptekaru", "gov", "carrier", "ru"
  ]);
  const isRuKey = (key) => RU_KEYS.has(key);
  const TUNNEL_SVC = { key: "tunnel", label: "Туннель", svg: SVGS.tunnel, color: "#94a3b8" };
  const ADBLOCK_PROFILES = {
    "hagezi-pro": {
      id: "hagezi-pro", label: "HaGeZi Pro", short: "HaGeZi Pro", color: "#f43f5e",
      svg: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><line x1="8.5" y1="8.5" x2="15.5" y2="15.5"/></svg>`
    },
    "hagezi-proplus": {
      id: "hagezi-proplus", label: "HaGeZi Pro++", short: "Pro++", color: "#fb923c",
      svg: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><path d="M9 12h6M12 9v6"/></svg>`
    },
    "hagezi-ultimate": {
      id: "hagezi-ultimate", label: "HaGeZi Ultimate", short: "Ultimate", color: "#ef4444",
      svg: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><line x1="9" y1="9" x2="15" y2="15"/><line x1="15" y1="9" x2="9" y2="15"/></svg>`
    },
    "adblock-full": {
      id: "adblock-full", label: "AdBlock Full", short: "AB Full", color: "#f59e0b",
      svg: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="7.9 3 16.1 3 21 7.9 21 16.1 16.1 21 7.9 21 3 16.1 3 7.9"/><line x1="8.5" y1="8.5" x2="15.5" y2="15.5"/></svg>`
    },
    "adblock-lite": {
      id: "adblock-lite", label: "AdBlock Lite", short: "AB Lite", color: "#38bdf8",
      svg: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><circle cx="12" cy="12" r="2.6"/></svg>`
    },
    "oisd-big": {
      id: "oisd-big", label: "OISD Big", short: "OISD", color: "#34d399",
      svg: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="3" fill="currentColor" stroke="none"/></svg>`
    },
    "adguard-dns": {
      id: "adguard-dns", label: "AdGuard DNS", short: "AdGuard", color: "#68bc71",
      svg: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5c3.2 1.6 6.4 2.1 8 2.3v6.8c0 5.1-3.3 8.5-8 10.1-4.7-1.6-8-5-8-10.1V4.8c1.6-.2 4.8-.7 8-2.3z"/><polyline points="8.5 12.2 11 14.8 15.8 9.6"/></svg>`
    },
    "1hosts-lite": {
      id: "1hosts-lite", label: "1Hosts Lite", short: "1Hosts", color: "#a78bfa",
      svg: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><polyline points="12.5 7.5 9.5 12.5 14.5 12.5 11.5 17"/></svg>`
    },
    "off": {
      id: "off", label: "Выключен", short: "Выкл", color: "#64748b",
      svg: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" opacity=".65"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/></svg>`
    }
  };
  let activeAdblockId = "hagezi-pro";
  function getAdblockProfile(id) {
    return ADBLOCK_PROFILES[id || activeAdblockId] || ADBLOCK_PROFILES["hagezi-pro"];
  }
  const ADBLOCK_SVC = { key: "adblock", label: "AdBlock", svg: ADBLOCK_PROFILES["hagezi-pro"].svg, color: ADBLOCK_PROFILES["hagezi-pro"].color };
  function setActiveAdblock(id) {
    const p = ADBLOCK_PROFILES[id] ? id : "hagezi-pro";
    activeAdblockId = p;
    const prof = ADBLOCK_PROFILES[p];
    ADBLOCK_SVC.svg = prof.svg;
    ADBLOCK_SVC.color = prof.color;
    SVGS.adblock = prof.svg;
    return prof;
  }
  const CHAT_SVC = { key: "chat", label: "Связь", svg: SVGS.chat, color: "#38bdf8" };
  const OTHER_SVC = { key: "other", label: "Сеть", svg: SVGS.globe, color: "#94a3b8" };

  // Android package fallback (used when domain is empty/IP or unfamiliar CDN).
  // Deliberately excludes generic browsers/GMS/Termux so their host or rulePayload wins.
  const PROCESS_RULES = [
    ["telegram", /^(org\.telegram\.|nekox\.messenger|com\.radolyn\.ayugram|tw\.nekomimi\.nekogram)/i],
    ["whatsapp", /^com\.whatsapp/i],
    ["discord", /^com\.discord/i],
    ["roblox", /^com\.roblox\.client/i],
    ["genshin", /^com\.mihoyo\.genshinimpact/i],
    ["hsr", /^com\.hoyoverse\.hkrpgoversea/i],
    ["zzz", /^com\.hoyoverse\.nap/i],
    ["minecraft", /^com\.mojang\.minecraftpe/i],
    ["nte", /^com\.hottagames\.nte/i],
    ["wuwa", /^com\.kurogame\.wutheringwaves/i],
    ["arknights", /^(com\.yostaren\.arknights|com\.hypergryph\.arknights)/i],
    ["nikke", /^com\.proximabeta\.nikke/i],
    ["r1999", /^com\.bluepoch\.m\..*reverse1999/i],
    ["fgo", /^com\.aniplex\.fategrandorder/i],
    ["brawlstars", /^com\.supercell\.brawlstars/i],
    ["clashroyale", /^com\.supercell\.clashroyale/i],
    ["clashofclans", /^com\.supercell\.clashofclans/i],
    ["pubg", /^com\.tencent\.ig/i],
    ["codm", /^com\.activision\.callofduty/i],
    ["standoff2", /^com\.axlebolt\.standoff2/i],
    ["freefire", /^com\.dts\.freefireth/i],
    ["mlbb", /^com\.mobile\.legends/i],
    ["wildrift", /^com\.riotgames\.league\.wildrift/i],
    ["hok", /^com\.levelinfinite\.sgameglobal/i],
    ["bluearchive", /^(com\.nexon\.bluearchive|com\.yostarjp\.bluearchive)/i],
    ["endfield", /^com\.gryphline\.endfield/i],
    ["youtube", /^(com\.google\.android\.youtube|app\.revanced\.android\.youtube|com\.google\.android\.apps\.youtube\.music)/i],
    ["spotify", /^com\.spotify\.music/i],
    ["netflix", /^com\.netflix\.mediaclient/i],
    ["threads", /^com\.instagram\.barcelona/i],
    ["facebook", /^(com\.facebook\.katana|com\.facebook\.orca)/i],
    ["instagram", /^com\.instagram\.android/i],
    ["signal", /^org\.thoughtcrime\.securesms/i],
    ["viber", /^com\.viber\.voip/i],
    ["element", /^im\.vector\.app/i],
    ["slack", /^com\.slack/i],
    ["teams", /^com\.microsoft\.teams/i],
    ["zoom", /^us\.zoom\.videomeetings/i],
    ["wechat", /^com\.tencent\.mm/i],
    ["line", /^jp\.naver\.line\.android/i],
    ["bluesky", /^xyz\.blueskyweb\.app/i],
    ["pinterest", /^com\.pinterest/i],
    ["snapchat", /^com\.snapchat\.android/i],
    ["linkedin", /^com\.linkedin\.android/i],
    ["tumblr", /^com\.tumblr/i],
    ["mastodon", /^org\.joinmastodon\.android/i],
    ["tiktok", /^(com\.zhiliaoapp\.musically|com\.ss\.android\.ugc\.trill)/i],
    ["twitch", /^tv\.twitch\.android/i],
    ["steam", /^com\.valvesoftware\.android\.steam/i],
    ["reddit", /^com\.reddit\.frontpage/i],
    ["x", /^com\.twitter\.android/i],
    ["pixiv", /^jp\.pxv\.android/i],
    ["openai", /^com\.openai\.chatgpt/i],
    ["claude", /^com\.anthropic\.claude/i],
    ["gemini", /^com\.google\.android\.apps\.bard/i],
    ["deepseek", /^com\.deepseek\.chat/i],
    ["perplexity", /^ai\.perplexity\.app/i],
    ["gdrive", /^com\.google\.android\.apps\.docs/i],
    ["gmail", /^com\.google\.android\.gm$/i],
    ["gphotos", /^com\.google\.android\.apps\.photos/i],
    ["vkvideo", /^com\.vk\.vkvideo/i],
    ["okru", /^ru\.ok\.android/i],
    ["vk", /^(com\.vkontakte\.android|ru\.mail\.mailapp)/i],
    ["yalice", /^com\.yandex\.alice/i],
    ["ymusic", /^ru\.yandex\.music/i],
    ["kinopoisk", /^ru\.kinopoisk/i],
    ["ygo", /^ru\.yandex\.taxi/i],
    ["ymarket", /^ru\.beru\.android/i],
    ["ymaps", /^ru\.yandex\.(yandexmaps|yandexnavi)/i],
    ["yeda", /^(ru\.foodfox\.client|ru\.yandex\.lavka)/i],
    ["ydisk", /^ru\.yandex\.disk/i],
    ["ymail", /^ru\.yandex\.mail/i],
    ["ypay", /^com\.yandex\.bank/i],
    ["yandex", /^(ru|com)\.yandex\./i],
    ["sber", /^ru\.sberbankmobile/i],
    ["tbank", /^com\.idamob\.tinkoff\.android/i],
    ["vtb", /^ru\.vtb24\.mobilebanking/i],
    ["alfabank", /^ru\.alfabank\.mobile/i],
    ["gpb", /^ru\.gazprombank\.android/i],
    ["sovcombank", /^ru\.sovcomcard\.halva/i],
    ["raiffeisen", /^ru\.raiffeisennews/i],
    ["ozonbank", /^ru\.ozon\.fintech/i],
    ["bank", /^ru\.nspk\.mirpay/i],
    ["max", /^ru\.oneme\.app/i],
    ["gov", /^(ru\.rostel|ru\.gosuslugi\.)/i],
    ["ozon", /^ru\.ozon\.app/i],
    ["wb", /^com\.wildberries\.ru/i],
    ["avito", /^com\.avito\.android/i],
    ["proton", /^ch\.protonmail\.android/i],
    ["2gis", /^ru\.dublgis\.dgismobile/i],
    ["rustore", /^ru\.rustore\.app/i],
    ["magnit", /^ru\.magnit\./i],
    ["pyaterochka", /^ru\.pyaterochka\./i],
    ["dodo", /^ru\.dodopizza\./i],
    ["rutube", /^ru\.rutube\./i]
  ];

  // Mihomo rule-set / geosite / geoip payloads computed directly by the core.
  const PAYLOAD_RULES = [
    [ADBLOCK_SVC, /hagezi|oisd|adguard|1hosts|adblock/i],
    [BY_KEY.get("bank"), /category-bank-ru/i],
    [BY_KEY.get("gov"), /category-gov-ru/i],
    [BY_KEY.get("ai"), /category-ai/i],
    [BY_KEY.get("youtube"), /youtube/i],
    [BY_KEY.get("telegram"), /telegram/i],
    [BY_KEY.get("whatsapp"), /whatsapp/i],
    [BY_KEY.get("discord"), /discord/i],
    [BY_KEY.get("twitch"), /twitch/i],
    [BY_KEY.get("pixiv"), /pixiv/i],
    [BY_KEY.get("roblox"), /roblox/i],
    [BY_KEY.get("ru"), /category-ru|geoip-ru/i]
  ];

  // Priority cascade:
  // 1. Mihomo internal tunnel (metadata.type === "Inner")
  // 2. Domain/host match (SERVICES) — matched against host only (not mashed with rulePayload)
  // 3. Android package (metadata.process) — saves bare-IP / unknown-CDN flows
  // 4. Mihomo rulePayload (geosite / .mrs / geoip computed by the core)
  // 5. Proxy group chain fallback (no misleading Telegram icon on generic "Связь")
  function classify(conn) {
    const m = conn?.metadata || {};
    if (String(m.type || "").toLowerCase() === "inner") return TUNNEL_SVC;

    const host = String(m.host || "").trim();
    if (host) {
      for (const s of SERVICES) {
        if (s.re.test(host)) return s;
      }
    }

    const proc = String(m.process || (m.processPath ? m.processPath.split("/").pop() : "")).trim();
    if (proc) {
      for (const [key, re] of PROCESS_RULES) {
        if (re.test(proc)) {
          const svc = BY_KEY.get(key);
          if (svc) return svc;
        }
      }
    }

    const payload = String(conn?.rulePayload || "").trim();
    if (payload) {
      for (const [svc, re] of PAYLOAD_RULES) {
        if (svc && re.test(payload)) return svc;
      }
    }

    const chainTop = (conn?.chains || []).slice(-1)[0] || "";
    if (/Фильтр|REJECT/i.test(chainTop)) return ADBLOCK_SVC;
    if (/Россия|DIRECT/i.test(chainTop)) return BY_KEY.get("ru") || OTHER_SVC;
    if (/Игры|Gaming/i.test(chainTop)) return { key: "game", label: "Игры", svg: SVGS.game, color: "#fb7185" };
    if (/нейросет|AI/i.test(chainTop)) return BY_KEY.get("ai") || OTHER_SVC;
    if (/Связь/i.test(chainTop)) return CHAT_SVC;
    return OTHER_SVC;
  }

  function makeIconSpan(svc) {
    const ico = document.createElement("span");
    ico.className = "dash-svc-ico";
    ico.style.color = svc.color;
    ico.innerHTML = svc.svg || SVGS.globe;
    return ico;
  }

  function makeChip(svc, count) {
    const el = document.createElement("span");
    el.className = "dash-svc-chip";
    el.style.borderColor = `${svc.color}38`;
    el.appendChild(makeIconSpan(svc));
    const txt = document.createElement("span");
    txt.textContent = count !== undefined ? `${svc.label} · ${count}` : svc.label;
    el.appendChild(txt);
    return el;
  }

  window.DashIcons = { classify, makeChip, makeIconSpan, SERVICES, SVGS, ADBLOCK_PROFILES, getAdblockProfile, setActiveAdblock, RU_KEYS, isRuKey };
})();
