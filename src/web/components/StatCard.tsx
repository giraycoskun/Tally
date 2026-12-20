import type { ReactNode } from "react";

export function StatCard({ title, value, icon, color }: { title: string; value: string; icon: ReactNode; color?: string }) {
  return (
    <article className="stat-card">
      <span className="stat-icon" style={{ color }}>
        {icon}
      </span>
      <strong>{value}</strong>
      <span>{title}</span>
    </article>
  );
}
