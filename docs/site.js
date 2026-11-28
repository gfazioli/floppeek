// Floppeek's site: the download button, the release notes, the copy button, and the live
// palette and sound replicas of the picture and sound previews.
//
// Everything about releases comes from GitHub's Releases API. The Download button
// points at a file the API lists (the .dmg of the latest release), never at a URL
// built from a version number; until the API answers, or if it does not, it points
// at the latest release's page, which always works. The notes arrive as HTML that
// GitHub renders from the release's markdown (the html+json media type).
(() => {
    "use strict";
    const REPO = "gfazioli/floppeek";

    document.querySelectorAll("[data-year]").forEach((el) => { el.textContent = String(new Date().getFullYear()); });

    // The greetings line scrolls only for visitors who have not asked for less motion:
    // doubled, so translating the track by half of its width loops seamlessly.
    const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
    const scroller = document.querySelector(".scroller");
    if (scroller && !calm) {
        const track = scroller.querySelector(".scroller-track");
        track.append(track.firstElementChild.cloneNode(true));
        scroller.dataset.loop = "";
    }

    // Served hidden: shown only where the clipboard can be written.
    const copy = document.getElementById("brew-copy");
    if (copy && navigator.clipboard) {
        copy.hidden = false;
        copy.addEventListener("click", async () => {
            try {
                await navigator.clipboard.writeText(document.getElementById("brew-command").textContent.trim());
                copy.textContent = "Copied";
                setTimeout(() => { copy.textContent = "Copy"; }, 1600);
            } catch { /* the command stays on screen to select by hand */ }
        });
    }

    // ---------- NEW 0.2.0: one-shot reveals (the picture's fade, the Guru's blink) ----------
    // Armed by the script, so without it (or with reduced motion) both are simply there.
    if (!calm && "IntersectionObserver" in window) {
        const seen = new IntersectionObserver((entries) => {
            entries.forEach((entry) => {
                if (!entry.isIntersecting) return;
                entry.target.classList.add("is-in");
                seen.unobserve(entry.target);
            });
        }, { threshold: 0.35 });
        document.querySelectorAll("[data-reveal]").forEach((el) => { el.classList.add("is-armed"); seen.observe(el); });
    }

    // ---------- NEW 0.2.0: the palette, live ----------
    const palette = document.getElementById("palette");
    const readout = document.getElementById("swatch-readout");
    if (palette && readout) {
        const swatches = [...palette.children];
        const rest = readout.textContent;
        const hex = (el) => "#" + el.style.backgroundColor.match(/\d+/g).map((n) => Number(n).toString(16).padStart(2, "0")).join("").toUpperCase();
        // $RGB only for an exact 12-bit colour, as the preview does.
        const words = (i) => {
            const h = hex(swatches[i]);
            const twelve = h[1] === h[2] && h[3] === h[4] && h[5] === h[6] ? ` · $${h[1]}${h[3]}${h[5]}` : "";
            return `colour ${i}${twelve} · ${h}`;
        };
        let current = -1;
        const show = (i) => {
            if (current >= 0) swatches[current].classList.remove("on");
            current = i;
            if (i < 0) { readout.textContent = rest; return; }
            swatches[i].classList.add("on");
            readout.textContent = words(i);
            palette.setAttribute("aria-valuenow", String(i));
            palette.setAttribute("aria-valuetext", words(i).replace(/ · /g, ", "));
        };
        const at = (event) => {
            const box = palette.getBoundingClientRect();
            const i = Math.floor((event.clientX - box.left) / box.width * swatches.length);
            return Math.max(0, Math.min(swatches.length - 1, i));
        };
        palette.addEventListener("pointermove", (event) => show(at(event)));
        palette.addEventListener("pointerdown", (event) => show(at(event)));
        palette.addEventListener("pointerleave", (event) => { if (event.pointerType === "mouse" && document.activeElement !== palette) show(-1); });
        palette.addEventListener("focus", () => { if (current < 0 && palette.matches(":focus-visible")) show(0); });
        palette.addEventListener("blur", () => show(-1));
        palette.addEventListener("keydown", (event) => {
            const step = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1 }[event.key];
            // the first arrow selects colour 0, the next ones step
            const next = step ? (current < 0 ? 0 : current + step) : event.key === "Home" ? 0 : event.key === "End" ? swatches.length - 1 : null;
            if (next === null) return;
            event.preventDefault();
            show(Math.max(0, Math.min(swatches.length - 1, next)));
        });
    }

    // ---------- NEW 0.2.0: the sound window ----------
    // The sample is made here, never fetched: 8-bit, 22,050 Hz, a 110.25 Hz pluck whose period is
    // exactly 200 samples, so the repeat part (133 periods) loops without a click.
    const well = document.getElementById("snd-well");
    const canvas = document.getElementById("snd-canvas");
    if (well && canvas && canvas.getContext) {
        const RATE = 22050, PERIOD = 200, ONE = 13000, REPEAT = 26600, N = ONE + REPEAT;
        const samples = new Int8Array(N);
        {
            const TAU = Math.PI * 2;
            const shape = (p, bright) => Math.sin(TAU * p) + 0.5 * (0.3 + 0.7 * bright) * Math.sin(2 * TAU * p + 0.6)
                + 0.33 * bright * Math.sin(3 * TAU * p + 1.1) + 0.2 * bright * bright * Math.sin(5 * TAU * p);
            const tail = Math.exp(-ONE / 6000);
            for (let i = 0; i < N; i++) {
                const p = (i % PERIOD) / PERIOD;
                const bright = i < ONE ? Math.exp(-i / 2600) : 0;
                const level = i < ONE
                    ? 0.42 + 0.58 * (Math.exp(-i / 6000) - tail * (i / ONE))                 // 1 at the pluck, 0.42 where the repeat starts
                    : 0.42 * (1 - 0.18 * Math.sin(TAU * (i - ONE) / REPEAT) ** 2);           // two slow swells, back to 0.42 at the seam
                samples[i] = Math.max(-127, Math.min(127, Math.round(66 * level * shape(p, bright))));
            }
        }

        const BLUE = "#0055aa", BLACK = "#000022", ORANGE = "#ff8800", WHITE = "#ffffff";
        const tile = document.createElement("canvas");
        tile.width = tile.height = 4;
        {
            const t = tile.getContext("2d");
            t.fillStyle = BLACK; t.fillRect(0, 0, 4, 4);
            t.fillStyle = BLUE; t.fillRect(0, 0, 2, 2); t.fillRect(2, 2, 2, 2);
        }
        let columns = 0;
        const draw = () => {
            const w = well.clientWidth, h = well.clientHeight, dpr = window.devicePixelRatio || 1;
            if (!w || !h) return;
            canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr);
            const g = canvas.getContext("2d");
            g.setTransform(dpr, 0, 0, dpr, 0, 0);
            g.imageSmoothingEnabled = false;
            columns = Math.floor(w / 2);
            const marker = Math.floor(ONE * columns / N) * 2;
            const mid = Math.floor(h / 4) * 2, half = Math.floor((h / 2 - 6) / 2);
            g.fillStyle = BLACK; g.fillRect(0, 0, w, h);
            g.save(); g.translate(marker, 0); g.fillStyle = g.createPattern(tile, "repeat"); g.fillRect(0, 0, w - marker, h); g.restore();
            g.fillStyle = BLUE; g.fillRect(0, mid, marker, 2);
            g.fillStyle = BLACK; g.fillRect(marker, mid, w - marker, 2);
            let last = samples[0];
            for (let c = 0; c < columns; c++) {
                const from = Math.floor(c * N / columns), to = Math.max(from + 1, Math.floor((c + 1) * N / columns));
                let lo = last, hi = last;
                for (let i = from; i < to; i++) { if (samples[i] < lo) lo = samples[i]; if (samples[i] > hi) hi = samples[i]; }
                last = samples[to - 1];
                const top = mid - Math.round(hi / 128 * half) * 2, bottom = mid - Math.round(lo / 128 * half) * 2 + 2;
                g.fillStyle = from < ONE ? WHITE : ORANGE;
                g.fillRect(c * 2, top, 2, bottom - top);
            }
            g.fillStyle = ORANGE; g.fillRect(marker, 0, 2, h); g.fillRect(marker + 2, 0, 8, 8);
            well.classList.add("is-live");
        };
        draw();
        if ("ResizeObserver" in window) new ResizeObserver(draw).observe(well);

        // Play and Loop: shown only where there is Web Audio. Nothing is created before the first press.
        const AudioCtx = window.AudioContext || window.webkitAudioContext;
        const play = document.getElementById("snd-play"), loop = document.getElementById("snd-loop");
        const label = document.getElementById("snd-play-label"), time = document.getElementById("snd-time");
        const head = document.getElementById("snd-playhead"), lamps = [...document.getElementById("snd-meter").children];
        if (AudioCtx && play && loop) {
            play.hidden = loop.hidden = false;
            const total = (N / RATE).toFixed(2);
            let ctx = null, buffer = null, source = null, gain = null, startedAt = 0, frame = 0, lit = 0, litAt = 0;

            const paint = (position, level) => {
                head.hidden = false;
                head.style.transform = `translateX(${Math.floor(position * columns / N) * 2}px)`;
                time.textContent = `${(position / RATE).toFixed(2)} / ${total} s`;
                lamps.forEach((lamp, i) => lamp.classList.toggle("lit", i < level));
            };
            const rest = () => {
                cancelAnimationFrame(frame);
                source = null;
                play.classList.remove("is-playing");
                label.textContent = "Play";
                head.hidden = true;
                time.textContent = `0.00 / ${total} s`;
                lit = 0;
                lamps.forEach((lamp) => lamp.classList.remove("lit"));
            };
            const tick = () => {
                if (!source) return;
                let position = Math.floor((ctx.currentTime - startedAt) * RATE);
                if (position >= N) position = ONE + (position - N) % REPEAT;      // the repeat part, again and again
                position = Math.max(0, position);
                let peak = 0;
                for (let i = Math.max(0, position - RATE / 30 | 0); i <= position; i++) peak = Math.max(peak, Math.abs(samples[i]));
                const now = performance.now(), want = Math.ceil(peak / 128 * 16);
                if (want >= lit) { lit = want; litAt = now; } else if (now - litAt >= 1000 / 30) { lit -= 1; litAt = now; }
                paint(position, lit);
                frame = requestAnimationFrame(tick);
            };
            const stop = () => {
                if (!source) return;
                const old = source;
                old.onended = null;
                gain.gain.setTargetAtTime(0, ctx.currentTime, 0.004);              // 4 ms, so Stop does not click
                old.stop(ctx.currentTime + 0.03);
                rest();
            };
            const start = () => {
                if (!ctx) {
                    ctx = new AudioCtx();
                    buffer = ctx.createBuffer(1, N, RATE);
                    const data = buffer.getChannelData(0);
                    for (let i = 0; i < N; i++) data[i] = samples[i] / 128;
                }
                if (ctx.state === "suspended") ctx.resume();
                gain = ctx.createGain();
                gain.gain.value = 0.7;
                source = ctx.createBufferSource();
                source.buffer = buffer;
                source.loop = loop.getAttribute("aria-pressed") === "true";
                source.loopStart = ONE / RATE;
                source.loopEnd = N / RATE;
                source.connect(gain).connect(ctx.destination);
                source.onended = rest;                                              // Loop off: it stops by itself
                startedAt = ctx.currentTime;
                source.start();
                play.classList.add("is-playing");
                label.textContent = "Stop";
                frame = requestAnimationFrame(tick);
            };
            play.addEventListener("click", () => (source ? stop() : start()));
            loop.addEventListener("click", () => {
                const on = loop.getAttribute("aria-pressed") !== "true";
                loop.setAttribute("aria-pressed", String(on));
                if (source) source.loop = on;                                       // takes effect at the end of this pass
            });
            document.addEventListener("visibilitychange", () => { if (document.hidden) stop(); });
            addEventListener("pagehide", stop);
        }
    }

    // Only the home page has the download and the notes; the legal pages stop here.
    const list = document.getElementById("release-list");
    const download = document.getElementById("download");
    if (!list || !download) return;

    const megabytes = (bytes) => `${(bytes / 1048576).toFixed(1)} MB`;
    const day = (iso) => new Date(iso).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric" });

    fetch(`https://api.github.com/repos/${REPO}/releases?per_page=10`, {
        headers: { Accept: "application/vnd.github.html+json" },
    })
        .then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status)))))
        .then((releases) => {
            const published = releases.filter((r) => !r.draft && !r.prerelease);
            if (!published.length) return;
            const latest = published[0];
            const dmg = (latest.assets || []).find((a) => a.name.endsWith(".dmg"));
            if (dmg) {
                download.href = dmg.browser_download_url;
                document.getElementById("download-label").textContent = `Download ${latest.tag_name.replace(/^v/, "")}`;
                const meta = document.getElementById("release-meta");
                if (meta) meta.textContent = `${megabytes(dmg.size)} DMG · ${day(latest.published_at)} · macOS 15 or later · Apple silicon and Intel`;
            }
            // The five latest above the page's own link to every version.
            list.prepend(...published.slice(0, 5).map((r) => {
                const article = document.createElement("article");
                article.className = "release";
                const title = document.createElement("h3");
                const link = document.createElement("a");
                link.href = r.html_url;
                link.textContent = r.name || r.tag_name;
                title.append(link);
                const date = document.createElement("time");
                date.dateTime = r.published_at;
                date.textContent = day(r.published_at);
                const body = document.createElement("div");
                body.className = "body";
                // GitHub's own rendering of the release's markdown, from this repository.
                body.innerHTML = r.body_html || "";
                article.append(title, date, body);
                return article;
            }));
        })
        .catch(() => { /* the static link to GitHub Releases stays */ });
})();
