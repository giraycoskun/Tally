import { randomBytes, randomUUID, createHash } from "node:crypto";
import { Algorithm, hash, verify } from "@node-rs/argon2";

const crockfordAlphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
const syncCodePattern = /^TALLY-[0-9ABCDEFGHJKMNPQRSTVWXYZ]{4}(?:-[0-9ABCDEFGHJKMNPQRSTVWXYZ]{4}){5}-[0-9ABCDEFGHJKMNPQRSTVWXYZ]{2}$/;

export function normalizeUsername(username: string): string {
  return username.trim().toLowerCase();
}

export function validateNormalizedUsername(username: string): boolean {
  return /^[a-z0-9][a-z0-9_]{2,31}$/.test(username);
}

function encodeCrockford(bytes: Buffer): string {
  let bits = 0;
  let value = 0;
  let output = "";
  for (const byte of bytes) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      output += crockfordAlphabet[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) {
    output += crockfordAlphabet[(value << (5 - bits)) & 31];
  }
  return output;
}

export function generateSyncCode(): string {
  const encoded = encodeCrockford(randomBytes(16));
  return `TALLY-${encoded.replace(/(.{4})/g, "$1-").replace(/-$/, "")}`;
}

export function normalizeSyncCode(code: string): string {
  const upper = code.trim().toUpperCase();
  const body = upper.startsWith("TALLY-") ? upper.slice("TALLY-".length) : upper;
  return `TALLY-${body.replace(/[ILO]/g, (char) => ({ I: "1", L: "1", O: "0" })[char] ?? char)}`;
}

export function validateSyncCode(code: string): boolean {
  return syncCodePattern.test(normalizeSyncCode(code));
}

export async function hashSyncCode(code: string): Promise<string> {
  return hash(normalizeSyncCode(code), {
    algorithm: Algorithm.Argon2id,
    memoryCost: 19456,
    timeCost: 2,
    parallelism: 1
  });
}

export async function verifySyncCode(hashValue: string, code: string): Promise<boolean> {
  return verify(hashValue, normalizeSyncCode(code));
}

export function generateSessionToken(): string {
  return encodeCrockford(randomBytes(32));
}

export function hashSessionToken(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

export function createId(): string {
  return randomUUID();
}
