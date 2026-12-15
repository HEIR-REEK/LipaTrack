export type QueuedItem = {
  id: string;
  path: string;
  label: string;
  body: unknown;
  idempotencyKey: string;
  owner: string;
  createdAt: string;
  lastError?: string;
};

const DB_NAME = "lipatrack_offline_v1";
const STORE_NAME = "queue";
const OWNER_KEY = "lipatrack:user";

/** Signed-in account email, cached by loadAccount() for offline attribution. */
export function currentOwner(): string {
  try {
    return localStorage.getItem(OWNER_KEY) ?? "";
  } catch {
    return "";
  }
}

export function rememberOwner(user: string): void {
  try {
    localStorage.setItem(OWNER_KEY, user);
  } catch {
    // Private browsing may block storage; the queue still works for this session.
  }
}

function openDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, 1);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains(STORE_NAME)) {
        db.createObjectStore(STORE_NAME, { keyPath: "id" });
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

function txDone(tx: IDBTransaction): Promise<void> {
  return new Promise((resolve, reject) => {
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
    tx.onabort = () => reject(tx.error);
  });
}

export async function enqueueOffline(item: {
  path: string;
  label: string;
  body: unknown;
  idempotencyKey: string;
  owner: string;
}): Promise<QueuedItem> {
  if (!item.owner) {
    throw new Error("No signed-in account is cached for offline storage.");
  }
  const entry: QueuedItem = {
    id: item.idempotencyKey,
    path: item.path,
    label: item.label,
    body: item.body,
    idempotencyKey: item.idempotencyKey,
    owner: item.owner,
    createdAt: new Date().toISOString(),
  };
  const db = await openDb();
  const tx = db.transaction(STORE_NAME, "readwrite");
  tx.objectStore(STORE_NAME).put(entry);
  await txDone(tx);
  db.close();
  window.dispatchEvent(new Event("lipatrack-queue-changed"));
  return entry;
}

export async function listOfflineQueue(owner?: string): Promise<QueuedItem[]> {
  if (typeof indexedDB === "undefined") return [];
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, "readonly");
    const req = tx.objectStore(STORE_NAME).getAll();
    req.onsuccess = () => {
      const rows = (req.result as QueuedItem[])
        .filter((row) => !owner || row.owner === owner)
        .sort((a, b) => a.createdAt.localeCompare(b.createdAt));
      db.close();
      resolve(rows);
    };
    req.onerror = () => {
      db.close();
      reject(req.error);
    };
  });
}

export async function removeOfflineItem(id: string): Promise<void> {
  const db = await openDb();
  const tx = db.transaction(STORE_NAME, "readwrite");
  tx.objectStore(STORE_NAME).delete(id);
  await txDone(tx);
  db.close();
  window.dispatchEvent(new Event("lipatrack-queue-changed"));
}

async function updateOfflineError(id: string, lastError: string): Promise<void> {
  const db = await openDb();
  const tx = db.transaction(STORE_NAME, "readwrite");
  const store = tx.objectStore(STORE_NAME);
  const req = store.get(id);
  req.onsuccess = () => {
    if (req.result) {
      store.put({ ...req.result, lastError });
    }
  };
  await txDone(tx);
  db.close();
}

export async function syncOfflineQueue(
  send: (
    path: string,
    options: RequestInit,
  ) => Promise<{ status: number; ok: boolean; data: any }>,
  owner: string,
): Promise<{ synced: number; failed: number; needsAuth: boolean }> {
  // Never replay another account's queued work into the current session.
  if (!owner) return { synced: 0, failed: 0, needsAuth: true };
  const items = await listOfflineQueue(owner);
  let synced = 0;
  let failed = 0;
  for (const item of items) {
    try {
      const res = await send(item.path, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": item.idempotencyKey,
        },
        body: JSON.stringify(item.body),
      });
      if (res.status === 401) {
        return { synced, failed, needsAuth: true };
      }
      if (res.ok) {
        await removeOfflineItem(item.id);
        synced += 1;
      } else {
        failed += 1;
        await updateOfflineError(
          item.id,
          res.data?.detail || `Server rejected request (${res.status})`,
        );
      }
    } catch {
      failed += 1;
      await updateOfflineError(item.id, "Network still unavailable.");
      break;
    }
  }
  window.dispatchEvent(new Event("lipatrack-queue-changed"));
  return { synced, failed, needsAuth: false };
}
