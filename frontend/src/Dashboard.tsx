import { useState, useEffect } from "react";
import { useNavigate } from "react-router-dom";
import {
  BarChart3,
  Bell,
  ChartNoAxesColumnIncreasing,
  LogOut,
  Plus,
  Store,
  UserRound,
} from "lucide-react";
import {
  apiRequest,
  formatKsh,
  loadAccount,
  post,
  type Account,
} from "./api";
import "./inventory.css";
import "./dashboard.css";

type DashboardData = {
  date: string;
  business: string;
  role: string;
  low_stock_count: number;
  low_stock_products: {
    id: string;
    name: string;
    category: string;
    quantity: string;
    threshold: string;
    unit: string;
  }[];
  unread_notifications: number;
  sales_today?: {
    count: number;
    total: string;
    cash: string;
    credit: string;
  };
  outstanding_debts?: {
    total: string;
    count: number;
    overdue_count: number;
  };
  total_customers?: number;
  overdue_borrowings_count?: number;
  overdue_borrowings?: {
    id: string;
    item_name: string;
    customer_name: string;
    outstanding: number;
    due_date: string;
    days_overdue: number;
  }[];
  recent_transactions?: {
    id: string;
    customer_name: string;
    sale_type: string;
    total: string;
    created_at: string;
  }[];
};

