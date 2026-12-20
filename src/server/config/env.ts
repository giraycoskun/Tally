import { z } from "zod";

const envSchema = z.object({
  NODE_ENV: z.enum(["development", "test", "production"]).default("development"),
  HOST: z.string().min(1).default("127.0.0.1"),
  PORT: z.coerce.number().int().positive().max(65535).default(3000),
  DATABASE_PATH: z.string().min(1).default("./data/tally.sqlite"),
  SESSION_DAYS: z.coerce.number().int().min(1).max(365).default(60),
  ALLOW_REGISTRATION: z.enum(["true", "false"]).default("true").transform((value) => value === "true"),
  TRUST_PROXY: z.string().default(""),
  LOG_LEVEL: z.enum(["fatal", "error", "warn", "info", "debug", "trace", "silent"]).default("info")
});

export type ServerEnv = z.infer<typeof envSchema>;

export function loadEnv(source: NodeJS.ProcessEnv = process.env): ServerEnv {
  return envSchema.parse(source);
}
