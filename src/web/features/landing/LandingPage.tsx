import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import {
  AlarmClock,
  ArrowRight,
  BarChart3,
  CalendarDays,
  Check,
  CheckCircle2,
  Download,
  Flame,
  Github,
  LayoutGrid,
  Palette,
  ShieldCheck,
  Smartphone,
  Target,
  TrendingUp
} from "lucide-react";
import { ContributionGrid } from "../../components/ContributionGrid";
import { SymbolIcon } from "../../components/SymbolIcon";
import { completionsThisWeek, currentStreak, frequencyLabel } from "../../services/habitLogic";
import { behaviorCurve } from "../../services/statistics";
import type { HabitWithEntries } from "../../models/habit";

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

function localNoonIso(now: Date, daysAgo: number): string {
  return new Date(now.getFullYear(), now.getMonth(), now.getDate() - daysAgo, 12).toISOString();
}

function buildPreviewHabits(now: Date): HabitWithEntries[] {
  const readDays = Array.from({ length: 140 }, (_, daysAgo) => daysAgo).filter(
    (daysAgo) => daysAgo <= 13 || (daysAgo % 7 !== 5 && daysAgo % 11 !== 3)
  );
  const exerciseDays = Array.from({ length: 140 }, (_, daysAgo) => daysAgo).filter(
    (daysAgo) => daysAgo <= 1 || daysAgo % 7 === 0 || daysAgo % 7 === 2 || daysAgo % 7 === 4
  );
  return [
    {
      id: "landing-read",
      name: "Read 20 pages",
      icon: "book.fill",
      colorHex: "#9C27B0",
      createdAt: localNoonIso(now, 140),
      reminderTime: null,
      reminderTimes: [],
      reminderEnabled: false,
      frequency: "Daily",
      targetPerWeek: 7,
      dailyTarget: 1,
      sortOrder: 0,
      reminderType: "Single",
      periodicStartTime: null,
      periodicEndTime: null,
      periodicIntervalHours: 2,
      entries: readDays.map((daysAgo, index) => ({
        id: `landing-read-${index}`,
        habitId: "landing-read",
        date: localNoonIso(now, daysAgo),
        completed: true,
        count: 1
      }))
    },
    {
      id: "landing-exercise",
      name: "Exercise",
      icon: "dumbbell.fill",
      colorHex: "#4CAF50",
      createdAt: localNoonIso(now, 140),
      reminderTime: null,
      reminderTimes: [],
      reminderEnabled: false,
      frequency: "Weekly",
      targetPerWeek: 3,
      dailyTarget: 1,
      sortOrder: 1,
      reminderType: "Single",
      periodicStartTime: null,
      periodicEndTime: null,
      periodicIntervalHours: 2,
      entries: exerciseDays.map((daysAgo, index) => ({
        id: `landing-exercise-${index}`,
        habitId: "landing-exercise",
        date: localNoonIso(now, daysAgo),
        completed: true,
        count: 1
      }))
    }
  ];
}

const features = [
  {
    icon: LayoutGrid,
    title: "Contribution grids that make progress visible",
    body: "Every habit gets a GitHub-style activity grid. Tap any past day to adjust it and watch consistency fill in."
  },
  {
    icon: Target,
    title: "Daily and weekly goals that fit real life",
    body: "Track a single check-in, a multi-step daily target, or a weekly goal from one to six times per week."
  },
  {
    icon: BarChart3,
    title: "Statistics without the guilt",
    body: "Streaks, completion rates, rankings, weekly totals and a behavior strength curve show momentum over time."
  },
  {
    icon: AlarmClock,
    title: "Reminder windows your way",
    body: "Plan once-a-day times or periodic intervals. Native iOS delivers them; the PWA keeps your settings and requests permission where supported."
  },
  {
    icon: Palette,
    title: "Five matte themes and a flexible day boundary",
    body: "Choose a palette and decide when your day resets, from midnight to 6 AM, for late-night check-ins."
  },
  {
    icon: ShieldCheck,
    title: "Local-first and yours to move",
    body: "Habits live in your browser with IndexedDB. Export or import JSON anytime and keep using Tally offline."
  }
];

const dailyLoop = [
  {
    number: "01",
    title: "Shape the habit",
    body: "Name it, pick an icon and color, choose daily or weekly targets, and configure reminder windows."
  },
  {
    number: "02",
    title: "Show up from Today",
    body: "Quick-complete from the home screen or open a habit to log multiple reps and browse the grid."
  },
  {
    number: "03",
    title: "See the pattern",
    body: "Open Statistics for streaks, rankings and the behavior curve, or reorder habits to match your routine."
  }
];

