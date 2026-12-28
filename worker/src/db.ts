/**
 * SQL-Datenbank für Konten, Freunde und Feed: Cloudflare D1 „coach-social“ (Binding `DB`, SQLite).
 *
 * Das Schema legt der Worker selbst an (`CREATE TABLE IF NOT EXISTS`, einmal je Isolate), damit der Deploy keine
 * Migrationen und keine zusätzlichen Token-Rechte braucht. Neue Spalten kommen nur als neue Tabellen oder mit
 * `ALTER TABLE` in `MIGRATIONS` dazu – nie bestehende Tabellen umbauen.
 *
 * Gratis-Plan (Cloudflare-Doku D1 Pricing, Stand 10/2026): 5 Mio. gelesene und 100.000 geschriebene Zeilen am Tag,
 * 5 GB Speicher. Darüber schlagen Abfragen bis 00:00 UTC fehl; gespeicherte Daten bleiben erhalten.
 */

/** Das Nötigste aus `D1Database`; in Tests ersetzt durch SQLite aus Node (`test/sqlite.ts`). */
export interface SqlStatement {
  bind(...values: unknown[]): SqlStatement;
  first<T = Record<string, unknown>>(): Promise<T | null>;
  all<T = Record<string, unknown>>(): Promise<{ results: T[] }>;
  run(): Promise<{ meta?: { changes?: number } }>;
}

export interface SqlDatabase {
  prepare(sql: string): SqlStatement;
  batch(statements: SqlStatement[]): Promise<unknown[]>;
}