export function Dashboard() {
  const navigate = useNavigate();
  const [account, setAccount] = useState<Account>(),
    [summary, setSummary] = useState<DashboardData>(),
    [error, setError] = useState(""),
    [metricsError, setMetricsError] = useState(""),
    [busy, setBusy] = useState(false),
    [retry, setRetry] = useState(0);

  useEffect(() => {
    let active = true;
    setError("");
    setMetricsError("");
    loadAccount()
      .then(async (data) => {
        if (!active) return;
        if (!data) {
          navigate("/login", { replace: true });
          return;
        }
        setAccount(data);
        const res = await apiRequest("dashboard");
        if (!active) return;
        if (res.status === 401) {
          navigate("/login", { replace: true });
          return;
        }
        if (res.ok && res.data) {
          setSummary(res.data);
        } else {
          setMetricsError(
            res.data?.detail || "Could not load dashboard metrics.",
          );
        }
      })
      .catch(() => {
        if (active) setError("Could not load your business. Please try again.");
      });
    return () => {
      active = false;
    };
  }, [retry, navigate]);

  async function logout() {
    setBusy(true);
    setError("");
    try {
      const res = await post("logout");
      if (!res.ok && (res.status !== 401 || (await loadAccount())))
        throw new Error();
      navigate("/login", { replace: true });
    } catch {
      setError("Sign out failed. Please try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="inv dash">
      <div className="wrap">
        <nav>
          <div className="brand">
            <ChartNoAxesColumnIncreasing size={34} strokeWidth={3} />
            Lipa<span>Track</span>
          </div>
          <div className="actions">
            {account && (
              <>
                <button onClick={() => navigate("/account")}>
                  <UserRound size={16} />
                  Account
                </button>
                <button onClick={() => navigate("/notifications")}>
                  <Bell size={16} />
                  Notifications
                  {summary && summary.unread_notifications > 0 && (
                    <span className="badge-count">
                      {summary.unread_notifications}
                    </span>
                  )}
                </button>
                <button disabled={busy} onClick={logout}>
                  <LogOut size={16} />
                  Sign out
                </button>
              </>
            )}
          </div>
        </nav>

        {error && (
          <p role="alert" className="text-red-700 mt-4">
            {error}
          </p>
        )}

        {account ? (
          <>
            <header className="top">
              <div>
                <div className="flex items-center gap-2 text-emerald-800">
                  <Store size={24} />
                  <h2>Welcome, {account.user}</h2>
                </div>
                <p>
                  {account.current.name} · {account.role}
                </p>
                <p>
                  {account.current.category} · {account.current.location}
                  {summary ? ` · ${summary.date} (EAT)` : ""}
                </p>
              </div>
              <div className="actions">
                {account.role !== "Storekeeper" && (
                  <button
                    className="green"
                    onClick={() => navigate("/transaction")}
                  >
                    <Plus size={16} />
                    Add transaction
                  </button>
                )}
              </div>
            </header>

            <div className="nav-actions">
              <button onClick={() => navigate("/inventory")}>
                Open inventory
              </button>
              {account.role !== "Storekeeper" && (
                <>
                  <button onClick={() => navigate("/customers")}>
                    Customers
                  </button>
                  <button onClick={() => navigate("/debts")}>Debts</button>
                  <button onClick={() => navigate("/sales")}>
                    Sales history
                  </button>
                  <button onClick={() => navigate("/borrowings")}>
                    Borrowed items
                  </button>
                </>
              )}
              {account.role !== "Cashier" && (
                <button onClick={() => navigate("/reports")}>
                  <BarChart3 size={16} />
                  Reports
                </button>
              )}
            </div>

            {metricsError && (
              <div className="sheet mb-4 p-4 flex items-center justify-between gap-3 flex-wrap">
                <p role="alert" className="text-red-700 m-0">
                  {metricsError}
                </p>
                <button onClick={() => setRetry(retry + 1)}>Retry</button>
              </div>
            )}

            {summary && (
              <>
                <div className="kpis">
                  {summary.sales_today && (
                    <>
                      <div className="kpi hero">
                        <div className="label">Sales today</div>
                        <div className="value">
                          {formatKsh(summary.sales_today.total)}
                        </div>
                        <div className="sub">
                          {summary.sales_today.count} sale
                          {summary.sales_today.count === 1 ? "" : "s"}
                        </div>
                      </div>
                      <div className="kpi">
                        <div className="label">Cash sales</div>
                        <div className="value">
                          {formatKsh(summary.sales_today.cash)}
                        </div>
                        <div className="sub">Today</div>
                      </div>
                      <div className="kpi">
                        <div className="label">Credit sales</div>
                        <div className="value">
                          {formatKsh(summary.sales_today.credit)}
                        </div>
                        <div className="sub">Today</div>
                      </div>
                    </>
                  )}
                  {summary.outstanding_debts && (
                    <div
                      className={`kpi ${summary.outstanding_debts.overdue_count > 0 ? "warn" : ""}`}
                    >
                      <div className="label">Outstanding debts</div>
                      <div className="value">
                        {formatKsh(summary.outstanding_debts.total)}
                      </div>
                      <div className="sub">
                        {summary.outstanding_debts.count} open
                        {summary.outstanding_debts.overdue_count > 0
                          ? ` · ${summary.outstanding_debts.overdue_count} overdue`
                          : ""}
                      </div>
                    </div>
                  )}
                  {summary.total_customers !== undefined && (
                    <div className="kpi">
                      <div className="label">Total customers</div>
                      <div className="value">{summary.total_customers}</div>
                      <div className="sub">Registered</div>
                    </div>
                  )}
                  <div
                    className={`kpi ${summary.low_stock_count > 0 ? "warn" : ""}`}
                  >
                    <div className="label">Low-stock products</div>
                    <div className="value">{summary.low_stock_count}</div>
                    <div className="sub">At or below threshold</div>
                  </div>
                  {summary.overdue_borrowings_count !== undefined && (
                    <div
                      className={`kpi ${summary.overdue_borrowings_count > 0 ? "warn" : ""}`}
                    >
                      <div className="label">Overdue borrowed</div>
                      <div className="value">
                        {summary.overdue_borrowings_count}
                      </div>
                      <div className="sub">Past due date</div>
                    </div>
                  )}
                </div>

                <div className="grid-panels">
                  <div className="sheet">
                    <div className="panel-head">
                      <h3>Low-stock products</h3>
                      <button onClick={() => navigate("/inventory")}>
                        View all
                      </button>
                    </div>
                    {summary.low_stock_products.length === 0 ? (
                      <div className="empty">All products are above threshold.</div>
                    ) : (
                      summary.low_stock_products.map((p) => (
                        <div className="dash-row" key={p.id}>
                          <div>
                            <strong>{p.name}</strong>
                            <p>{p.category}</p>
                          </div>
                          <span className="pill warn">
                            {p.quantity} / {p.threshold} {p.unit}
                          </span>
                        </div>
                      ))
                    )}
                  </div>

                  {summary.overdue_borrowings && (
                    <div className="sheet">
                      <div className="panel-head">
                        <h3>Overdue borrowed items</h3>
                        <button onClick={() => navigate("/borrowings")}>
                          Open
                        </button>
                      </div>
                      {summary.overdue_borrowings.length === 0 ? (
                        <div className="empty">No overdue borrowed items.</div>
                      ) : (
                        summary.overdue_borrowings.map((b) => (
                          <div className="dash-row" key={b.id}>
                            <div>
                              <strong>{b.item_name}</strong>
                              <p>
                                {b.customer_name} · due {b.due_date}
                              </p>
                            </div>
                            <span className="pill warn">
                              {b.outstanding} out ({b.days_overdue}d late)
                            </span>
                          </div>
                        ))
                      )}
                    </div>
                  )}

                  {summary.recent_transactions && (
                    <div className="sheet">
                      <div className="panel-head">
                        <h3>Recent transactions</h3>
                        <button onClick={() => navigate("/sales")}>
                          View all
                        </button>
                      </div>
                      {summary.recent_transactions.length === 0 ? (
                        <div className="empty">No sales recorded yet.</div>
                      ) : (
                        summary.recent_transactions.map((s) => (
                          <div className="dash-row" key={s.id}>
                            <div>
                              <strong>{s.customer_name}</strong>
                              <p>
                                {new Date(s.created_at).toLocaleString(
                                  "en-KE",
                                  { timeZone: "Africa/Nairobi" },
                                )}
                              </p>
                            </div>
                            <div className="flex items-center gap-2">
                              <span
                                className={`pill ${s.sale_type === "CREDIT" ? "credit" : ""}`}
                              >
                                {s.sale_type}
                              </span>
                              <strong>{formatKsh(s.total)}</strong>
                            </div>
                          </div>
                        ))
                      )}
                    </div>
                  )}
                </div>
              </>
            )}
          </>
        ) : error ? (
          <div className="sheet p-6 mt-6 max-w-md">
            <button className="green" onClick={() => setRetry(retry + 1)}>
              Retry
            </button>
          </div>
        ) : (
          <p className="mt-6">Loading…</p>
        )}
      </div>
    </div>
  );
}
