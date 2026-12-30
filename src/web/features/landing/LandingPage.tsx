import { useEffect, useRef, useState, type CSSProperties } from "react";
import { Link } from "react-router-dom";
import {
  AlarmClock,
  ArrowRight,
  ArrowUpRight,
  BookOpen,
  Check,
  CheckCircle2,
  Copy,
  Download,
  Github,
  Layers,
  LayoutGrid,
  Palette,
  Plus,
  Server,
  ShieldCheck,
  Smartphone,
  Sparkles,
  Target,
  TrendingUp,
  WifiOff
} from "lucide-react";
import { SymbolIcon } from "../../components/SymbolIcon";
import { themes } from "../../theme/theme";

const GITHUB_URL = "https://github.com/giraycoskun/Tally";
const DOCS_URL = "https://giraycoskun.github.io/Tally/";
const PWA_DOCS_URL = "https://giraycoskun.github.io/Tally/web-pwa/";
const IOS_DOCS_URL = "https://giraycoskun.github.io/Tally/native-ios/";
const SIDESTORE_SETUP_URL = "https://docs.sidestore.io/docs/installation/install";
const ALTSTORE_URL = "https://altstore.io/";
const ILOADER_URL = "https://iloader.app/";
const LIVECONTAINER_SETUP_URL = "https://livecontainer.github.io/docs/installation";
const SOURCE_URL = "https://raw.githubusercontent.com/giraycoskun/Tally/main/ios/altstore.json";
const RELEASES_URL = "https://github.com/giraycoskun/Tally/releases";

interface BeforeInstallPromptEvent extends Event {
  prompt: () => Promise<void>;
  userChoice: Promise<{ outcome: "accepted" | "dismissed"; platform: string }>;
}

type NavigatorWithStandalone = Navigator & { standalone?: boolean };

function isAppleMobile(): boolean {
  if (typeof navigator === "undefined") return false;
  return /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
}

function useInstallPrompt() {
  const [installEvent, setInstallEvent] = useState<BeforeInstallPromptEvent | null>(null);
  const [isInstalled, setIsInstalled] = useState(false);

  useEffect(() => {
    const media = window.matchMedia("(display-mode: standalone)");
    const updateInstalled = () => {
      setIsInstalled(media.matches || (navigator as NavigatorWithStandalone).standalone === true);
    };
    updateInstalled();
    const onBeforeInstall = (event: Event) => {
      event.preventDefault();
      setInstallEvent(event as BeforeInstallPromptEvent);
    };
    const onInstalled = () => {
      setIsInstalled(true);
      setInstallEvent(null);
    };
    window.addEventListener("beforeinstallprompt", onBeforeInstall);
    window.addEventListener("appinstalled", onInstalled);
    media.addEventListener("change", updateInstalled);
    return () => {
      window.removeEventListener("beforeinstallprompt", onBeforeInstall);
      window.removeEventListener("appinstalled", onInstalled);
      media.removeEventListener("change", updateInstalled);
    };
  }, []);

  async function promptInstall(): Promise<"accepted" | "dismissed" | "unavailable"> {
    if (!installEvent) return "unavailable";
    const event = installEvent;
    setInstallEvent(null);
    try {
      await event.prompt();
      const choice = await event.userChoice;
      if (choice.outcome === "accepted") setIsInstalled(true);
      return choice.outcome;
    } catch {
      return "unavailable";
    }
  }

  return { canInstall: Boolean(installEvent), isInstalled, promptInstall };
}

const DEMO_HABITS = [
  { id: "read", name: "Read 20 pages", icon: "book.fill", color: "#b9a6ff" },
  { id: "move", name: "Exercise", icon: "dumbbell.fill", color: "#7ce7b2" },
  { id: "water", name: "Hydrate", icon: "drop.fill", color: "#67dff4" }
] as const;