const SCHEMA = [
  `CREATE TABLE IF NOT EXISTS accounts (
    id TEXT PRIMARY KEY,
    username TEXT NOT NULL UNIQUE,
    display_name TEXT NOT NULL,
    pw_hash TEXT NOT NULL,
    recovery_hash TEXT NOT NULL,
    is_admin INTEGER NOT NULL DEFAULT 0,
    invited_by TEXT,
    guest_id TEXT UNIQUE,
    created_at INTEGER NOT NULL,
    failed_logins INTEGER NOT NULL DEFAULT 0,
    locked_until INTEGER NOT NULL DEFAULT 0
  )`,
  `CREATE TABLE IF NOT EXISTS sessions (
    token_hash TEXT PRIMARY KEY,
    account_id TEXT NOT NULL,
    device TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    last_used INTEGER NOT NULL
  )`,
  "CREATE INDEX IF NOT EXISTS sessions_account ON sessions(account_id)",
  `CREATE TABLE IF NOT EXISTS invites (
    code TEXT PRIMARY KEY,
    created_by TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    expires_at INTEGER NOT NULL,
    used_by TEXT
  )`,
  "CREATE INDEX IF NOT EXISTS invites_creator ON invites(created_by)",
  // Anmelden mit Apple oder Google (sso.ts): nur die Kennung des Anbieters, keine E-Mail.
  `CREATE TABLE IF NOT EXISTS identities (
    provider TEXT NOT NULL,
    subject TEXT NOT NULL,
    account_id TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (provider, subject)
  )`,
  "CREATE INDEX IF NOT EXISTS identities_account ON identities(account_id)",
  // KI-Zähler offener Konten (quota.ts): je Person nur ein Hash, je nach Zeitraum bis zu 400 Tage.
  `CREATE TABLE IF NOT EXISTS ai_quota (
    bucket TEXT PRIMARY KEY,
    used INTEGER NOT NULL,
    expires_at INTEGER NOT NULL
  )`,
  "CREATE INDEX IF NOT EXISTS ai_quota_expires ON ai_quota(expires_at)",
  "CREATE TABLE IF NOT EXISTS daily_salts (day TEXT PRIMARY KEY, salt TEXT NOT NULL)",
  // Abos der Store-Ausgabe (purchases.ts): ein Kauf gehört zu genau einem Konto.
  `CREATE TABLE IF NOT EXISTS purchases (
    store TEXT NOT NULL,
    id TEXT NOT NULL,
    account_id TEXT NOT NULL,
    expires_at INTEGER NOT NULL,
    checked_at INTEGER NOT NULL,
    PRIMARY KEY (store, id)
  )`,
  "CREATE INDEX IF NOT EXISTS purchases_account ON purchases(account_id)",
  // Freunde (social.ts): ein Eintrag je Paar, a < b.
  `CREATE TABLE IF NOT EXISTS friendships (
    a TEXT NOT NULL,
    b TEXT NOT NULL,
    status TEXT NOT NULL,
    requested_by TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (a, b)
  )`,
  "CREATE INDEX IF NOT EXISTS friendships_b ON friendships(b)",
  `CREATE TABLE IF NOT EXISTS blocks (
    blocker TEXT NOT NULL,
    blocked TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (blocker, blocked)
  )`,
  "CREATE INDEX IF NOT EXISTS blocks_blocked ON blocks(blocked)",
  `CREATE TABLE IF NOT EXISTS posts (
    id TEXT PRIMARY KEY,
    author TEXT NOT NULL,
    kind TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    payload TEXT NOT NULL
  )`,
  "CREATE INDEX IF NOT EXISTS posts_author_time ON posts(author, created_at)",
  // Alle Werte eines geteilten Trainings (seit 06.12.2026), getrennt vom Beitrag: Der Feed bleibt klein, die App lädt
  // sie erst beim Öffnen des Beitrags.
  `CREATE TABLE IF NOT EXISTS post_details (
    post_id TEXT PRIMARY KEY,
    detail TEXT NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS reactions (
    post_id TEXT NOT NULL,
    account_id TEXT NOT NULL,
    emoji TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (post_id, account_id)
  )`,
  `CREATE TABLE IF NOT EXISTS comments (
    id TEXT PRIMARY KEY,
    post_id TEXT NOT NULL,
    author TEXT NOT NULL,
    text TEXT NOT NULL,
    created_at INTEGER NOT NULL
  )`,
  "CREATE INDEX IF NOT EXISTS comments_post ON comments(post_id, created_at)",
  // Spielelemente (game.ts).
  `CREATE TABLE IF NOT EXISTS scores (
    account_id TEXT NOT NULL,
    week TEXT NOT NULL,
    week_points INTEGER NOT NULL,
    total_points INTEGER NOT NULL,
    streak INTEGER NOT NULL,
    day_streak INTEGER NOT NULL,
    level INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY (account_id, week)
  )`,
  // Trophäen (trophies.ts): eine Zeile je Konto, `items` ist JSON {Kennung: Tag}.
  `CREATE TABLE IF NOT EXISTS trophies (
    account_id TEXT PRIMARY KEY,
    items TEXT NOT NULL,
    updated_at INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS challenges (
    id TEXT PRIMARY KEY,
    creator TEXT NOT NULL,
    title TEXT NOT NULL,
    metric TEXT NOT NULL,
    week TEXT NOT NULL,
    created_at INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS challenge_members (
    challenge_id TEXT NOT NULL,
    account_id TEXT NOT NULL,
    status TEXT NOT NULL,
    progress REAL NOT NULL DEFAULT 0,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY (challenge_id, account_id)
  )`,
  "CREATE INDEX IF NOT EXISTS challenge_members_account ON challenge_members(account_id)",
  // Squads in AIronQuads (squads.ts): gemeinsame Fahrten und der letzte Stand jedes Mitglieds.
  `CREATE TABLE IF NOT EXISTS squads (
    id TEXT PRIMARY KEY,
    code TEXT NOT NULL UNIQUE,
    host TEXT NOT NULL,
    title TEXT NOT NULL,
    route TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    expires_at INTEGER NOT NULL,
    start_at INTEGER,
    ended INTEGER NOT NULL DEFAULT 0
  )`,
  "CREATE INDEX IF NOT EXISTS squads_host ON squads(host)",
  `CREATE TABLE IF NOT EXISTS squad_members (
    squad_id TEXT NOT NULL,
    account_id TEXT NOT NULL,
    status TEXT NOT NULL,
    state TEXT,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY (squad_id, account_id)
  )`,
  "CREATE INDEX IF NOT EXISTS squad_members_account ON squad_members(account_id)",
  // Geplante Squads mit fester Startzeit (Events); `public = 1`: für alle mit Konto in der Liste.
  `CREATE TABLE IF NOT EXISTS squad_events (
    squad_id TEXT PRIMARY KEY,
    public INTEGER NOT NULL DEFAULT 0,
    start_at INTEGER NOT NULL
  )`,
  "CREATE INDEX IF NOT EXISTS squad_events_start ON squad_events(start_at)",
  // Geteilte Strecken in AIronQuads (shared-routes.ts): für alle mit Konto sichtbar.
  `CREATE TABLE IF NOT EXISTS shared_routes (
    id TEXT PRIMARY KEY,
    owner TEXT NOT NULL,
    course TEXT,
    title TEXT NOT NULL,
    route TEXT NOT NULL,
    length REAL NOT NULL,
    gain REAL NOT NULL,
    loop INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
  )`,
  "CREATE INDEX IF NOT EXISTS shared_routes_owner ON shared_routes(owner)",
  "CREATE INDEX IF NOT EXISTS shared_routes_created ON shared_routes(created_at)",
  // Mit Freunden geteilte Workouts (shared-workouts.ts); die Kennung gilt je Person.
  `CREATE TABLE IF NOT EXISTS shared_workouts (
    owner TEXT NOT NULL,
    id TEXT NOT NULL,
    title TEXT NOT NULL,
    blocks TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (owner, id)
  )`,
  // Gemeldete Inhalte (reports.ts); `handled_at` 0 heißt offen.
  // Vom Betreiber gesperrte Konten: keine Anmeldung mehr (reports.ts).
  `CREATE TABLE IF NOT EXISTS suspensions (
    account_id TEXT PRIMARY KEY,
    created_at INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS reports (
    reporter TEXT NOT NULL,
    kind TEXT NOT NULL,
    item TEXT NOT NULL,
    author TEXT NOT NULL,
    reason TEXT NOT NULL,
    excerpt TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    handled_at INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (reporter, kind, item)
  )`,
  // Offene Kopplungscodes der Uhr (watch.ts), 15 Minuten gültig; `origin` ist ein Hash zum Begrenzen, keine Adresse.
  `CREATE TABLE IF NOT EXISTS watch_codes (
    code TEXT PRIMARY KEY,
    device TEXT NOT NULL UNIQUE,
    origin TEXT NOT NULL,
    expires_at INTEGER NOT NULL
  )`,
  // Einträge in KV, die einer Person gehören (owned.ts); `owner` ist `principalKey`.
  `CREATE TABLE IF NOT EXISTS owned_keys (
    key TEXT PRIMARY KEY,
    owner TEXT NOT NULL,
    expires_at INTEGER NOT NULL
  )`,
  "CREATE INDEX IF NOT EXISTS owned_keys_owner ON owned_keys(owner)",
  // Freiwillige Statistik (statistics.ts): nur Summen, nichts je Person.
  `CREATE TABLE IF NOT EXISTS statistics (
    month TEXT NOT NULL,
    question TEXT NOT NULL,
    answer TEXT NOT NULL,
    count INTEGER NOT NULL,
    PRIMARY KEY (month, question, answer)
  )`,
];

const MIGRATIONS = ["ALTER TABLE purchases ADD COLUMN retry_at INTEGER NOT NULL DEFAULT 0"];

async function migrate(db: SqlDatabase): Promise<void> {
  for (const sql of MIGRATIONS) {
    try {
      await db.prepare(sql).run();
    } catch (error) {
      if (!String(error).includes("duplicate column name")) throw error;
    }
  }
}

const ready = new WeakMap<SqlDatabase, Promise<void>>();

/** Legt fehlende Tabellen an; nur der erste Aufruf je Datenbank und Isolate kostet etwas. */
export function ensureSchema(db: SqlDatabase): Promise<void> {
  let promise = ready.get(db);
  if (!promise) {
    promise = db.batch(SCHEMA.map((sql) => db.prepare(sql))).then(() => migrate(db));
    // Bei einem Fehler beim nächsten Aufruf neu versuchen.
    promise.catch(() => ready.delete(db));
    ready.set(db, promise);
  }
  return promise;
}
