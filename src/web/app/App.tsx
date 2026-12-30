import { BarChart3, CheckCircle2, Settings } from "lucide-react";
import { Navigate, NavLink, Route, Routes, useLocation, useParams } from "react-router-dom";
import { lazy, Suspense, useEffect } from "react";
import { useTallyData } from "../hooks/useLiveData";
import { useSync } from "../hooks/useSync";
import { themes } from "../theme/theme";
import { LandingPage } from "../features/landing/LandingPage";
import { HomeView } from "../features/habits/HomeView";
import { SettingsView } from "../features/settings/SettingsView";

const HabitDetailView = lazy(() =>
  import("../features/habits/HabitDetailView").then((module) => ({ default: module.HabitDetailView }))
);
const StatisticsView = lazy(() =>
  import("../features/statistics/StatisticsView").then((module) => ({ default: module.StatisticsView }))
);

function LegacyHabitRedirect() {
  const { id } = useParams();
  return <Navigate replace to={id ? `/app/habits/${id}` : "/app"} />;
}

export function App() {
  const { habits, settings, syncAccount, loading, refresh } = useTallyData();
  const sync = useSync(syncAccount);
  const location = useLocation();

  useEffect(() => {
    const vars = themes[settings.selectedTheme];
    Object.entries(vars).forEach(([key, value]) => document.documentElement.style.setProperty(key, value));
    document.querySelector("meta[name='theme-color']")?.setAttribute("content", vars["--dark"]);
  }, [settings.selectedTheme]);

  if (location.pathname === "/") return <LandingPage />;

  if (loading) return <main className="loading-screen">Tally</main>;

  return (
    <div className="app-shell">
      <Suspense fallback={<main className="loading-screen">Loading...</main>}>
        <Routes>
          <Route path="/app" element={<HomeView habits={habits} settings={settings} refresh={refresh} />} />
          <Route path="/app/habits/:id" element={<HabitDetailView habits={habits} settings={settings} refresh={refresh} />} />
          <Route path="/app/stats" element={<StatisticsView habits={habits} settings={settings} />} />
          <Route path="/app/settings" element={<SettingsView habits={habits} settings={settings} syncAccount={syncAccount} sync={sync} refresh={refresh} />} />
          <Route path="/habits/:id" element={<LegacyHabitRedirect />} />
          <Route path="/stats" element={<Navigate replace to="/app/stats" />} />
          <Route path="/settings" element={<Navigate replace to="/app/settings" />} />
          <Route path="*" element={<Navigate replace to="/app" />} />
        </Routes>
      </Suspense>
      <nav className="bottom-tabs" aria-label="Main navigation">
        <NavLink to="/app" end><CheckCircle2 /> Habits</NavLink>
        <NavLink to="/app/stats"><BarChart3 /> Stats</NavLink>
        <NavLink to="/app/settings"><Settings /> Settings</NavLink>
      </nav>
    </div>
  );
}
