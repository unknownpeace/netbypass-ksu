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
    ru: `<svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true"><path d="M5 4.5h14a3 3 0 0 1 3 3v2H2v-2a3 3 0 0 1 3-3z" fill="#f8fafc"/><rect x="2" y="9.5" width="20" height="5" fill="#2563eb"/><path d="M2 14.5h20v2a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3v-2z" fill="#ef4444"/><rect x="2" y="4.5" width="20" height="15" rx="3" fill="none" stroke="rgba(255,255,255,.18)" stroke-width="0.9"/></svg>`,
    yandex: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M16 4v16"/><path d="M16 12h-3a4.2 4.2 0 1 1 0-8h3"/><path d="M12.5 12L7.5 20"/></svg>`,
    vk: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12.785 16.241s.288-.032.436-.194c.136-.148.132-.427.132-.427s-.02-1.304.587-1.496c.596-.19 1.362 1.259 2.174 1.815.613.42 1.08.328 1.08.328l2.17-.03s1.135-.07.597-.964c-.044-.073-.314-.662-1.618-1.872-1.366-1.268-1.183-1.063.462-3.256.999-1.332 1.399-2.145 1.274-2.494-.12-.332-.855-.244-.855-.244l-2.443.015s-.181-.025-.316.056c-.132.079-.217.263-.217.263s-.387 1.032-.903 1.91c-1.088 1.852-1.524 1.95-1.702 1.835-.414-.268-.311-1.076-.311-1.65 0-1.793.272-2.541-.529-2.735-.266-.064-.461-.107-1.14-.114-.872-.009-1.61.003-2.027.207-.278.136-.492.44-.362.457.162.022.528.099.722.363.25.341.241 1.107.241 1.107s.144 2.111-.336 2.373c-.33.18-.782-.187-1.753-1.868-.497-.86-.872-1.81-.872-1.81s-.072-.177-.202-.272c-.157-.115-.376-.151-.376-.151l-2.323.015s-.349.01-.477.162c-.114.135-.009.413-.009.413s1.82 4.258 3.881 6.404c1.89 1.969 4.035 1.839 4.035 1.839z"/></svg>`,
    cart: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="9" cy="20" r="1.5"/><circle cx="17" cy="20" r="1.5"/><path d="M3 4h2l2.4 11h11l2-7.5H6"/></svg>`,
    store: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 2L3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4z"/><line x1="3" y1="6" x2="21" y2="6"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>`,
    food: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2L3 20l9-3 9 3L12 2z"/><circle cx="11" cy="12" r="1" fill="currentColor" stroke="none"/><circle cx="14" cy="14" r="1" fill="currentColor" stroke="none"/></svg>`,
    video: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="5" width="18" height="14" rx="3"/><polygon points="10 9 16 12 10 15 10 9" fill="currentColor" stroke="none"/></svg>`,
    carrier: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4.9 19.1C1 15.2 1 8.8 4.9 4.9M7.8 16.2c-2.3-2.3-2.3-6.1 0-8.5M19.1 4.9c3.9 3.9 3.9 10.3 0 14.2M16.2 7.8c2.3 2.3 2.3 6.1 0 8.5"/><circle cx="12" cy="12" r="2" fill="currentColor" stroke="none"/></svg>`,
    gov: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><path d="M9 12h6M12 9v6"/></svg>`,
    chat: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>`,
    art: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="3"/><circle cx="8.5" cy="8.5" r="1.5"/><polyline points="21 15 16 10 5 21"/></svg>`,
    torrent: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 10l5 5 5-5"/><path d="M12 15V3"/><path d="M5 19h14"/></svg>`,
    adblock: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><line x1="8.5" y1="8.5" x2="15.5" y2="15.5"/></svg>`,
    reddit: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="13.5" r="7"/><circle cx="9.5" cy="13" r="1" fill="currentColor" stroke="none"/><circle cx="14.5" cy="13" r="1" fill="currentColor" stroke="none"/><path d="M9.5 16.5c1.5 1 3.5 1 5 0M12 6.5l2-3.5 3 1"/><circle cx="18" cy="4.5" r="1.2"/></svg>`,
    wiki: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 6l4 12 3-9 3 9 4-12M19 6l2 0M1 6l4 0"/></svg>`,
    map: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 21s-6-5.2-6-10a6 6 0 1 1 12 0c0 4.8-6 10-6 10z"/><circle cx="12" cy="11" r="2"/></svg>`,
    microsoft: `<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><rect x="3" y="3" width="8.5" height="8.5" rx="1"/><rect x="12.5" y="3" width="8.5" height="8.5" rx="1"/><rect x="3" y="12.5" width="8.5" height="8.5" rx="1"/><rect x="12.5" y="12.5" width="8.5" height="8.5" rx="1"/></svg>`,
    clock: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><polyline points="12 7 12 12 15 15"/></svg>`,
    bell: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9"/><path d="M13.73 21a2 2 0 0 1-3.46 0"/></svg>`,
    playstore: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4.5 3.5l15 8.5-15 8.5V3.5z"/><path d="M4.5 3.5L14 12l-9.5 8.5M14 12l5.5 0"/></svg>`,
    globe: `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3.6 9h16.8M3.6 15h16.8M12 3a13 13 0 0 1 0 18M12 3a13 13 0 0 0 0 18"/></svg>`
  };

  // Order matters: more specific endpoints (e.g. AI on googleapis, WhatsApp on .net) before generic Google/RU!
  const SERVICES = [
    { key: "openai", label: "ChatGPT", svg: SVGS.openai, color: "#10b981", re: /openai\.com|chatgpt\.com|oaistatic|oaiusercontent/i },
    { key: "claude", label: "Claude", svg: SVGS.claude, color: "#f97316", re: /anthropic\.com|claude\.ai/i },
    { key: "gemini", label: "Gemini", svg: SVGS.gemini, color: "#38bdf8", re: /gemini\.google|generativelanguage|aicode\.googleapis|daily-cloudcode-pa|robinfrontend-pa|notebooklm|antigravity|ai\.google/i },
    { key: "perplexity", label: "Perplexity", svg: SVGS.perplexity, color: "#2dd4bf", re: /perplexity\.ai|pplx\.ai/i },
    { key: "deepseek", label: "DeepSeek", svg: SVGS.deepseek, color: "#60a5fa", re: /deepseek\.com/i },
    { key: "grok", label: "Grok", svg: SVGS.grok, color: "#e2e8f0", re: /grok\.com|x\.ai/i },
    { key: "ai", label: "AI", svg: SVGS.ai, color: "#2dd4bf", re: /cursor\.sh|cursor\.com|mistral\.ai|cohere\.ai|huggingface\.co|openrouter\.ai/i },
    { key: "telegram", label: "Telegram", svg: SVGS.telegram, color: "#38bdf8", re: /telegram|t\.me|tdesktop|telegra\.ph/i },
    { key: "youtube", label: "YouTube", svg: SVGS.youtube, color: "#f43f5e", re: /youtube|youtu\.be|googlevideo|ytimg|ggpht/i },
    { key: "whatsapp", label: "WhatsApp", svg: SVGS.whatsapp, color: "#25d366", re: /whatsapp\.(com|net)|wa\.me/i },
    { key: "spotify", label: "Spotify", svg: SVGS.spotify, color: "#22c55e", re: /spotify|scdn\.co/i },
    { key: "netflix", label: "Netflix", svg: SVGS.netflix, color: "#ef4444", re: /netflix|nflx/i },
    { key: "roblox", label: "Roblox", svg: SVGS.game, color: "#f87171", re: /roblox|rbxcdn|arkoselabs/i },
    { key: "steam", label: "Steam", svg: SVGS.game, color: "#60a5fa", re: /steam|steampowered|steamcommunity/i },
    { key: "discord", label: "Discord", svg: SVGS.discord, color: "#818cf8", re: /discord|discordapp/i },
    { key: "instagram", label: "Instagram", svg: SVGS.instagram, color: "#ec4899", re: /instagram|cdninstagram|fbcdn|facebook|threads\.net/i },
    { key: "tiktok", label: "TikTok", svg: SVGS.tiktok, color: "#f472b6", re: /tiktok|musical\.ly|byteoversea|tiktokcdn/i },
    { key: "twitch", label: "Twitch", svg: SVGS.twitch, color: "#a855f7", re: /twitch|ttvnw/i },
    { key: "pixiv", label: "Pixiv", svg: SVGS.art, color: "#38bdf8", re: /pixiv\.net|pximg\.net/i },
    { key: "github", label: "GitHub", svg: SVGS.github, color: "#cbd5e1", re: /github|githubusercontent/i },
    { key: "reddit", label: "Reddit", svg: SVGS.reddit, color: "#fb923c", re: /reddit\.com|redd\.it|redditstatic|redditmedia/i },
    { key: "wiki", label: "Wikipedia", svg: SVGS.wiki, color: "#e2e8f0", re: /wikipedia\.org|wikimedia\.org/i },
    { key: "microsoft", label: "Microsoft", svg: SVGS.microsoft, color: "#38bdf8", re: /microsoft\.com|windows\.(com|net)|live\.com|office\.(com|net)|msftconnecttest|msftncsi|bing\.com/i },
    { key: "2gis", label: "2ГИС", svg: SVGS.map, color: "#4ade80", re: /2gis\.(ru|com|kz)/i },
    { key: "x", label: "X", svg: SVGS.x, color: "#e2e8f0", re: /(^|[\s.])(x\.com|twitter\.com|twimg\.com)(\s|$)/i },
    { key: "cloudflare", label: "Cloudflare", svg: SVGS.cloudflare, color: "#fb923c", re: /cloudflare|1\.1\.1\.1/i },
    { key: "apple", label: "Apple", svg: SVGS.apple, color: "#d1d5db", re: /apple\.com|icloud\.com|mzstatic/i },
    { key: "torrent", label: "Torrent", svg: SVGS.torrent, color: "#94a3b8", re: /tracker|bittorrent|announce/i },
    // Russian banks, retail, work-profile apps & services
    { key: "bank", label: "Банк РФ", svg: SVGS.bank, color: "#22c55e", re: /sberbank|sber\.ru|tbank\.ru|tinkoff|alfabank|vtb\.ru|gazprombank|sovcombank|psbank|raiffeisen|nspk\.ru|mironline|ozonbank|open\.ru/i },
    { key: "rustore", label: "RuStore", svg: SVGS.store, color: "#38bdf8", re: /rustore\.ru/i },
    { key: "magnit", label: "Магнит", svg: SVGS.cart, color: "#ef4444", re: /magnit\.ru/i },
    { key: "pyaterochka", label: "Пятёрочка", svg: SVGS.cart, color: "#22c55e", re: /5ka\.ru|x5\.ru|pyaterochka/i },
    { key: "dodo", label: "Додо", svg: SVGS.food, color: "#fb923c", re: /dodopizza|dodois\.io/i },
    { key: "yandex", label: "Яндекс", svg: SVGS.yandex, color: "#facc15", re: /yandex|ya\.ru|yastatic|kinopoisk|dzen\.ru|foodfox/i },
    { key: "vk", label: "VK", svg: SVGS.vk, color: "#3b82f6", re: /(^|[\s.])(vk\.com|vk\.ru|vkvideo\.ru|userapi\.com|ok\.ru|mycdn\.me|mail\.ru)(\s|$)/i },
    { key: "max", label: "MAX", svg: SVGS.chat, color: "#818cf8", re: /oneme\.ru|oneme\.app/i },
    { key: "rutube", label: "Rutube", svg: SVGS.video, color: "#f43f5e", re: /rutube\.ru/i },
    { key: "ozon", label: "Ozon", svg: SVGS.cart, color: "#60a5fa", re: /ozon\.ru|ozone\.ru/i },
    { key: "wb", label: "Wildberries", svg: SVGS.cart, color: "#c084fc", re: /wildberries\.ru|wb\.ru|wbbasket\.ru/i },
    { key: "avito", label: "Avito", svg: SVGS.cart, color: "#34d399", re: /avito\.ru|avito\.st/i },
    { key: "gov", label: "Госуслуги", svg: SVGS.gov, color: "#60a5fa", re: /gosuslugi\.ru|esia\.gosuslugi|nalog\.gov\.ru|mos\.ru/i },
    { key: "carrier", label: "Связь РФ", svg: SVGS.carrier, color: "#38bdf8", re: /yota\.ru|rt\.ru|rostelecom|rostel|mts\.ru|beeline\.ru|megafon\.ru|tele2\.ru|t2\.ru/i },
    { key: "ntp", label: "NTP", svg: SVGS.clock, color: "#fbbf24", re: /pool\.ntp\.org|(^|[\s.])ntp\.org(\s|$)|time\.google\.com|time\.apple\.com|time\.windows\.com|time\.cloudflare\.com/i },
    { key: "mtalk", label: "FCM Push", svg: SVGS.bell, color: "#fbbf24", re: /mtalk4?\.google\.com|alt\d*-mtalk\.google\.com/i },
    { key: "playstore", label: "Google Play", svg: SVGS.playstore, color: "#34d399", re: /(^|[\s.])play(-fe|-lh)?\.(google|googleapis|googleusercontent)\.com|android\.clients\.google\.com|gvt1\.com/i },
    { key: "google", label: "Google", svg: SVGS.google, color: "#60a5fa", re: /google|googleapis|gstatic|gmail|android\.com|android\.clients\.google/i },
    { key: "ru", label: "РФ трафик", svg: SVGS.ru, color: "#60a5fa", re: /\.(ru|рф|su)(\s|$)|2gis\.(ru|com)|ivi\.ru|wink\.ru|kion\.ru/i }
  ];

  function classify(conn) {
    const m = conn?.metadata || {};
    const hay = `${m.host || ""} ${conn?.rulePayload || ""} ${m.destinationIP || ""}`;
    for (const s of SERVICES) {
      if (s.re.test(hay)) return s;
    }
    const chainTop = (conn?.chains || []).slice(-1)[0] || "";
    if (/Фильтр|REJECT/i.test(chainTop) || /hagezi/i.test(conn?.rulePayload || "")) {
      return { key: "adblock", label: "AdBlock", svg: SVGS.adblock, color: "#f43f5e" };
    }
    if (/Россия|DIRECT/i.test(chainTop)) return { key: "ru", label: "РФ трафик", svg: SVGS.ru, color: "#60a5fa" };
    if (/Игры|Gaming/i.test(chainTop)) return { key: "game", label: "Игры", svg: SVGS.game, color: "#fb7185" };
    if (/нейросет|AI/i.test(chainTop)) return { key: "ai", label: "AI", svg: SVGS.ai, color: "#2dd4bf" };
    if (/Связь/i.test(chainTop)) return { key: "telegram", label: "Связь", svg: SVGS.telegram, color: "#38bdf8" };
    return { key: "other", label: "Сеть", svg: SVGS.globe, color: "#94a3b8" };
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

  window.DashIcons = { classify, makeChip, makeIconSpan, SERVICES, SVGS };
})();
