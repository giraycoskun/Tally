import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import {
  AlarmClock,
  ArrowRight,
  ArrowUpDown,
  ArrowUpRight,
  BarChart3,
  BookOpen,
  CalendarCheck,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Download,
  Flame,
  Github,
  LayoutGrid,
  Linkedin,
  Mail,
  Moon,
  Palette,
  Pause,
  Play,
  Server,
  ShieldCheck,
  Smartphone,
  Target,
  TrendingUp,
  Trophy
} from "lucide-react";

const GITHUB_URL = "https://github.com/giraycoskun/Tally";
const LINKEDIN_URL = "https://www.linkedin.com/in/giraycoskun/";
const EMAIL_URL = "mailto:feedback@tally.app";
const DOCS_URL = "https://giraycoskun.github.io/Tally/";
const PWA_DOCS_URL = "https://giraycoskun.github.io/Tally/web-pwa/";
const IOS_DOCS_URL = "https://giraycoskun.github.io/Tally/native-ios/";
const DEPLOY_DOCS_URL = "https://giraycoskun.github.io/Tally/deployment/";
const ALTSTORE_SOURCE_URL = "https://raw.githubusercontent.com/giraycoskun/Tally/main/ios/altstore.json";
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

const GALLERY_SHOTS = [
  {
    id: "pwa-home",
    kicker: "Installable PWA",
    title: "Your routines at a glance",
    description:
      "Last 7 Days, quick complete, habit cards and contribution grids in one calm, local-first home screen.",
    image: "/screenshots/web-home.webp",
    alt: "Tally PWA home screen showing Last 7 Days, Today quick-complete buttons and habit cards with contribution grids"
  },
  {
    id: "pwa-stats",
    kicker: "Installable PWA",
    title: "Patterns you can actually see",
    description:
      "Completion rates, streaks, weekly totals and overall consistency from your on-device history.",
    image: "/screenshots/web-stats.webp",
    alt: "Tally PWA statistics screen with six summary cards and the This Week chart"
  },
  {
    id: "pwa-detail",
    kicker: "Installable PWA",
    title: "Every day adds up",
    description:
      "Habit detail brings streaks, completion rate, multi-count targets and the behavior curve together.",
    image: "/screenshots/web-detail.webp",
    alt: "Tally PWA habit detail screen for Read 20 pages showing streak, completion rate and behavior curve"
  },
  {
    id: "ios-home",
    kicker: "Native iOS",
    title: "A calm home screen on iPhone",
    description:
      "The SwiftUI app keeps the same Today panel, Last 7 Days summary and habit cards on device with SwiftData.",
    image: "/screenshots/ios-home.png",
    alt: "Tally native iOS home screen showing habits and daily progress"
  },
  {
    id: "ios-stats",
    kicker: "SwiftUI · AltStore",
    title: "The same insights, natively",
    description:
      "Statistics, contribution grids, themes and a day boundary shared with the web app, installed through AltStore.",
    image: "/screenshots/ios-stats.png",
    alt: "Tally native iOS statistics screen showing overview cards, weekly chart and rankings"
  }
];

