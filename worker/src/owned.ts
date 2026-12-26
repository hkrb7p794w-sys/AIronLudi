/**
 * Verzeichnis der Einträge in Workers KV, die einer Person gehören (geteilte Mahlzeiten, Koch-Freigaben, gekoppelte
 * Uhren). KV kann nicht nach Besitzer suchen; ohne Verzeichnis blieben sie nach dem Löschen des Kontos liegen.
 */
import { ensureSchema, type SqlDatabase } from "./db";

export interface OwnedStore {
  delete(key: string): Promise<void>;
}

/** So viele gültige Einträge je Art (`share:`, `cook:`, `watch:device:`) darf eine Person haben. */
export const MAX_OWNED = 100;

export async function ownedCount(
  db: SqlDatabase,
  owners: string[],
  prefix: string,
  now: number,
): Promise<number> {
  await ensureSchema(db);
  const row = await db
    .prepare(
      `SELECT COUNT(*) AS n FROM owned_keys WHERE owner IN (${owners.map(() => "?").join(", ")})
       AND substr(key, 1, ?) = ? AND expires_at > ?`,
    )
    .bind(...owners, prefix.length, prefix, now)
    .first<{ n: number }>();
  return row?.n ?? 0;
}

export async function rememberOwned(
  db: SqlDatabase,
  key: string,
  owner: string,
  expiresAt: number,
): Promise<void> {
  await ensureSchema(db);
  await db
    .prepare(
      `INSERT INTO owned_keys (key, owner, expires_at) VALUES (?, ?, ?)
       ON CONFLICT(key) DO UPDATE SET owner = excluded.owner, expires_at = excluded.expires_at`,
    )
    .bind(key, owner, expiresAt)
    .run();
}

export async function forgetOwned(db: SqlDatabase, key: string): Promise<void> {
  await ensureSchema(db);
  await db.prepare("DELETE FROM owned_keys WHERE key = ?").bind(key).run();
}

/** Alles einer Person entfernen (Konto gelöscht). Erst KV, dann das Verzeichnis: Ein Fehler lässt sich wiederholen. */
export async function removeOwned(db: SqlDatabase, store: OwnedStore, owner: string): Promise<void> {
  await ensureSchema(db);
  const { results } = await db
    .prepare("SELECT key FROM owned_keys WHERE owner = ?")
    .bind(owner)
    .all<{ key: string }>();
  for (const { key } of results) await store.delete(key);
  await db.prepare("DELETE FROM owned_keys WHERE owner = ?").bind(owner).run();
}