const PAST_WEEK = [
  { day: "M", done: [true, true, true] },
  { day: "T", done: [true, true, false] },
  { day: "W", done: [true, true, true] },
  { day: "T", done: [true, false, false] },
  { day: "F", done: [true, true, true] },
  { day: "S", done: [false, true, true] }
];

function HabitDemo() {
  const [completed, setCompleted] = useState<Set<string>>(() => new Set(["read", "water"]));
  const doneCount = completed.size;

  const toggle = (habitId: string) => {
    setCompleted((current) => {
      const next = new Set(current);
      if (next.has(habitId)) next.delete(habitId);
      else next.add(habitId);
      return next;
    });
  };

  const message =
    doneCount === 3
      ? "Today is tallied. That's how it adds up."
      : doneCount === 2
        ? "Almost there. One small win to go."
        : doneCount === 1
          ? "One down. The day has momentum."
          : "Start with the smallest version.";
  const weekTotal = PAST_WEEK.reduce((sum, day) => sum + day.done.filter(Boolean).length, 0) + doneCount;

  return (
    <div className="hero-demo-card">
      <div className="demo-topline">
        <div>
          <span className="demo-eyebrow">Interactive demo</span>
          <h2>Today</h2>
        </div>
        <span className="demo-count">{doneCount}/3 done</span>
      </div>

      <div className="demo-habits">
        {DEMO_HABITS.map((habit) => {
          const isDone = completed.has(habit.id);
          return (
            <button
              key={habit.id}
              type="button"
              className={`demo-habit ${isDone ? "is-done" : ""}`}
              aria-pressed={isDone}
              onClick={() => toggle(habit.id)}
              style={{ "--habit-color": habit.color } as CSSProperties}
            >
              <span className="demo-habit-icon">
                <SymbolIcon name={habit.icon} size={18} />
              </span>
              <span className="demo-habit-label">{habit.name}</span>
              <span className="demo-habit-check" aria-hidden="true">
                {isDone ? <Check size={15} /> : <Plus size={15} />}
              </span>
            </button>
          );
        })}
      </div>

      <div className="demo-week" aria-hidden="true">
        {PAST_WEEK.map((day, dayIndex) => (
          <div className="demo-day" key={`${day.day}-${dayIndex}`}>
            <span className="demo-day-cells">
              {day.done.map((isFilled, rowIndex) => (
                <i
                  key={rowIndex}
                  className={isFilled ? "is-filled" : ""}
                  style={{ "--habit-color": DEMO_HABITS[rowIndex].color } as CSSProperties}
                />
              ))}
            </span>
            <small>{day.day}</small>
          </div>
        ))}
        <div className="demo-day is-today">
          <span className="demo-day-cells">
            {DEMO_HABITS.map((habit) => (
              <i
                key={habit.id}
                className={completed.has(habit.id) ? "is-filled" : ""}
                style={{ "--habit-color": habit.color } as CSSProperties}
              />
            ))}
          </span>
          <small>S</small>
        </div>
      </div>

      <div className="demo-footer">
        <span className="demo-message" aria-live="polite">
          <Sparkles size={14} aria-hidden="true" /> {message}
        </span>
        <span className="demo-total">{weekTotal}/21 this week</span>
      </div>
    </div>
  );
}

const BENTO_GRID_COLUMNS = Array.from({ length: 15 }, (_, col) =>
  Array.from({ length: 7 }, (_, row) => {
    if (col === 14 && row === 6) return 3;
    const score = (col * 5 + row * 3 + ((col * row) % 4)) % 7;
    if (score <= 1) return 0;
    if (score <= 3) return 1;
    if (score <= 5) return 2;
    return 3;
  })
);

