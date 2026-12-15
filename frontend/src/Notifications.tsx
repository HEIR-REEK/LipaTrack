import { useEffect, useState } from "react";
import { ArrowLeft, Bell, CheckCheck, RefreshCw } from "lucide-react";
import { useNavigate } from "react-router-dom";
import { apiRequest } from "./api";
import "./inventory.css";
import "./dashboard.css";
import "./reports.css";

type Notice = {
  id: string;
  kind:
    | "LOW_STOCK"
    | "OVERDUE_DEBT"
    | "OVERDUE_BORROWING"
    | "NEW_REPAYMENT"
    | "DAILY_SUMMARY";
  title: string;
  body: string;
  entity_id: string | null;
  read_at: string | null;
  created_at: string;
};

const kindLabels: Record<Notice["kind"], string> = {
  LOW_STOCK: "Low stock",
  OVERDUE_DEBT: "Overdue debt",
  OVERDUE_BORROWING: "Overdue item",
  NEW_REPAYMENT: "Repayment",
  DAILY_SUMMARY: "Daily summary",
};

export function Notifications() {
  const navigate = useNavigate();
  const [items, setItems] = useState<Notice[]>([]);
  const [unreadCount, setUnreadCount] = useState(0);
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);

  async function load(filterUnread = unreadOnly) {
    setError("");
    setLoading(true);
    const res = await apiRequest(
      `notifications${filterUnread ? "?unread_only=true" : ""}`,
    );
    setLoading(false);
    if (res.status === 401) {
      navigate("/login", { replace: true });
      return;
    }
    if (!res.ok) {
      setError(res.data?.detail || "Could not load notifications.");
      return;
    }
    setItems(res.data.notifications);
    setUnreadCount(res.data.unread_count);
  }

  useEffect(() => {
    void load(false);
  }, []);

  async function refresh() {
    setBusy(true);
    setError("");
    const res = await apiRequest("notifications/refresh", { method: "POST" });
    setBusy(false);
    if (res.status === 401) {
      navigate("/login", { replace: true });
      return;
    }
    if (!res.ok) {
      setError(res.data?.detail || "Could not refresh alerts.");
      return;
    }
    await load(unreadOnly);
  }

  async function markRead(id: string) {
    setBusy(true);
    setError("");
    const res = await apiRequest(`notifications/${id}/read`, {
      method: "POST",
    });
    setBusy(false);
    if (res.status === 401) {
      navigate("/login", { replace: true });
      return;
    }
    if (!res.ok) {
      setError(res.data?.detail || "Could not update notification.");
      return;
    }
    await load(unreadOnly);
  }

  async function markAllRead() {
    setBusy(true);
    setError("");
    const res = await apiRequest("notifications/read-all", { method: "POST" });
    setBusy(false);
    if (res.status === 401) {
      navigate("/login", { replace: true });
      return;
    }
    if (!res.ok) {
      setError(res.data?.detail || "Could not update notifications.");
      return;
    }
    await load(unreadOnly);
  }

  function toggleFilter(nextUnread: boolean) {
    setUnreadOnly(nextUnread);
    void load(nextUnread);
  }

  return (
    <div className="inv dash reports">
      <div className="wrap">
        <nav>
          <button onClick={() => navigate("/dashboard")}>
            <ArrowLeft size={16} />
            Dashboard
          </button>
          <div className="actions">
            <button disabled={busy} onClick={refresh}>
              <RefreshCw size={16} />
              Refresh alerts
            </button>
            <button
              disabled={busy || unreadCount === 0}
              onClick={markAllRead}
            >
              <CheckCheck size={16} />
              Mark all read
            </button>
          </div>
        </nav>

        <header>
          <div>
            <div className="flex items-center gap-2 text-emerald-800">
              <Bell size={24} />
              <h2>Notifications</h2>
            </div>
            <p>
              {unreadCount} unread alert{unreadCount === 1 ? "" : "s"}
            </p>
          </div>
          <div className="actions">
            <button
              aria-pressed={!unreadOnly}
              onClick={() => toggleFilter(false)}
            >
              All
            </button>
            <button
              aria-pressed={unreadOnly}
              onClick={() => toggleFilter(true)}
            >
              Unread
            </button>
          </div>
        </header>

        {error && (
          <p role="alert" className="text-red-700 mb-4">
            {error}
          </p>
        )}

        <div className="sheet">
          {loading ? (
            <div className="empty">Loading…</div>
          ) : items.length === 0 ? (
            <div className="empty">
              {unreadOnly
                ? "No unread notifications."
                : "No notifications yet. Select Refresh alerts to check stock, debts and borrowings."}
            </div>
          ) : (
            items.map((n) => (
              <div
                key={n.id}
                className={`notif-row ${n.read_at ? "" : "unread"}`}
              >
                <div>
                  <div className="notif-meta">
                    <span className={`notif-kind ${n.kind}`}>
                      {kindLabels[n.kind]}
                    </span>
                    <span className="muted text-xs">
                      {new Date(n.created_at).toLocaleString("en-KE", {
                        timeZone: "Africa/Nairobi",
                      })}
                    </span>
                  </div>
                  <strong>{n.title}</strong>
                  <p>{n.body}</p>
                </div>
                {!n.read_at && (
                  <button
                    disabled={busy}
                    onClick={() => markRead(n.id)}
                  >
                    Mark read
                  </button>
                )}
              </div>
            ))
          )}
        </div>
      </div>
    </div>
  );
}
