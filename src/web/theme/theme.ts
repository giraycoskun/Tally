import type { ThemeName } from "../models/habit";

export const themes: Record<ThemeName, Record<string, string>> = {
  Purple: {
    "--surface": "#1F1B2E",
    "--dark": "#2A2438",
    "--card": "#352F44",
    "--medium": "#3D3552",
    "--light": "#B8A9D9",
    "--accent": "#C4B5E0",
    "--primary": "#9B8AC4"
  },
  Blue: {
    "--surface": "#1B1F2E",
    "--dark": "#242A38",
    "--card": "#2F3544",
    "--medium": "#353D52",
    "--light": "#A9B8D9",
    "--accent": "#B5C4E0",
    "--primary": "#8A9BC4"
  },
  Green: {
    "--surface": "#1B2E1F",
    "--dark": "#24382A",
    "--card": "#2F4435",
    "--medium": "#35523D",
    "--light": "#A9D9B8",
    "--accent": "#B5E0C4",
    "--primary": "#8AC49B"
  },
  Orange: {
    "--surface": "#2E251B",
    "--dark": "#382E24",
    "--card": "#443B2F",
    "--medium": "#524535",
    "--light": "#D9C4A9",
    "--accent": "#E0D1B5",
    "--primary": "#C4B08A"
  },
  Teal: {
    "--surface": "#1B2E2E",
    "--dark": "#243838",
    "--card": "#2F4444",
    "--medium": "#355252",
    "--light": "#A9D9D9",
    "--accent": "#B5E0E0",
    "--primary": "#8AC4C4"
  }
};

export const themeNames = Object.keys(themes) as ThemeName[];
