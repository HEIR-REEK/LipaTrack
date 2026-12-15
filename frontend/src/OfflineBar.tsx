import { useEffect, useRef, useState } from "react";
import { RefreshCw, Trash2, WifiOff } from "lucide-react";
import { apiRequest, loadAccount } from "./api";
import {
  currentOwner,
  listOfflineQueue,
  removeOfflineItem,
  syncOfflineQueue,
  type QueuedItem,
} from "./offlineQueue";

export function OfflineBar({ onSynced }: { onSynced?: () => void }) {
  const [online, setOnline] = useState(
    typeof navigator === "undefined" ? true : navigator.onLine,
  );
  const [items, setItems] = useState<QueuedItem[]>([]);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [expanded, setExpanded] = useState(false);
  const [ready, setReady] = useState(false);
  const owner = useRef(currentOwner());
  const confirming = useRef(false);

  async function refresh() {
    try {
      setItems(await listOfflineQueue(owner.current));
    } catch {
      // Ignore IndexedDB unavailability in restricted private tabs.
    }
  }

  async function confirmOwner() {
    if (confirming.current) return;
    confirming.current = true;
    try {
      // Never replay another account's queue into the current session.
      const account = await loadAccount();
      if (account) {
        owner.current = account.user;
        setReady(true);
        await refresh();
      }
    } catch {
      // Stay unconfirmed; sync requires a working session anyway.
    } finally {
      confirming.current = false;
    }
  }

  useEffect(() => {
    void refresh();
    void confirmOwner();
    const goOnline = () => {
      setOnline(true);
      void confirmOwner();
    };
    const goOffline = () => setOnline(false);
    const onChange = () => void refresh();
    window.addEventListener("online", goOnline);
    window.addEventListener("offline", goOffline);
    window.addEventListener("lipatrack-queue-changed", onChange);
    return () => {
      window.removeEventListener("online", goOnline);
      window.removeEventListener("offline", goOffline);
      window.removeEventListener("lipatrack-queue-changed", onChange);
    };
  }, []);

  async function syncNow() {
    if (!ready) {
      setMessage("Sign in again to sync queued transactions.");
      return;
    }
    setBusy(true);
    setMessage("");
    const result = await syncOfflineQueue(apiRequest, owner.current);
    setBusy(false);
    await refresh();
    if (result.needsAuth) {
      setMessage("Sign in again to sync queued transactions.");
    } else if (result.synced || result.failed) {
      setMessage(
        `Synced ${result.synced}` +
          (result.failed ? ` · ${result.failed} need review` : ""),
      );
      if (result.synced > 0 && onSynced) onSynced();
    }
  }

  if (online && items.length === 0 && !message) return null;

  return (
    <div
      className="offline-bar mb-4 p-3"
      style={{
        borderColor: online ? "#f1c27d" : "#e3a7a0",
        background: online ? "#fffaf0" : "#fff4f2",
      }}
    >
      <div className="flex items-center justify-between gap-2 flex-wrap">
        <div className="flex items-center gap-2 text-sm font-semibold">
          {!online && <WifiOff size={16} />}
          <span>
            {online
              ? `${items.length} queued offline submission${items.length === 1 ? "" : "s"}`
              : "Offline — new sales and repayments will queue safely"}
          </span>
        </div>
        <div className="actions">
          {items.length > 0 && (
            <button onClick={() => setExpanded(!expanded)}>
              {expanded ? "Hide" : "Review"}
            </button>
          )}
          {online && items.length > 0 && ready && (
            <button className="green" disabled={busy} onClick={syncNow}>
              <RefreshCw size={14} />
              Sync now
            </button>
          )}
          {online && items.length > 0 && !ready && (
            <span className="text-xs">Checking your account…</span>
          )}
        </div>
      </div>
      {message && (
        <p className="text-xs mt-2" role="status">
          {message}
        </p>
      )}
      {expanded && items.length > 0 && (
        <div className="mt-3">
          {items.map((item) => (
            <div
              key={item.id}
              className="flex items-center justify-between gap-2 py-2 border-t border-slate-200 flex-wrap text-sm"
            >
              <div>
                <strong>{item.label}</strong>
                {item.lastError && (
                  <p className="text-red-700 text-xs m-0">{item.lastError}</p>
                )}
              </div>
              <button
                aria-label={`Discard ${item.label}`}
                onClick={() => void removeOfflineItem(item.id)}
              >
                <Trash2 size={14} />
                Discard
              </button>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