const installSteps = [
  {
    step: "1",
    title: "Open this page on your phone",
    body: "Use Safari on iPhone or Chrome on Android. The app installs straight from the browser."
  },
  {
    step: "2",
    title: "Choose Add to Home Screen",
    body: "Tap Share then Add to Home Screen on iOS, or pick Install app from the browser menu."
  },
  {
    step: "3",
    title: "Launch Tally offline",
    body: "The installed app opens in its own window and keeps your habits in IndexedDB on this device."
  }
];

export function LandingPage() {
  const { canInstall, isInstalled, promptInstall } = useInstallPrompt();
  const [installHint, setInstallHint] = useState<string | null>(null);
  const now = useMemo(() => new Date(), []);
  const previewHabits = useMemo(() => buildPreviewHabits(now), [now]);
  const readHabit = previewHabits[0];
  const exerciseHabit = previewHabits[1];
  const readStreak = currentStreak(readHabit, now, 0);
  const readStrength = Math.round(
    (behaviorCurve(readHabit, now, 0).filter((point) => point.kind === "actual").at(-1)?.strength ?? 0) * 100
  );
  const exerciseWeek = completionsThisWeek(exerciseHabit, now, 0);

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

  function scrollToInstall() {
    document.getElementById("install")?.scrollIntoView({ behavior: "smooth", block: "start" });
  }

  return (
    <main className="landing">
      <header className="landing-nav">
        <Link to="/" className="landing-brand" aria-label="Tally home">
          <img src="/favicon.svg" alt="" width={36} height={36} />
          <span>Tally</span>
        </Link>
        <nav className="landing-nav-links" aria-label="Landing navigation">
          <a href="#features">Features</a>
          <a href="#install">Install</a>
          <a href="https://giraycoskun.github.io/Tally/" target="_blank" rel="noreferrer">
            Docs
          </a>
          <a href="https://github.com/giraycoskun/Tally" target="_blank" rel="noreferrer">
            GitHub
          </a>
          <Link to="/app" className="primary-button landing-nav-cta">
            Open app
          </Link>
        </nav>
      </header>

      <section className="landing-hero" aria-labelledby="landing-heading">
        <div className="landing-hero-copy">
          <span className="landing-eyebrow">
            <CalendarDays size={14} /> Local-first habit tracker
          </span>
          <h1 id="landing-heading">
            Small habits,
            <br />
            <span>visible progress.</span>
          </h1>
          <p className="landing-lede">
            Tally turns your routines into clear evidence of showing up. Track daily and weekly habits with
            contribution grids, streaks and honest statistics, all stored on your device.
          </p>
          <div className="landing-actions">
            <Link to="/app" className="primary-button landing-button landing-cta">
              Open Tally <ArrowRight size={18} />
            </Link>
            {!isInstalled ? (
              <button
                type="button"
                className="secondary-button landing-button"
                onClick={canInstall ? () => void handleInstall() : scrollToInstall}
              >
                <Download size={17} /> Install app
              </button>
            ) : (
              <span className="landing-installed-badge">
                <CheckCircle2 size={16} /> Installed on this device
              </span>
            )}
          </div>
          <ul className="landing-proof">
            <li>
              <Check size={15} /> Works offline
            </li>
            <li>
              <Check size={15} /> No account required
            </li>
            <li>
              <Check size={15} /> Free and open source
            </li>
          </ul>
        </div>

        <div className="landing-hero-visual" aria-label="Preview of Tally">
          <div className="landing-preview-shell">
            <div className="landing-preview-bar">
              <span className="landing-preview-brand">
                <img src="/favicon.svg" alt="" width={22} height={22} />
                Tally
              </span>
              <span className="landing-preview-pill">Today 2/2</span>
            </div>
            <div className="landing-quick-row">
              {previewHabits.map((habit) => (
                <div className="landing-quick-item" key={habit.id}>
                  <span style={{ color: habit.colorHex, backgroundColor: `${habit.colorHex}2d`, borderColor: habit.colorHex }}>
                    <SymbolIcon name={habit.icon} size={18} />
                  </span>
                  <em>{habit.name.split(" ")[0]}</em>
                </div>
              ))}
            </div>
            {previewHabits.map((habit) => (
              <article className="landing-preview-habit" key={habit.id}>
                <div className="landing-preview-habit-head">
                  <span className="landing-habit-icon" style={{ color: habit.colorHex, backgroundColor: `${habit.colorHex}2d` }}>
                    <SymbolIcon name={habit.icon} size={18} />
                  </span>
                  <div>
                    <strong>{habit.name}</strong>
                    <span>
                      {frequencyLabel(habit)} ·{" "}
                      {habit.id === "landing-read" ? `${readStreak} day streak` : `${exerciseWeek}/${habit.targetPerWeek} this week`}
                    </span>
                  </div>
                  <span className="landing-preview-check" aria-hidden="true">
                    <Check size={15} />
                  </span>
                </div>
                <ContributionGrid habit={habit} now={now} daySwitchHour={0} compact />
              </article>
            ))}
          </div>
          <div className="landing-float landing-float-streak">
            <span className="landing-float-icon is-streak">
              <Flame size={16} />
            </span>
            <div>
              <strong>{readStreak} day streak</strong>
              <span>Read 20 pages</span>
            </div>
          </div>
          <div className="landing-float landing-float-strength">
            <span className="landing-float-icon is-strength">
              <TrendingUp size={16} />
            </span>
            <div>
              <strong>{readStrength}% behavior strength</strong>
              <span>Building momentum</span>
            </div>
          </div>
        </div>
      </section>

      <section className="landing-section" id="features" aria-labelledby="features-heading">
        <div className="landing-section-head">
          <span className="landing-eyebrow">Built for consistency</span>
          <h2 id="features-heading">Everything you need to keep going.</h2>
          <p>
            Tally stays out of the way while giving you enough signal to understand your routines. No streaks
            to buy back, no cluttered dashboards, no data leaving your browser.
          </p>
        </div>
        <div className="landing-feature-grid">
          {features.map((feature) => {
            const Icon = feature.icon;
            return (
              <article className="landing-feature-card" key={feature.title}>
                <span className="landing-feature-icon">
                  <Icon size={20} />
                </span>
                <h3>{feature.title}</h3>
                <p>{feature.body}</p>
              </article>
            );
          })}
        </div>
      </section>

      <section className="landing-loop" aria-labelledby="loop-heading">
        <div className="landing-loop-inner">
          <div className="landing-section-head">
            <span className="landing-eyebrow">The daily loop</span>
            <h2 id="loop-heading">Pick it up. Check it off. See it add up.</h2>
            <p>Three small steps keep the habit tracker fast enough to use every day.</p>
          </div>
          <ol className="landing-steps">
            {dailyLoop.map((item) => (
              <li key={item.number}>
                <span className="landing-step-number">{item.number}</span>
                <h3>{item.title}</h3>
                <p>{item.body}</p>
              </li>
            ))}
          </ol>
        </div>
      </section>

      <section className="landing-install" id="install" aria-labelledby="install-heading">
        <div className="landing-install-card">
          <div className="landing-install-copy">
            <span className="landing-eyebrow">
              <Download size={14} /> Installable PWA
            </span>
            <h2 id="install-heading">Keep Tally one tap away.</h2>
            <p>
              Install the web app for a standalone window, home-screen icon and offline access. Your habits stay
              in this browser&apos;s IndexedDB and update instantly as you check in.
            </p>
            {isInstalled ? (
              <div className="landing-install-actions">
                <Link to="/app" className="primary-button landing-button landing-cta">
                  Open Tally <ArrowRight size={18} />
                </Link>
                <span className="landing-installed-badge">
                  <CheckCircle2 size={16} /> Installed on this device
                </span>
              </div>
            ) : (
              <div className="landing-install-actions">
                <button type="button" className="primary-button landing-button landing-cta" onClick={() => void handleInstall()}>
                  <Download size={17} /> Install Tally
                </button>
                {installHint ? (
                  <p className="landing-install-hint" role="status">
                    {installHint}
                  </p>
                ) : null}
              </div>
            )}
            <div className="landing-ios-note">
              <Smartphone size={18} />
              <p>
                Prefer native? Tally also ships as a SwiftUI app for iOS 17+ through AltStore and SideStore.{" "}
                <a href="https://github.com/giraycoskun/Tally/tree/main/ios" target="_blank" rel="noreferrer">
                  Learn more
                </a>
              </p>
            </div>
          </div>
          <div className="landing-install-panel">
            <h3>Add Tally to your home screen</h3>
            <ol className="landing-install-steps">
              {installSteps.map((item) => (
                <li key={item.step}>
                  <span>{item.step}</span>
                  <div>
                    <strong>{item.title}</strong>
                    <p>{item.body}</p>
                  </div>
                </li>
              ))}
            </ol>
          </div>
        </div>
      </section>

      <footer className="landing-footer">
        <div className="landing-footer-inner">
          <div>
            <Link to="/" className="landing-brand">
              <img src="/favicon.svg" alt="" width={32} height={32} />
              <span>Tally</span>
            </Link>
            <p>Local-first habit tracking. Your routines, your device.</p>
          </div>
          <div className="landing-footer-links">
            <Link to="/app">Open app</Link>
            <a href="#features">Features</a>
            <a href="#install">Install</a>
            <a href="https://giraycoskun.github.io/Tally/" target="_blank" rel="noreferrer">
              Docs
            </a>
            <a href="https://github.com/giraycoskun/Tally" target="_blank" rel="noreferrer">
              <Github size={15} /> GitHub
            </a>
            <span className="landing-version">v{__APP_VERSION__}</span>
          </div>
        </div>
      </footer>
    </main>
  );
}