export function LandingPage() {
  const { canInstall, isInstalled, promptInstall } = useInstallPrompt();
  const [installHint, setInstallHint] = useState<string | null>(null);
  const [copiedSource, setCopiedSource] = useState(false);
  const copyTimer = useRef<number | undefined>(undefined);

  useEffect(() => () => window.clearTimeout(copyTimer.current), []);

  function installHelpMessage() {
    return isAppleMobile()
      ? "On iPhone or iPad, tap Share, then choose Add to Home Screen."
      : "Open your browser menu and choose Install app or Add to Home Screen.";
  }

  async function handleInstall() {
    setInstallHint(null);
    try {
      const outcome = await promptInstall();
      if (outcome === "unavailable") setInstallHint(installHelpMessage());
    } catch {
      setInstallHint(installHelpMessage());
    }
  }

  function handleHeroInstall() {
    if (canInstall) {
      void handleInstall();
      return;
    }
    document.getElementById("get")?.scrollIntoView({ behavior: "smooth", block: "start" });
  }

  async function copySource() {
    let copied = false;
    try {
      if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(SOURCE_URL);
        copied = true;
      }
    } catch {
      copied = false;
    }
    if (!copied) {
      const textarea = document.createElement("textarea");
      textarea.value = SOURCE_URL;
      textarea.setAttribute("readonly", "");
      textarea.style.position = "fixed";
      textarea.style.opacity = "0";
      document.body.appendChild(textarea);
      textarea.select();
      try {
        copied = document.execCommand("copy");
      } catch {
        copied = false;
      }
      textarea.remove();
    }
    if (copied) {
      setCopiedSource(true);
      window.clearTimeout(copyTimer.current);
      copyTimer.current = window.setTimeout(() => setCopiedSource(false), 2000);
    } else {
      setCopiedSource(false);
    }
  }

  return (
    <div className="tally-landing">
      <header className="site-header">
        <div className="section-container header-inner">
          <Link to="/" className="site-brand" aria-label="Tally home">
            <img src="/pwa-192.png" alt="" width={36} height={36} />
            <span>Tally</span>
          </Link>
          <nav className="site-nav" aria-label="Primary navigation">
            <a href="#why">Why Tally</a>
            <a href="#features">Features</a>
            <a href="#get">Get the app</a>
            <a href={DOCS_URL} target="_blank" rel="noreferrer">
              Docs <ArrowUpRight size={13} aria-hidden="true" />
            </a>
          </nav>
          <div className="header-actions">
            <a
              className="header-version"
              href={`${RELEASES_URL}/tag/v${__APP_VERSION__}`}
              target="_blank"
              rel="noreferrer"
              aria-label={`Tally v${__APP_VERSION__} release`}
            >
              v{__APP_VERSION__}
            </a>
            <a className="header-icon" href={GITHUB_URL} target="_blank" rel="noreferrer" aria-label="Tally on GitHub">
              <Github size={19} aria-hidden="true" />
            </a>
            <Link to="/app" className="btn btn-primary btn-header">
              Open app <ArrowRight size={15} aria-hidden="true" />
            </Link>
          </div>
        </div>
      </header>

      <main>
        <section className="hero" aria-labelledby="hero-heading">
          <div className="section-container hero-inner">
            <div className="hero-copy">
              <p className="hero-eyebrow">The calm habit tracker</p>
              <h1 id="hero-heading">
                Show up.
                <em>Watch it add up.</em>
              </h1>
              <p className="hero-lede">
                Tally turns small check-ins into a pattern you can actually see. Track daily and weekly habits
                with contribution grids, streaks and honest statistics, all on your own device.
              </p>
              <div className="hero-actions">
                <Link to="/app" className="btn btn-primary">
                  Start tracking <ArrowRight size={18} aria-hidden="true" />
                </Link>
                {!isInstalled ? (
                  <button type="button" className="btn btn-secondary" onClick={handleHeroInstall}>
                    <Download size={17} aria-hidden="true" /> Install app
                  </button>
                ) : (
                  <span className="installed-badge">
                    <CheckCircle2 size={16} aria-hidden="true" /> Installed on this device
                  </span>
                )}
              </div>
              <ul className="hero-trust">
                <li>
                  <ShieldCheck size={15} aria-hidden="true" /> No account required
                </li>
                <li>
                  <WifiOff size={15} aria-hidden="true" /> Works offline
                </li>
                <li>
                  <Github size={15} aria-hidden="true" /> Open source · MIT
                </li>
              </ul>
            </div>

            <div className="hero-visual">
              <HabitDemo />
            </div>
          </div>
        </section>

        <section className="manifesto" id="why" aria-labelledby="why-heading">
          <div className="section-container manifesto-inner">
            <p className="section-kicker">Why Tally</p>
            <h2 id="why-heading">
              Most trackers count streaks.
              <br />
              <em>We help you notice the days you show up.</em>
            </h2>
            <p className="manifesto-lede">
              No guilt mechanics, no leaderboards and no account wall. Just a quiet place to mark what matters
              and watch the pattern build, one ordinary day at a time.
            </p>
            <div className="manifesto-facts">
              <div>
                <strong>0</strong>
                <span>accounts required</span>
              </div>
              <div>
                <strong>100%</strong>
                <span>on-device data</span>
              </div>
              <div>
                <strong>2</strong>
                <span>clients, one model</span>
              </div>
              <div>
                <strong>5</strong>
                <span>matte themes</span>
              </div>
            </div>
          </div>
        </section>

        <section className="bento-section" id="features" aria-labelledby="features-heading">
          <div className="section-container">
            <div className="section-heading">
              <p className="section-kicker">Built for consistency</p>
              <h2 id="features-heading">
                A complete habit loop,
                <br />
                <em>without the clutter.</em>
              </h2>
            </div>

            <div className="bento-grid">
              <article className="bento-card bento-card--grid">
                <span className="bento-tag">
                  <LayoutGrid size={14} aria-hidden="true" /> Contribution grids
                </span>
                <h3>Every day leaves a mark.</h3>
                <p>
                  Each habit gets a GitHub-style activity grid. Tap any past day to adjust it and watch
                  consistency fill in, one square at a time.
                </p>
                <div className="bento-grid-visual" aria-hidden="true">
                  {BENTO_GRID_COLUMNS.map((column, columnIndex) => (
                    <div className="bento-grid-col" key={columnIndex}>
                      {column.map((level, rowIndex) => (
                        <span className="bento-grid-cell" data-level={level} key={rowIndex} />
                      ))}
                    </div>
                  ))}
                </div>
              </article>

              <article className="bento-card bento-card--curve">
                <div className="bento-card-head">
                  <span className="bento-tag">
                    <TrendingUp size={14} aria-hidden="true" /> Behavior strength
                  </span>
                  <strong className="bento-stat">86%</strong>
                </div>
                <h3>Momentum you can read.</h3>
                <p>Ideal, actual and projected strength lines show whether a habit is forming, fading or holding steady.</p>
                <svg
                  className="bento-curve"
                  viewBox="0 0 280 128"
                  role="img"
                  aria-label="Behavior strength curve showing ideal, actual and projected lines rising over time"
                >
                  <defs>
                    <linearGradient id="bento-curve-fill" x1="0" y1="0" x2="0" y2="1">
                      <stop offset="0%" stopColor="#b9a6ff" stopOpacity="0.35" />
                      <stop offset="100%" stopColor="#b9a6ff" stopOpacity="0" />
                    </linearGradient>
                  </defs>
                  {[22, 48, 74, 100].map((y) => (
                    <line key={y} x1="0" y1={y} x2="280" y2={y} stroke="rgba(255,255,255,.07)" strokeDasharray="3 5" />
                  ))}
                  <path
                    d="M0 112 C30 106 44 99 66 93 C90 86 104 78 126 69 C148 60 164 46 190 38 C210 32 224 29 240 27"
                    fill="none"
                    stroke="rgba(255,255,255,.22)"
                    strokeWidth="1.5"
                    strokeDasharray="4 5"
                  />
                  <path
                    d="M0 122 C24 118 36 111 56 108 C78 104 88 93 108 89 C128 85 140 73 158 65 C176 57 190 55 208 45 C224 37 238 31 256 25 L280 19 L280 128 L0 128 Z"
                    fill="url(#bento-curve-fill)"
                  />
                  <path
                    d="M0 122 C24 118 36 111 56 108 C78 104 88 93 108 89 C128 85 140 73 158 65 C176 57 190 55 208 45 C224 37 238 31 256 25"
                    fill="none"
                    stroke="#b9a6ff"
                    strokeWidth="2.5"
                    strokeLinecap="round"
                  />
                  <path
                    d="M256 25 C264 23 272 21 280 19"
                    fill="none"
                    stroke="#7ce7b2"
                    strokeWidth="2.5"
                    strokeLinecap="round"
                    strokeDasharray="5 5"
                  />
                  <circle cx="256" cy="25" r="4.5" fill="#f8f4ff" stroke="#b9a6ff" strokeWidth="2.5" />
                </svg>
                <div className="bento-curve-labels" aria-hidden="true">
                  <span>Day 1</span>
                  <span>Today</span>
                  <span>+14 days</span>
                </div>
              </article>

              <article className="bento-card bento-card--goals">
                <span className="bento-tag">
                  <Target size={14} aria-hidden="true" /> Daily &amp; weekly
                </span>
                <h3>Goals that flex with real life.</h3>
                <p>One check-in, a multi-step daily target or a weekly goal from one to six times per week.</p>
                <div className="bento-goals">
                  <div className="bento-goal">
                    <span className="bento-goal-icon bento-goal-icon--cyan">
                      <SymbolIcon name="drop.fill" size={17} />
                    </span>
                    <div className="bento-goal-copy">
                      <strong>Hydrate</strong>
                      <span>2 of 2 today</span>
                    </div>
                    <span className="bento-goal-bar" aria-hidden="true">
                      <i />
                    </span>
                  </div>
                  <div className="bento-goal">
                    <span className="bento-goal-icon bento-goal-icon--mint">
                      <SymbolIcon name="dumbbell.fill" size={17} />
                    </span>
                    <div className="bento-goal-copy">
                      <strong>Exercise</strong>
                      <span>2 of 3 this week</span>
                    </div>
                    <span className="bento-goal-dots" aria-hidden="true">
                      <i className="is-filled" />
                      <i className="is-filled" />
                      <i />
                    </span>
                  </div>
                </div>
              </article>

              <article className="bento-card bento-card--themes">
                <span className="bento-tag">
                  <Palette size={14} aria-hidden="true" /> Your rhythm
                </span>
                <h3>Make the space yours.</h3>
                <p>Pick one of five matte themes and move the day boundary from midnight to 6 AM.</p>
                <div className="bento-themes">
                  <div className="bento-theme-row" role="img" aria-label="Five matte themes: Purple, Blue, Green, Orange and Teal">
                    {Object.entries(themes).map(([name, vars]) => (
                      <span
                        aria-hidden="true"
                        className={`bento-theme-swatch ${name === "Purple" ? "is-active" : ""}`}
                        key={name}
                        style={{ backgroundColor: vars["--primary"] }}
                      />
                    ))}
                  </div>
                  <div className="bento-boundary">
                    <AlarmClock size={16} aria-hidden="true" />
                    <div>
                      <strong>Day starts at 4:00 AM</strong>
                      <span>Late-night check-ins count for yesterday.</span>
                    </div>
                  </div>
                </div>
              </article>

              <article className="bento-card bento-card--data">
                <span className="bento-tag">
                  <ShieldCheck size={14} aria-hidden="true" /> Local-first
                </span>
                <h3>Your data stays on your device.</h3>
                <p>
                  Habits live in IndexedDB on the web and SwiftData on iOS. Export or import JSON anytime,
                  and optionally sync habits and history through your own self-hosted server.
                </p>
                <div className="bento-chips">
                  <span>
                    <ShieldCheck size={14} aria-hidden="true" /> On-device storage
                  </span>
                  <span>
                    <Download size={14} aria-hidden="true" /> JSON export &amp; import
                  </span>
                  <span>
                    <Server size={14} aria-hidden="true" /> Optional account sync
                  </span>
                </div>
              </article>
            </div>
          </div>
        </section>

        <section className="get-section" id="get" aria-labelledby="get-heading">
          <div className="section-container">
            <div className="get-shell">
              <div className="get-copy">
                <p className="section-kicker">Take Tally with you</p>
                <h2 id="get-heading">
                  Keep it close,
                  <br />
                  <em>on any screen.</em>
                </h2>
                <p className="section-lede">
                  Use Tally in the browser, install it as an app for offline access, or sideload the native
                  SwiftUI client with SideStore, AltStore or iloader. Both share the same habits, day boundary
                  and JSON format.
                </p>

                <div className="get-options">
                  <article className="get-option">
                    <div className="get-option-head">
                      <span className="get-option-icon">
                        <Smartphone size={19} aria-hidden="true" />
                      </span>
                      <div>
                        <h3>Installable PWA</h3>
                        <p>Standalone window · offline shell · home-screen icon</p>
                      </div>
                    </div>
                    <div className="get-option-actions">
                      {isInstalled ? (
                        <span className="installed-badge">
                          <CheckCircle2 size={15} aria-hidden="true" /> Installed on this device
                        </span>
                      ) : (
                        <button type="button" className="btn btn-primary btn-small" onClick={() => void handleInstall()}>
                          <Download size={16} aria-hidden="true" /> Install Tally
                        </button>
                      )}
                      <a className="text-link" href={PWA_DOCS_URL} target="_blank" rel="noreferrer">
                        PWA guide <ArrowUpRight size={14} aria-hidden="true" />
                      </a>
                    </div>
                    {installHint ? (
                      <p className="get-hint" role="status">
                        {installHint}
                      </p>
                    ) : null}
                  </article>

                  <article className="get-option">
                    <div className="get-option-head">
                      <span className="get-option-icon get-option-icon-ios">
                        <Download size={19} aria-hidden="true" />
                      </span>
                      <div>
                        <h3>Native iOS via SideStore</h3>
                        <p>SwiftUI · SwiftData · local reminders · iOS 17+</p>
                      </div>
                    </div>
                    <div className="get-source">
                      <code>
                        https://raw.githubusercontent.com/<wbr />giraycoskun/Tally/<wbr />main/ios/<wbr />altstore.json
                      </code>
                      <button
                        type="button"
                        className="copy-button"
                        onClick={() => void copySource()}
                        aria-label="Copy source URL"
                      >
                        {copiedSource ? <Check size={15} aria-hidden="true" /> : <Copy size={15} aria-hidden="true" />}
                        <span>{copiedSource ? "Copied" : "Copy"}</span>
                      </button>
                    </div>
                    <p className="get-option-note">
                      Install with SideStore, AltStore or iloader using this source or the downloaded IPA. Keep{" "}
                      <strong>Tally Widgets</strong> enabled so the Tally Today widget can share its App Group.
                    </p>
                    <div className="get-option-actions">
                      <a className="text-link" href={SIDESTORE_SETUP_URL} target="_blank" rel="noreferrer">
                        SideStore setup <ArrowUpRight size={14} aria-hidden="true" />
                      </a>
                      <a className="text-link" href={ALTSTORE_URL} target="_blank" rel="noreferrer">
                        AltStore <ArrowUpRight size={14} aria-hidden="true" />
                      </a>
                      <a className="text-link" href={ILOADER_URL} target="_blank" rel="noreferrer">
                        iloader <ArrowUpRight size={14} aria-hidden="true" />
                      </a>
                      <a className="text-link" href={SOURCE_URL} target="_blank" rel="noreferrer">
                        Source JSON <ArrowUpRight size={14} aria-hidden="true" />
                      </a>
                      <a className="text-link" href={RELEASES_URL} target="_blank" rel="noreferrer">
                        Download IPA <ArrowUpRight size={14} aria-hidden="true" />
                      </a>
                      <a className="text-link" href={IOS_DOCS_URL} target="_blank" rel="noreferrer">
                        iOS guide <ArrowUpRight size={14} aria-hidden="true" />
                      </a>
                    </div>
                  </article>

                  <article className="get-option get-option-optional">
                    <div className="get-option-head">
                      <span className="get-option-icon">
                        <Layers size={19} aria-hidden="true" />
                      </span>
                      <div>
                        <h3>Optional: LiveContainer</h3>
                        <p>App-only guest app · no Home Screen widget</p>
                      </div>
                    </div>
                    <p className="get-option-note">
                      Runs Tally inside a signed LiveContainer host instead of signing Tally separately.
                      LiveContainer does not support guest app extensions or apply guest App Group entitlements,
                      so <strong>Tally Today</strong> is unavailable in this path.
                    </p>
                    <div className="get-option-actions">
                      <a className="text-link" href={LIVECONTAINER_SETUP_URL} target="_blank" rel="noreferrer">
                        LiveContainer setup <ArrowUpRight size={14} aria-hidden="true" />
                      </a>
                      <a className="text-link" href={IOS_DOCS_URL} target="_blank" rel="noreferrer">
                        iOS guide <ArrowUpRight size={14} aria-hidden="true" />
                      </a>
                    </div>
                  </article>
                </div>
              </div>

              <div className="get-visual" aria-hidden="true">
                <div className="phone-shell">
                  <img src="/screenshots/ios-home.png" alt="" decoding="async" />
                </div>
                <div className="get-float-badge">
                  <ShieldCheck size={16} aria-hidden="true" /> Local-first on every screen
                </div>
              </div>
            </div>
          </div>
        </section>

        <section className="final-section" aria-labelledby="final-heading">
          <div className="section-container">
            <div className="final-card">
              <p className="section-kicker">Start small today</p>
              <h2 id="final-heading">
                One habit.
                <br />
                <em>One square at a time.</em>
              </h2>
              <p>Open Tally and pick the smallest version of a habit you want to keep.</p>
              <div className="final-actions">
                <Link to="/app" className="btn btn-primary">
                  Open Tally <ArrowRight size={18} aria-hidden="true" />
                </Link>
                <a className="btn btn-secondary" href={DOCS_URL} target="_blank" rel="noreferrer">
                  <BookOpen size={17} aria-hidden="true" /> Read the docs
                </a>
              </div>
            </div>
          </div>
        </section>
      </main>

      <footer className="site-footer">
        <div className="section-container footer-inner">
          <div className="footer-brand">
            <img src="/pwa-192.png" alt="" width={32} height={32} />
            <div>
              <strong>Tally</strong>
              <span>Show up. Watch it add up.</span>
            </div>
          </div>
          <nav className="footer-links" aria-label="Footer navigation">
            <a href="#why">Why Tally</a>
            <a href="#features">Features</a>
            <a href="#get">Get the app</a>
            <a href={DOCS_URL} target="_blank" rel="noreferrer">
              Technical docs
            </a>
            <a href={GITHUB_URL} target="_blank" rel="noreferrer">
              <Github size={14} aria-hidden="true" /> GitHub
            </a>
          </nav>
          <div className="footer-meta">
            <span>© {new Date().getFullYear()} Giray Coşkun</span>
            <span>v{__APP_VERSION__}</span>
            <span>MIT License</span>
          </div>
        </div>
        <div className="section-container footer-legal">
          Tally is free, open-source software provided as-is, without warranty or liability. Your habit data
          stays on your device unless you export or share it.
        </div>
      </footer>
    </div>
  );
}