function ScreenshotGallery() {
  const [index, setIndex] = useState(0);
  const [paused, setPaused] = useState(false);
  const [hovered, setHovered] = useState(false);
  const [focused, setFocused] = useState(false);
  const [reducedMotion, setReducedMotion] = useState(false);

  useEffect(() => {
    const query = window.matchMedia("(prefers-reduced-motion: reduce)");
    const update = () => setReducedMotion(query.matches);
    update();
    query.addEventListener("change", update);
    return () => query.removeEventListener("change", update);
  }, []);

  useEffect(() => {
    if (reducedMotion || paused || hovered || focused) return;
    const timer = window.setTimeout(() => {
      setIndex((current) => (current + 1) % GALLERY_SHOTS.length);
    }, 5200);
    return () => window.clearTimeout(timer);
  }, [focused, hovered, index, paused, reducedMotion]);

  const select = (next: number) => setIndex((next + GALLERY_SHOTS.length) % GALLERY_SHOTS.length);
  const current = GALLERY_SHOTS[index];

  return (
    <section className="landing-gallery" aria-labelledby="screenshots-heading">
      <div className="landing-section-head">
        <div>
          <p className="eyebrow">Screenshots</p>
          <h2 id="screenshots-heading">A closer look at Tally.</h2>
        </div>
        <p className="landing-gallery-intro">
          One local-first habit model, two clients. Browse the PWA and native iOS app as they rotate.
        </p>
      </div>

      <div
        className="landing-gallery-layout"
        role="region"
        aria-roledescription="carousel"
        aria-label="Tally screenshots"
        onMouseEnter={() => setHovered(true)}
        onMouseLeave={() => setHovered(false)}
        onFocusCapture={() => setFocused(true)}
        onBlurCapture={(event) => {
          if (!event.currentTarget.contains(event.relatedTarget as Node | null)) setFocused(false);
        }}
      >
        <div className="landing-gallery-stage">
          <div className="landing-gallery-frame">
            <div className="landing-gallery-viewport">
              {GALLERY_SHOTS.map((shot, shotIndex) => (
                <div
                  key={shot.id}
                  className={`landing-gallery-slide ${shotIndex === index ? "is-active" : ""}`}
                  role="group"
                  aria-roledescription="slide"
                  aria-label={`${shotIndex + 1} of ${GALLERY_SHOTS.length}: ${shot.title}`}
                  aria-hidden={shotIndex !== index}
                >
                  <img src={shot.image} alt={shot.alt} decoding="async" />
                </div>
              ))}
            </div>
          </div>
        </div>

        <div className="landing-gallery-copy">
          <div className="landing-gallery-topline">
            <span className="landing-gallery-counter">
              {String(index + 1).padStart(2, "0")}
              <em>/ {String(GALLERY_SHOTS.length).padStart(2, "0")}</em>
            </span>
            <div className="landing-gallery-controls">
              <button
                type="button"
                className="landing-gallery-control"
                onClick={() => select(index - 1)}
                aria-label="Previous screenshot"
              >
                <ChevronLeft size={19} aria-hidden="true" />
              </button>
              {!reducedMotion ? (
                <button
                  type="button"
                  className="landing-gallery-control"
                  onClick={() => setPaused((value) => !value)}
                  aria-label={paused ? "Resume automatic gallery" : "Pause automatic gallery"}
                  aria-pressed={paused}
                >
                  {paused ? <Play size={17} aria-hidden="true" /> : <Pause size={17} aria-hidden="true" />}
                </button>
              ) : null}
              <button
                type="button"
                className="landing-gallery-control"
                onClick={() => select(index + 1)}
                aria-label="Next screenshot"
              >
                <ChevronRight size={19} aria-hidden="true" />
              </button>
            </div>
          </div>

          <div
            className="landing-gallery-text"
            aria-live={paused || reducedMotion ? "polite" : "off"}
            aria-atomic="true"
          >
            <span className="landing-gallery-kicker">{current.kicker}</span>
            <h3>{current.title}</h3>
            <p>{current.description}</p>
          </div>

          <div className="landing-gallery-thumbs" role="group" aria-label="Choose a screenshot">
            {GALLERY_SHOTS.map((shot, shotIndex) => (
              <button
                key={shot.id}
                type="button"
                className={`landing-gallery-thumb ${shotIndex === index ? "is-active" : ""}`}
                onClick={() => select(shotIndex)}
                aria-label={`Show ${shot.title}`}
                aria-pressed={shotIndex === index}
              >
                <img src={shot.image} alt="" decoding="async" />
              </button>
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}

const CAPABILITY_GROUPS = [
  {
    id: "tracking",
    title: "Tracking",
    description: "Daily routines and weekly targets, recorded in seconds.",
    icon: CheckCircle2,
    items: [
      { icon: CheckCircle2, name: "Daily & weekly habits", description: "Single check-ins, up to 12 daily reps, or weekly targets." },
      { icon: Target, name: "Flexible targets", description: "Multi-count daily goals and 1 to 6 times per week." },
      { icon: CalendarCheck, name: "Quick complete", description: "Check off habits from Today or any habit card." },
      { icon: ArrowUpDown, name: "Custom ordering", description: "Move habits up or down; order persists on device." }
    ]
  },
  {
    id: "insights",
    title: "Insights",
    description: "Patterns, streaks and momentum without a cluttered dashboard.",
    icon: BarChart3,
    items: [
      { icon: LayoutGrid, name: "Contribution grids", description: "GitHub-style activity grids with tappable past days." },
      { icon: Flame, name: "Streaks", description: "Current and longest daily or weekly streaks." },
      { icon: TrendingUp, name: "Behavior curve", description: "Ideal, actual and projected strength lines." },
      { icon: Trophy, name: "Rankings & stats", description: "Completion rate, weekly chart and overall activity." }
    ]
  },
  {
    id: "personalization",
    title: "Personalization",
    description: "Make Tally fit your day and the way you like to track.",
    icon: Palette,
    items: [
      { icon: Palette, name: "Five matte themes", description: "Purple, Blue, Green, Orange and Teal." },
      { icon: Moon, name: "Day boundary", description: "Start the day at midnight or up to 6 AM." },
      { icon: AlarmClock, name: "Reminder windows", description: "Once-a-day times or periodic intervals." },
      { icon: Download, name: "JSON export & import", description: "Back up or move data between web and iOS." }
    ]
  },
  {
    id: "platform",
    title: "Platform",
    description: "A local-first PWA and native app with optional sync auth.",
    icon: Smartphone,
    items: [
      { icon: LayoutGrid, name: "Installable PWA", description: "Standalone window, home-screen icon and offline shell." },
      { icon: Smartphone, name: "Native iOS app", description: "SwiftUI and SwiftData for iOS 17+ via AltStore." },
      { icon: Server, name: "Optional sync auth", description: "Create or connect an account on your own server." },
      { icon: ShieldCheck, name: "Local by design", description: "IndexedDB or SwiftData; no vendor account." }
    ]
  }
];

export function LandingPage() {
  const { canInstall, isInstalled, promptInstall } = useInstallPrompt();
  const [installHint, setInstallHint] = useState<string | null>(null);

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
    document.getElementById("install-options")?.scrollIntoView({ behavior: "smooth", block: "start" });
  }

  return (
    <div className="landing-shell">
      <div className="landing-inner">
        <header className="landing-top">
          <div className="landing-brand">
            <img src="/pwa-192.png" alt="" width={46} height={46} />
            <span>Tally</span>
          </div>
          <div className="landing-top-meta">
            <span className="landing-version">v{__APP_VERSION__}</span>
            <a className="landing-docs-link" href={DOCS_URL} target="_blank" rel="noreferrer">
              <BookOpen size={16} aria-hidden="true" />
              <span>Go to Technical Docs</span>
              <ArrowUpRight size={13} aria-hidden="true" />
            </a>
          </div>
        </header>

        <main className="landing-hero">
          <div className="landing-eyebrow-row">
            <p className="eyebrow">Local-first habit tracker</p>
            <span className="landing-tag">Free &amp; open source</span>
          </div>
          <h1>A clear view of your daily habits.</h1>
          <p className="landing-lede">
            Tally is a local-first habit tracker for daily and weekly routines. It turns check-ins into
            GitHub-style contribution grids, streaks and honest statistics, with an installable web app
            (PWA) and a native SwiftUI iOS app that share the same habit model and JSON export format.
          </p>

          <div className="landing-actions">
            <Link to="/app" className="landing-button landing-button-primary">
              Open Tally <ArrowRight size={18} aria-hidden="true" />
            </Link>
            {!isInstalled ? (
              <button type="button" className="landing-button landing-button-secondary" onClick={handleHeroInstall}>
                <Download size={17} aria-hidden="true" /> Install app
              </button>
            ) : (
              <span className="landing-installed-badge">
                <CheckCircle2 size={16} aria-hidden="true" /> Installed on this device
              </span>
            )}
            <a className="landing-button landing-button-secondary" href={DEPLOY_DOCS_URL} target="_blank" rel="noreferrer">
              <Server size={17} aria-hidden="true" /> Self host
            </a>
          </div>

          <div className="landing-features">
            <div>
              <ShieldCheck size={20} aria-hidden="true" />
              <strong>Local-first by default</strong>
              <span>Habits and history live in your browser or on your device.</span>
            </div>
            <div>
              <Target size={20} aria-hidden="true" />
              <strong>Daily and weekly goals</strong>
              <span>Multi-count daily targets, weekly targets, streaks and grids.</span>
            </div>
            <div>
              <BarChart3 size={20} aria-hidden="true" />
              <strong>Progress you can read</strong>
              <span>Completion rates, rankings and a behavior strength curve.</span>
            </div>
            <div>
              <Smartphone size={20} aria-hidden="true" />
              <strong>PWA + native iOS</strong>
              <span>Install the web app or sideload the SwiftUI client with AltStore.</span>
            </div>
          </div>
        </main>

        <section className="landing-clients" id="install-options" aria-labelledby="install-options-heading">
          <div className="landing-section-head">
            <div>
              <p className="eyebrow">Two clients, one habit model</p>
              <h2 id="install-options-heading">Install the PWA or go native with AltStore.</h2>
            </div>
            <a className="landing-docs-link" href={IOS_DOCS_URL} target="_blank" rel="noreferrer">
              <BookOpen size={16} aria-hidden="true" />
              <span>iOS setup guide</span>
              <ArrowUpRight size={13} aria-hidden="true" />
            </a>
          </div>

          <div className="landing-client-grid">
            <article className="landing-client-card">
              <div className="landing-client-head">
                <span className="landing-client-icon">
                  <Smartphone size={20} aria-hidden="true" />
                </span>
                <div>
                  <span className="landing-client-kicker">Web app · fastest setup</span>
                  <h3>Installable PWA</h3>
                </div>
              </div>
              <p>
                Open this HTTPS URL in Safari or Chrome, choose Install app or Add to Home Screen, and
                launch Tally in its own standalone window. The service worker precaches the app shell so
                your habits open offline.
              </p>
              <ol className="landing-client-steps">
                <li>Open the Tally landing page in your browser.</li>
                <li>Choose Install app, or Add to Home Screen on iPhone and iPad.</li>
                <li>Launch Tally from the Home Screen.</li>
              </ol>
              {installHint ? (
                <p className="landing-install-hint" role="status">
                  {installHint}
                </p>
              ) : null}
              <div className="landing-client-links">
                {isInstalled ? (
                  <span className="landing-installed-badge">
                    <CheckCircle2 size={15} aria-hidden="true" /> Installed on this device
                  </span>
                ) : (
                  <button type="button" className="landing-link-button" onClick={() => void handleInstall()}>
                    <Download size={15} aria-hidden="true" /> Install Tally
                  </button>
                )}
                <a href={PWA_DOCS_URL} target="_blank" rel="noreferrer">
                  PWA setup guide <ArrowUpRight size={13} aria-hidden="true" />
                </a>
              </div>
            </article>

            <article className="landing-client-card landing-client-card-ios">
              <div className="landing-client-head">
                <span className="landing-client-icon landing-client-icon-ios">
                  <Download size={20} aria-hidden="true" />
                </span>
                <div>
                  <span className="landing-client-kicker">Native SwiftUI · self-signed alternative</span>
                  <h3>iOS via AltStore</h3>
                </div>
              </div>
              <p>
                Prefer a native app? Add the Tally source to AltStore or SideStore, then install the
                unsigned IPA signed with your own Apple ID. No paid Apple Developer account is required.
                Local reminders, SwiftData storage, contribution grids and the same JSON export format are
                included.
              </p>
              <div className="landing-source-block">
                <span>AltStore / SideStore source URL</span>
                <code>https://raw.githubusercontent.com/<wbr />giraycoskun/Tally/<wbr />main/ios/<wbr />altstore.json</code>
              </div>
              <div className="landing-client-links">
                <a href={ALTSTORE_SOURCE_URL} target="_blank" rel="noreferrer">
                  Open source JSON <ArrowUpRight size={13} aria-hidden="true" />
                </a>
                <a href={RELEASES_URL} target="_blank" rel="noreferrer">
                  Download Tally.ipa <ArrowUpRight size={13} aria-hidden="true" />
                </a>
                <a href={IOS_DOCS_URL} target="_blank" rel="noreferrer">
                  AltStore and self-signing guide <ArrowUpRight size={13} aria-hidden="true" />
                </a>
              </div>
            </article>
          </div>

          <div className="landing-flow" aria-label="PWA and AltStore installation alternatives">
            <div className="landing-flow-lane">
              <div className="landing-flow-lane-head">
                <span className="landing-flow-tag">PWA</span>
                <strong>Browser install</strong>
              </div>
              <div className="landing-flow-track">
                <span className="landing-flow-node">Tally HTTPS URL</span>
                <span className="landing-flow-arrow" aria-hidden="true">→</span>
                <span className="landing-flow-node">Install app or Add to Home Screen</span>
                <span className="landing-flow-arrow" aria-hidden="true">→</span>
                <span className="landing-flow-node landing-flow-node-accent">Installed PWA</span>
              </div>
            </div>
            <div className="landing-flow-lane">
              <div className="landing-flow-lane-head">
                <span className="landing-flow-tag landing-flow-tag-ios">iOS alternative</span>
                <strong>AltStore self-signing</strong>
              </div>
              <div className="landing-flow-track">
                <span className="landing-flow-node">AltStore source</span>
                <span className="landing-flow-arrow" aria-hidden="true">→</span>
                <span className="landing-flow-node">Unsigned IPA</span>
                <span className="landing-flow-arrow" aria-hidden="true">→</span>
                <span className="landing-flow-node">Own Apple ID</span>
                <span className="landing-flow-arrow" aria-hidden="true">→</span>
                <span className="landing-flow-node landing-flow-node-accent">Native iOS app</span>
              </div>
            </div>
            <div className="landing-flow-merge">
              <span aria-hidden="true">↓</span>
              <span>Both clients share one habit model, day-boundary rules and JSON export format</span>
            </div>
            <div className="landing-flow-gateway">
              <ShieldCheck size={18} aria-hidden="true" />
              <div>
                <strong>On-device habit data</strong>
                <span>IndexedDB on web · SwiftData on iOS</span>
              </div>
              <span className="landing-flow-arrow" aria-hidden="true">→</span>
              <span className="landing-flow-services">
                Optional sync auth server
                <br />
                Fastify · SQLite · Argon2id
              </span>
            </div>
          </div>
        </section>

        <section className="landing-integrations" aria-labelledby="capabilities-heading">
          <div className="landing-section-head">
            <div>
              <p className="eyebrow">Inside Tally</p>
              <h2 id="capabilities-heading">Everything a habit needs, in one calm view.</h2>
            </div>
            <Link className="landing-docs-link" to="/app">
              <CheckCircle2 size={16} aria-hidden="true" />
              <span>Open the app</span>
              <ArrowUpRight size={13} aria-hidden="true" />
            </Link>
          </div>

          <div className="landing-integration-groups">
            {CAPABILITY_GROUPS.map((group) => {
              const GroupIcon = group.icon;
              const headingId = `landing-group-${group.id}`;
              return (
                <section
                  className={`landing-integration-group landing-group-${group.id}`}
                  key={group.id}
                  aria-labelledby={headingId}
                >
                  <div className="landing-integration-group-head">
                    <span className="landing-group-icon">
                      <GroupIcon size={18} aria-hidden="true" />
                    </span>
                    <div>
                      <h3 id={headingId}>{group.title}</h3>
                      <p>{group.description}</p>
                    </div>
                    <span className="landing-integration-count" aria-hidden="true">
                      {group.items.length}
                    </span>
                  </div>
                  <div className="landing-integration-grid">
                    {group.items.map((item) => {
                      const ItemIcon = item.icon;
                      return (
                        <div className="landing-integration" key={item.name}>
                          <span className="landing-item-icon">
                            <ItemIcon size={20} aria-hidden="true" />
                          </span>
                          <div>
                            <strong>{item.name}</strong>
                            <span>{item.description}</span>
                          </div>
                        </div>
                      );
                    })}
                  </div>
                </section>
              );
            })}
          </div>

          <p className="landing-integration-note">
            No account is required to track habits. The optional sync server in <code>src/server</code>{" "}
            currently handles account authentication and sessions; habit data stays local and moves with
            JSON export and import.
          </p>
        </section>

        <ScreenshotGallery />

        <footer className="landing-footer">
          <div className="landing-footer-top">
            <p>© {new Date().getFullYear()} Giray Coşkun</p>
            <nav className="landing-footer-links" aria-label="Giray Coşkun links">
              <a href={GITHUB_URL} target="_blank" rel="noreferrer">
                <Github size={14} aria-hidden="true" /> GitHub
              </a>
              <a href={LINKEDIN_URL} target="_blank" rel="noreferrer">
                <Linkedin size={14} aria-hidden="true" /> LinkedIn
              </a>
              <a href={EMAIL_URL}>
                <Mail size={14} aria-hidden="true" /> Email
              </a>
              <a href={DOCS_URL} target="_blank" rel="noreferrer">
                <BookOpen size={14} aria-hidden="true" /> Technical docs
              </a>
            </nav>
          </div>
          <p className="landing-footer-legal">
            Tally is free, open-source software provided as-is, without warranty or liability. Your habit
            data stays on your device unless you export or share it.
          </p>
        </footer>
      </div>
    </div>
  );
}
