import {
  AlarmClock,
  BedDouble,
  BookOpen,
  Brain,
  CheckCircle2,
  Coffee,
  CreditCard,
  Dumbbell,
  Gamepad2,
  Heart,
  Leaf,
  Moon,
  Music,
  Pencil,
  Pill,
  Plus,
  Stethoscope,
  Sun,
  Utensils,
  Star,
  Droplets,
  PersonStanding
} from "lucide-react";

const map = {
  "checkmark.circle": CheckCircle2,
  "star.fill": Star,
  "heart.fill": Heart,
  "book.fill": BookOpen,
  "figure.run": PersonStanding,
  "drop.fill": Droplets,
  "moon.fill": Moon,
  "sun.max.fill": Sun,
  "brain.head.profile": Brain,
  "dumbbell.fill": Dumbbell,
  "fork.knife": Utensils,
  "cup.and.saucer.fill": Coffee,
  "bed.double.fill": BedDouble,
  pencil: Pencil,
  "music.note": Music,
  "gamecontroller.fill": Gamepad2,
  "leaf.fill": Leaf,
  "pills.fill": Pill,
  "cross.case.fill": Stethoscope,
  "creditcard.fill": CreditCard,
  "figure.cooldown": PersonStanding,
  "drop.triangle": Droplets,
  alarm: AlarmClock
};

export function SymbolIcon({ name, size = 22 }: { name: string; size?: number }) {
  const Icon = map[name as keyof typeof map] ?? Plus;
  return <Icon aria-hidden="true" size={size} strokeWidth={2.2} />;
}
