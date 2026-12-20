import { BarChart3, CheckCircle2, Settings } from "lucide-react";
import { NavLink, Route, Routes } from "react-router-dom";
import { lazy, Suspense, useEffect } from "react";
import { useTallyData } from "../hooks/useLiveData";
import { themes } from "../theme/theme";
import { HomeView } from "../features/habits/HomeView";
import { SettingsView } from "../features/settings/SettingsView";

const HabitDetailView = lazy(() =>
  import("../features/habits/HabitDetailView").then((module) => ({ default: module.HabitDetailView }))
);
const StatisticsView = lazy(() =>
  import("../features/statistics/StatisticsView").then((module) => ({ default: module.StatisticsView }))
);

export function App() {
  const { habits, settings, syncAccount, loading, refresh } = useTallyData();

  useEffect(() => {
    const vars = themes[settings.selectedTheme];
    Object.entries(vars).forEach(([key, value]) => document.documentElement.style.setProperty(key, value));
    document.querySelector("meta[name='theme-color']")?.setAttribute("content", vars["--dark"]);
  }, [settings.selectedTheme]);

  if (loading) return <main className="loading-screen">Tally</main>;

  return (
    <div className="app-shell">
      <Suspense fallback={<main className="loading-screen">Loading...</main>}>
        <Routes>
          <Route path="/" element={<HomeView habits={habits} settings={settings} refresh={refresh} />} />
          <Route path="/habits/:id" element={<HabitDetailView habits={habits} settings={settings} refresh={refresh} />} />
          <Route path="/stats" element={<StatisticsView habits={habits} settings={settings} />} />
          <Route path="/settings" element={<SettingsView habits={habits} settings={settings} syncAccount={syncAccount} refresh={refresh} />} />
        </Routes>
      </Suspense>
      <nav className="bottom-tabs" aria-label="Main navigation">
        <NavLink to="/"><CheckCircle2 /> Habits</NavLink>
        <NavLink to="/stats"><BarChart3 /> Stats</NavLink>
        <NavLink to="/settings"><Settings /> Settings</NavLink>
      </nav>
    </div>
  );
}
