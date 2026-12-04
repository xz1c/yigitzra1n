(() => {
  const TOKEN = window.__YIGITZ_TOKEN__ || "";
  let activeTab = "main";
  let runningCmd = "";
  let wsStatus = null;
  let devStatus = null;
  let logLines = [];
  let chatItems = [];
  let manualDfuTimer = null;
  let scriptWaitingDfu = false;
  let scriptInDfuCountdown = false;

  const api = async (path, opts = {}) => {
    const headers = new Headers(opts.headers || {});
    headers.set("X-Gui-Token", TOKEN);
    if (opts.body && !headers.has("Content-Type")) {
      headers.set("Content-Type", "application/json");
    }
    const res = await fetch(path, { ...opts, headers });
    const data = await res.json().catch(() => ({}));
    return { ok: res.ok, status: res.status, data };
  };

  const el = (tag, cls, txt) => {
    const n = document.createElement(tag);
    if (cls) n.className = cls;
    if (txt !== undefined && txt !== null) n.textContent = String(txt);
    return n;
  };

  const dayFmt = new Intl.DateTimeFormat(undefined, { day: "numeric", month: "short", year: "numeric" });
  const timeFmt = new Intl.DateTimeFormat(undefined, { hour: "2-digit", minute: "2-digit", hour12: false });

  const appendLinkified = (parent, text) => {
    const str = String(text || "");
    const re = /(https?:\/\/[^\s<>"']+)/g;
    let last = 0;
    let m;
    while ((m = re.exec(str)) !== null) {
      if (m.index > last) parent.append(document.createTextNode(str.slice(last, m.index)));
      let u = m[0];
      let trail = "";
      while (/[.,!?;:)\]]$/.test(u)) {
        trail = u.slice(-1) + trail;
        u = u.slice(0, -1);
      }
      try {
        const parsed = new URL(u);
        if (parsed.protocol === "http:" || parsed.protocol === "https:") {
          const a = el("a", "", u);
          a.href = parsed.href;
          a.target = "_blank";
          a.rel = "noopener noreferrer";
          parent.append(a);
        } else {
          parent.append(document.createTextNode(u));
        }
      } catch {
        parent.append(document.createTextNode(u));
      }
      if (trail) parent.append(document.createTextNode(trail));
      last = m.index + m[0].length;
    }
    if (last < str.length) parent.append(document.createTextNode(str.slice(last)));
  };

  const switchTab = (tab) => {
    activeTab = tab;
    document.querySelectorAll(".seg-btn").forEach((b) => {
      b.setAttribute("aria-selected", b.dataset.tab === tab ? "true" : "false");
    });
    document.querySelectorAll(".pane").forEach((p) => {
      p.hidden = p.id !== `tab-${tab}`;
    });
    if (tab === "messages") loadMessages(false);
  };

  document.querySelectorAll(".seg-btn").forEach((b) => {
    b.addEventListener("click", () => switchTab(b.dataset.tab));
  });

  const themeBtn = document.getElementById("theme-toggle");
  let isLight = false;
  try { isLight = localStorage.getItem("yigitz_gui_theme") === "light"; } catch {}
  const applyTheme = () => {
    if (isLight) {
      document.documentElement.setAttribute("data-theme", "light");
      themeBtn.textContent = "Light";
    } else {
      document.documentElement.removeAttribute("data-theme");
      themeBtn.textContent = "Dark";
    }
  };
  applyTheme();
  themeBtn.addEventListener("click", () => {
    isLight = !isLight;
    try { localStorage.setItem("yigitz_gui_theme", isLight ? "light" : "dark"); } catch {}
    applyTheme();
  });

  const splitter = document.getElementById("splitter");
  const logDock = document.getElementById("log-dock");
  let dragging = false;
  splitter.addEventListener("mousedown", () => { dragging = true; });
  window.addEventListener("mouseup", () => { dragging = false; });
  window.addEventListener("mousemove", (e) => {
    if (!dragging) return;
    const h = Math.max(110, Math.min(window.innerHeight * 0.65, window.innerHeight - e.clientY));
    logDock.style.height = `${Math.round(h)}px`;
  });

  const pinPower = document.getElementById("pin-power");
  const pinHome = document.getElementById("pin-home");
  const dfuTitle = document.getElementById("dfu-step-title");
  const dfuDesc = document.getElementById("dfu-step-desc");
  const dfuCount = document.getElementById("dfu-countdown");
  const dfuBar = document.getElementById("dfu-bar");
  const dfuSyncState = document.getElementById("dfu-sync-state");
  const dfuStartBtn = document.getElementById("dfu-start-btn");
  const dfuResetBtn = document.getElementById("dfu-reset-btn");

  const setDfuPins = (powerOn, homeOn) => {
    pinPower.classList.toggle("active", powerOn);
    pinHome.classList.toggle("active", homeOn);
  };

  const stopManualDfu = () => {
    if (manualDfuTimer) {
      clearInterval(manualDfuTimer);
      manualDfuTimer = null;
    }
    setDfuPins(false, false);
    dfuStartBtn.disabled = false;
    dfuResetBtn.disabled = true;
  };

  const resetDfuUI = () => {
    stopManualDfu();
    scriptWaitingDfu = false;
    scriptInDfuCountdown = false;
    dfuSyncState.textContent = runningCmd ? `Attached: yigitzra1n ${runningCmd}` : "Manual mode";
    dfuTitle.textContent = "Enter DFU Mode";
    dfuDesc.textContent = "Use a USB-A to Lightning cable. Hold POWER + HOME for 4 seconds, then release POWER and keep holding HOME for 10 seconds.";
    dfuCount.textContent = "--";
    dfuBar.style.width = "0%";
    dfuStartBtn.textContent = "Start";
  };

  const parseScriptLineForDfu = (line) => {
    const s = String(line || "").trim();
    if (!s) return;

    if (s.includes("Waiting for DFU") || s.includes("press [Enter] for Guided DFU")) {
      stopManualDfu();
      scriptWaitingDfu = true;
      scriptInDfuCountdown = false;
      dfuSyncState.textContent = `Script waiting (${runningCmd || "dfu"})`;
      dfuTitle.textContent = "Ready for Guided DFU";
      dfuDesc.textContent = "Put iPhone 6s into DFU manually, or click Start to begin the script's 4s + 10s countdown.";
      dfuCount.textContent = "GO";
      dfuBar.style.width = "0%";
      dfuStartBtn.textContent = "Start Guided DFU";
      dfuStartBtn.disabled = false;
      dfuResetBtn.disabled = true;
      setDfuPins(false, false);
      if (activeTab !== "dfu" && activeTab !== "messages") switchTab("dfu");
      return;
    }

    if (s.includes("Get ready! Countdown starts in")) {
      scriptWaitingDfu = false;
      scriptInDfuCountdown = true;
      dfuSyncState.textContent = `Synced with yigitzra1n ${runningCmd}`;
      dfuTitle.textContent = "Get Ready";
      dfuDesc.textContent = "Place fingers on POWER (right side) and HOME (bottom center).";
      dfuStartBtn.disabled = true;
      setDfuPins(false, false);
      return;
    }

    const readyM = s.match(/^([1-3])\.\.\.$/);
    if (scriptInDfuCountdown && readyM) {
      dfuCount.textContent = `${readyM[1]}s`;
      dfuBar.style.width = `${Math.round(((4 - Number(readyM[1])) / 17) * 100)}%`;
      return;
    }

    if (s.includes("STEP 1: Hold POWER + HOME")) {
      scriptInDfuCountdown = true;
      dfuTitle.textContent = "Hold POWER + HOME (4s)";
      dfuDesc.textContent = "Keep holding both POWER and HOME together.";
      dfuCount.textContent = "4s";
      setDfuPins(true, true);
      return;
    }

    const s1 = s.match(/\((\d+)\/4 sec\s*—\s*(\d+)s left\)/);
    if (s1) {
      const done = Number(s1[1]);
      const left = Number(s1[2]);
      dfuCount.textContent = `${left}s`;
      dfuBar.style.width = `${Math.round(((3 + done) / 17) * 100)}%`;
      setDfuPins(left > 0, true);
      if (left === 0) {
        dfuTitle.textContent = "Release POWER Now";
        dfuDesc.textContent = "Release POWER and keep holding HOME.";
      }
      return;
    }

    if (s.includes("STEP 2: Release POWER")) {
      scriptInDfuCountdown = true;
      dfuTitle.textContent = "Keep Holding HOME (10s)";
      dfuDesc.textContent = "Release POWER immediately. Keep holding only HOME.";
      dfuCount.textContent = "10s";
      setDfuPins(false, true);
      return;
    }

    const s2 = s.match(/\((\d+)\/10 sec\s*—\s*(\d+)s left\)/);
    if (s2) {
      const done = Number(s2[1]);
      const left = Number(s2[2]);
      dfuCount.textContent = `${left}s`;
      dfuBar.style.width = `${Math.round(((7 + done) / 17) * 100)}%`;
      setDfuPins(false, true);
      return;
    }

    if (s.includes("DFU mode detected") || s.includes("DFU mode auto-detected") || s.includes("Device is already in DFU")) {
      scriptWaitingDfu = false;
      scriptInDfuCountdown = false;
      stopManualDfu();
      dfuSyncState.textContent = runningCmd ? `Running: yigitzra1n ${runningCmd}` : "DFU Ready";
      dfuTitle.textContent = "DFU Mode Detected";
      dfuDesc.textContent = "Release all buttons. Watch the Debug Log below for progress.";
      dfuCount.textContent = "OK";
      dfuBar.style.width = "100%";
      setDfuPins(false, false);
    }
  };

  dfuStartBtn.addEventListener("click", async () => {
    if (runningCmd && scriptWaitingDfu) {
      dfuStartBtn.disabled = true;
      scriptWaitingDfu = false;
      scriptInDfuCountdown = true;
      await api("/api/stdin", { method: "POST", body: JSON.stringify({ text: "\n" }) });
      return;
    }

    stopManualDfu();
    dfuStartBtn.disabled = true;
    dfuResetBtn.disabled = false;
    dfuSyncState.textContent = "Manual timer";
    const t0 = performance.now();
    const tick = () => {
      const sec = (performance.now() - t0) / 1000;
      dfuBar.style.width = `${Math.min(100, (sec / 17) * 100)}%`;
      if (sec < 3) {
        setDfuPins(false, false);
        dfuTitle.textContent = "Get Ready";
        dfuDesc.textContent = "Place fingers on POWER (right side) and HOME (bottom center).";
        dfuCount.textContent = `${Math.ceil(3 - sec)}s`;
      } else if (sec < 7) {
        setDfuPins(true, true);
        dfuTitle.textContent = "Hold POWER + HOME (4s)";
        dfuDesc.textContent = "Keep holding both buttons together.";
        dfuCount.textContent = `${Math.ceil(7 - sec)}s`;
      } else if (sec < 17) {
        setDfuPins(false, true);
        dfuTitle.textContent = "Keep Holding HOME (10s)";
        dfuDesc.textContent = "Release POWER immediately and keep holding HOME.";
        dfuCount.textContent = `${Math.ceil(17 - sec)}s`;
      } else {
        stopManualDfu();
        dfuTitle.textContent = "Release HOME";
        dfuDesc.textContent = "If the screen stayed black, DFU mode should appear shortly.";
        dfuCount.textContent = "0s";
        refreshDevice();
      }
    };
    tick();
    manualDfuTimer = setInterval(tick, 100);
  });

  dfuResetBtn.addEventListener("click", resetDfuUI);

  const renderConsole = () => {
    const out = document.getElementById("console-out");
    const atBottom = out.scrollHeight - out.scrollTop - out.clientHeight < 60;
    out.textContent = logLines.join("\n");
    if (atBottom) out.scrollTop = out.scrollHeight;
  };

  const syncRunUI = () => {
    document.getElementById("con-stop-btn").disabled = !runningCmd;
    document.querySelectorAll("[data-run]").forEach((b) => {
      b.disabled = Boolean(runningCmd);
    });
  };

  const startRun = async (command, args = []) => {
    if (runningCmd) return;
    const r = await api("/api/run", {
      method: "POST",
      body: JSON.stringify({ command, args }),
    });
    if (!r.ok) {
      alert(r.data.error || "Could not start command");
      return;
    }
    logLines = [`$ yigitzra1n ${command} ${args.join(" ")}`.trim()];
    renderConsole();
    runningCmd = command;
    document.getElementById("con-status").textContent = `Running: yigitzra1n ${command}`;
    syncRunUI();
  };

  document.querySelectorAll("[data-run]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const cmd = btn.dataset.run;
      const args = [];
      if (cmd === "boot") {
        if (document.getElementById("opt-verbose").checked) args.push("--verbose");
        if (document.getElementById("opt-ssv").checked) args.push("--sealed-ssv");
      } else if (cmd === "patch") {
        if (document.getElementById("opt-rebuild").checked) args.push("--rebuild");
        if (document.getElementById("opt-restore").checked) args.push("--restore");
      }
      startRun(cmd, args);
    });
  });

  document.getElementById("btn-uninstall").addEventListener("click", () => {
    if (confirm("Boot Maintenance SSH RamDisk and reset APFS container? This erases all device data so stock iOS 15.8.8 restores cleanly.")) {
      startRun("uninstall", []);
    }
  });
  document.getElementById("btn-panic-send").addEventListener("click", () => startRun("panic-send", ["--yes"]));
  document.getElementById("btn-pick-ipa").addEventListener("click", async () => {
    const r = await api("/api/pick_file", { method: "POST", body: JSON.stringify({ ext: "ipa" }) });
    if (r.ok && r.data.path) document.getElementById("ipa-path").value = r.data.path;
  });
  document.getElementById("btn-sideload-go").addEventListener("click", () => {
    const p = document.getElementById("ipa-path").value.trim();
    if (!p) { alert("Select or enter an .ipa file path first."); return; }
    startRun("sideload", [p]);
  });
  document.getElementById("btn-sideload-list").addEventListener("click", () => startRun("sideload", ["--list"]));
  document.getElementById("btn-pick-block").addEventListener("click", async () => {
    const r = await api("/api/pick_file", { method: "POST", body: JSON.stringify({ ext: "bin" }) });
    if (r.ok && r.data.path) document.getElementById("block-path").value = r.data.path;
  });
  document.getElementById("btn-import-block").addEventListener("click", () => {
    const p = document.getElementById("block-path").value.trim();
    if (!p) { alert("Select or enter a boot block .bin path first."); return; }
    startRun("import-block", [p]);
  });
  document.getElementById("btn-folder").addEventListener("click", () => api("/api/open_folder", { method: "POST", body: "{}" }));

  document.getElementById("con-clear-btn").addEventListener("click", () => {
    logLines = [];
    renderConsole();
  });
  document.getElementById("con-copy-btn").addEventListener("click", async (e) => {
    try {
      await navigator.clipboard.writeText(logLines.join("\n"));
      const b = e.currentTarget;
      b.textContent = "Copied";
      setTimeout(() => { b.textContent = "Copy"; }, 1200);
    } catch {}
  });
  document.getElementById("con-stop-btn").addEventListener("click", () => api("/api/stop", { method: "POST", body: "{}" }));
  document.getElementById("stdin-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const inp = document.getElementById("stdin-input");
    await api("/api/stdin", { method: "POST", body: JSON.stringify({ text: inp.value + "\n" }) });
    inp.value = "";
  });
  document.getElementById("stdin-enter-btn").addEventListener("click", () => {
    api("/api/stdin", { method: "POST", body: JSON.stringify({ text: "\n" }) });
  });

  const refreshStatus = async () => {
    const r = await api("/api/status");
    if (!r.ok) return;
    wsStatus = r.data;
    document.getElementById("app-ver").textContent = `v${wsStatus.version || "3.0"}`;
    document.getElementById("app-plat").textContent = `${wsStatus.platform} ${wsStatus.arch}`;

    const fIpsw = document.getElementById("fact-ipsw");
    fIpsw.textContent = wsStatus.ipsw_ready ? `Ready (${wsStatus.ipsw_count}/3)` : `${wsStatus.ipsw_count}/3`;
    fIpsw.className = wsStatus.ipsw_ready ? "ok" : "warn";

    const fPrep = document.getElementById("fact-prep");
    fPrep.textContent = wsStatus.prepare_ready ? "Built" : "Not built";
    fPrep.className = wsStatus.prepare_ready ? "ok" : "warn";

    const fBlk = document.getElementById("fact-block");
    fBlk.textContent = wsStatus.has_boot_block ? `Saved (${wsStatus.boot_blocks.length})` : "None";
    fBlk.className = wsStatus.has_boot_block ? "ok" : "";

    document.getElementById("fact-stage").textContent = wsStatus.install_state || "Idle";

    if (wsStatus.running_cmd && !runningCmd) {
      runningCmd = wsStatus.running_cmd;
      document.getElementById("con-status").textContent = `Running: yigitzra1n ${runningCmd}`;
      syncRunUI();
    }
    updateMsgHeader();
  };

  const refreshDevice = async () => {
    const r = await api("/api/device");
    if (!r.ok) return;
    devStatus = r.data;
    const mode = devStatus.mode || "No device";
    const low = mode.toLowerCase();
    const state = !devStatus.connected ? "disconnected" : (low.includes("dfu") ? "dfu" : (low.includes("recovery") ? "recovery" : "normal"));
    const pill = document.getElementById("dev-status");
    pill.dataset.state = state;

    const parts = [devStatus.connected ? (devStatus.pwnd ? `${mode} (pwned)` : mode) : "No device"];
    if (devStatus.board) parts.push(devStatus.board);
    else if (devStatus.cpid) parts.push(devStatus.cpid);
    if (devStatus.ios_version) parts.push(`iOS ${devStatus.ios_version}`);
    pill.textContent = parts.join(" · ");

    const fDev = document.getElementById("fact-device");
    fDev.textContent = devStatus.connected ? parts.join(" · ") : "Not connected";
    fDev.className = state === "dfu" ? "ok" : "";

    document.getElementById("dfu-live-mode").textContent = pill.textContent;
    if (state === "dfu" && manualDfuTimer) {
      stopManualDfu();
      dfuTitle.textContent = "DFU Mode Detected";
      dfuDesc.textContent = "Release all buttons.";
      dfuCount.textContent = "OK";
      dfuBar.style.width = "100%";
    }
  };

  document.getElementById("btn-refresh").addEventListener("click", () => {
    refreshStatus();
    refreshDevice();
  });

  const updateMsgHeader = () => {
    const cid = (wsStatus && wsStatus.client_id) || "-";
    document.getElementById("msg-id-label").textContent = `ID: ${cid}`;
    const inp = document.getElementById("msg-name-input");
    if (document.activeElement !== inp && wsStatus && wsStatus.sender_name !== undefined) {
      inp.value = wsStatus.sender_name;
    }
  };

  const renderChat = () => {
    const feed = document.getElementById("msg-stream");
    feed.replaceChildren();
    if (!chatItems.length) {
      feed.append(el("div", "muted", "No messages yet."));
      return;
    }
    let lastDay = "";
    for (const it of chatItems) {
      const ts = Number(it.ts || 0);
      const dayS = ts ? dayFmt.format(new Date(ts * 1000)) : "";
      if (dayS && dayS !== lastDay) {
        lastDay = dayS;
        feed.append(el("div", "chat-day", dayS));
      }
      const isDev = it.sender === "dev";
      const entry = el("div", `chat-entry ${isDev ? "from-dev" : "from-user"}`);
      const head = el("div", "chat-entry-head");
      const who = isDev ? "Yigit" : ((wsStatus && wsStatus.sender_name) || "You");
      head.append(el("strong", "", who), el("span", "mono muted", ts ? timeFmt.format(new Date(ts * 1000)) : ""));
      const body = el("div", "chat-entry-body");
      appendLinkified(body, it.text);
      entry.append(head, body);
      feed.append(entry);
    }
    feed.scrollTop = feed.scrollHeight;
  };

  const loadMessages = async (peekOnly = false) => {
    const errEl = document.getElementById("msg-error");
    const r = await api("/api/messages", { method: "POST", body: JSON.stringify({ peek: peekOnly }) });
    if (!r.ok || !r.data.ok) {
      if (!peekOnly) {
        errEl.textContent = r.data.error || "Could not load messages";
        errEl.hidden = false;
      }
      return;
    }
    errEl.hidden = true;
    if (wsStatus) {
      if (r.data.client_id) wsStatus.client_id = r.data.client_id;
      if (r.data.sender_name !== undefined) wsStatus.sender_name = r.data.sender_name;
      updateMsgHeader();
    }
    const badge = document.getElementById("msg-unread-badge");
    const unread = Number(r.data.unread_count || 0);
    if (peekOnly && unread > 0) {
      badge.textContent = String(unread);
      badge.hidden = false;
    } else if (!peekOnly) {
      badge.hidden = true;
    }
    if (!peekOnly) {
      chatItems = Array.isArray(r.data.items) ? r.data.items : [];
      renderChat();
    }
  };

  const msgInput = document.getElementById("msg-input");
  const msgForm = document.getElementById("msg-form");
  const msgSendBtn = document.getElementById("msg-send-btn");
  msgInput.addEventListener("keydown", (event) => {
    if (event.key === "Enter" && !event.shiftKey) {
      event.preventDefault();
      if (event.isComposing || event.keyCode === 229) return;
      msgForm.requestSubmit();
    }
  });
  msgForm.addEventListener("submit", async (e) => {
    e.preventDefault();
    const txt = msgInput.value.trim();
    if (txt.length < 2) return;
    msgSendBtn.disabled = true;
    const r = await api("/api/message", {
      method: "POST",
      body: JSON.stringify({
        message: txt,
        sender_name: document.getElementById("msg-name-input").value.trim(),
      }),
    });
    msgSendBtn.disabled = false;
    if (r.ok) {
      msgInput.value = "";
      await loadMessages(false);
    } else {
      const errEl = document.getElementById("msg-error");
      errEl.textContent = r.data.error || `Send failed (HTTP ${r.status})`;
      errEl.hidden = false;
    }
    msgInput.focus();
  });
  document.getElementById("msg-save-name").addEventListener("click", async (e) => {
    const nm = document.getElementById("msg-name-input").value.trim();
    const r = await api("/api/sender_name", { method: "POST", body: JSON.stringify({ name: nm }) });
    if (r.ok && wsStatus) {
      wsStatus.sender_name = r.data.sender_name || "";
      const b = e.currentTarget;
      b.textContent = "Saved";
      setTimeout(() => { b.textContent = "Save Name"; }, 1000);
      renderChat();
    }
  });
  document.getElementById("msg-refresh-btn").addEventListener("click", () => loadMessages(false));

  const askDlg = document.getElementById("askpass-dialog");
  const askInput = document.getElementById("askpass-input");
  document.getElementById("askpass-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const pw = askInput.value;
    askInput.value = "";
    askDlg.close();
    await api("/api/askpass_submit", { method: "POST", body: JSON.stringify({ password: pw }) });
  });
  document.getElementById("askpass-cancel").addEventListener("click", async () => {
    askInput.value = "";
    askDlg.close();
    await api("/api/askpass_submit", { method: "POST", body: JSON.stringify({ cancelled: true }) });
  });

  const connectStream = () => {
    const es = new EventSource(`/api/stream?token=${encodeURIComponent(TOKEN)}`);
    es.onmessage = (ev) => {
      let msg;
      try { msg = JSON.parse(ev.data); } catch { return; }
      if (msg.type === "log") {
        if (msg.replace && logLines.length > 0) {
          logLines[logLines.length - 1] = msg.line;
        } else {
          logLines.push(msg.line);
          if (logLines.length > 1500) logLines = logLines.slice(-1000);
        }
        renderConsole();
        parseScriptLineForDfu(msg.line);
      } else if (msg.type === "started") {
        runningCmd = msg.command;
        document.getElementById("con-status").textContent = `Running: yigitzra1n ${runningCmd}`;
        dfuSyncState.textContent = `Attached: yigitzra1n ${runningCmd}`;
        syncRunUI();
      } else if (msg.type === "finished") {
        runningCmd = "";
        scriptWaitingDfu = false;
        scriptInDfuCountdown = false;
        document.getElementById("con-status").textContent = `Finished: ${msg.command} (exit ${msg.exit_code})`;
        dfuSyncState.textContent = "Manual mode";
        dfuStartBtn.disabled = false;
        dfuStartBtn.textContent = "Start";
        syncRunUI();
        refreshStatus();
        refreshDevice();
      } else if (msg.type === "askpass") {
        document.getElementById("askpass-prompt").textContent = msg.prompt || "Administrator password required:";
        askInput.value = "";
        if (!askDlg.open) askDlg.showModal();
        askInput.focus();
      }
    };
    es.onerror = () => {
      es.close();
      setTimeout(connectStream, 1500);
    };
  };

  refreshStatus();
  refreshDevice();
  loadMessages(true);
  connectStream();
  setInterval(refreshDevice, 2000);
  setInterval(refreshStatus, 8000);
  setInterval(() => {
    if (activeTab === "messages") loadMessages(false);
    else loadMessages(true);
  }, 25000);
})();
