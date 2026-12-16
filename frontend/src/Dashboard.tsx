import { useEffect, useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import {
  ArrowRight, ArrowUpRight, Banknote, Bell, Boxes,
  ChartNoAxesColumnIncreasing, CircleAlert, CircleDollarSign, CreditCard,
  Plus, ReceiptText, ShoppingBag, UsersRound, WalletCards,
} from "lucide-react";
import { apiRequest, formatKsh, loadAccount, type Account } from "./api";
import "./inventory.css";
import "./dashboard.css";

type DashboardData = {
  date: string;
  business: string;
  role: string;
  low_stock_count: number;
  low_stock_products: { id: string; name: string; category: string; quantity: string; threshold: string; unit: string }[];
  unread_notifications: number;
  sales_today?: { count: number; total: string; cash: string; credit: string };
  outstanding_debts?: { total: string; count: number; overdue_count: number };
  total_customers?: number;
  overdue_borrowings_count?: number;
  overdue_borrowings?: { id: string; item_name: string; customer_name: string; outstanding: number; due_date: string; days_overdue: number }[];
  recent_transactions?: { id: string; customer_id: string | null; customer_name: string; sale_type: string; total: string; created_at: string }[];
};
type Period = "today" | "week" | "month";
type Bucket = { period: string; sales_count: number; total: string; cash: string; credit: string };
type SalesReport = {
  totals: { sales_count: number; total: string; cash: string; credit: string };
  buckets: Bucket[];
};
type InventoryTotals = { product_count: number; low_stock_count: number; cost_value: string; retail_value: string };
type Repayment = { id: string; customer_name: string; amount: string; method: string; created_at: string };

const roleCanReport = (role: string) => role === "Owner" || role === "Manager";
const dateString = (date: Date) => date.toISOString().slice(0, 10);
function dateRange(period: Period, today: string) {
  const end = new Date(today + "T00:00:00Z");
  if (period === "today") return { start: today, end: today };
  const start = new Date(end);
  if (period === "week") {
    const weekday = (start.getUTCDay() + 6) % 7;
    start.setUTCDate(start.getUTCDate() - weekday);
  } else {
    start.setUTCDate(1);
  }
  return { start: dateString(start), end: today };
}
function readableDate(day: string) {
  const date = new Date(day + "T12:00:00Z");
  return new Intl.DateTimeFormat("en-KE", { weekday: "long", day: "numeric", month: "long", timeZone: "Africa/Nairobi" }).format(date);
}
function greeting(name: string) {
  const hour = new Date().getHours();
  const salutation = hour < 12 ? "Good morning" : hour < 17 ? "Good afternoon" : "Good evening";
  return salutation + ", " + (name.split("@")[0].split(/[ ._-]/)[0] || "there");
}

export function Dashboard() {
  const navigate = useNavigate();
  const [account, setAccount] = useState<Account>();
  const [summary, setSummary] = useState<DashboardData>();
  const [inventory, setInventory] = useState<InventoryTotals>();
  const [repayments, setRepayments] = useState<Repayment[]>([]);
  const [error, setError] = useState("");
  const [metricsError, setMetricsError] = useState("");
  const [retry, setRetry] = useState(0);
  const [period, setPeriod] = useState<Period>("week");
  const [salesReport, setSalesReport] = useState<SalesReport>();
  const [trendBusy, setTrendBusy] = useState(false);
  const [trendError, setTrendError] = useState("");

  useEffect(() => {
    let live = true;
    setError("");
    setMetricsError("");
    loadAccount().then(async (current) => {
      if (!live) return;
      if (!current) {
        navigate("/login", { replace: true });
        return;
      }
      setAccount(current);
      if (!roleCanReport(current.role)) setPeriod("today");
      const dashboard = await apiRequest("dashboard");
      if (!live) return;
      if (dashboard.status === 401) {
        navigate("/login", { replace: true });
        return;
      }
      if (!dashboard.ok || !dashboard.data) {
        setMetricsError(dashboard.data?.detail || "Could not load your business overview.");
        return;
      }
      setSummary(dashboard.data);
    }).catch(() => {
      if (live) setError("Could not load your business. Check your connection and try again.");
    });
    return () => { live = false; };
  }, [retry, navigate]);

  useEffect(() => {
    if (!account || !summary || !roleCanReport(account.role)) return;
    let live = true;
    const range = dateRange(period, summary.date);
    setTrendBusy(true);
    setTrendError("");
    setSalesReport(undefined);
    const params = new URLSearchParams({ period: "daily", start: range.start, end: range.end });
    apiRequest("reports/sales?" + params.toString()).then((result) => {
      if (!live) return;
      if (result.status === 401) {
        navigate("/login", { replace: true });
        return;
      }
      if (!result.ok) throw new Error(result.data?.detail || "Sales trend could not be loaded.");
      setSalesReport(result.data as SalesReport);
    }).catch((reason: unknown) => {
      if (live) setTrendError(reason instanceof Error ? reason.message : "Sales trend could not be loaded.");
    }).finally(() => { if (live) setTrendBusy(false); });
    return () => { live = false; };
  }, [account, period, summary, navigate]);

  useEffect(() => {
    if (!account || !roleCanReport(account.role) || !summary) return;
    let live = true;
    const start = summary.date.slice(0, 7) + "-01";
    const params = new URLSearchParams({ start, end: summary.date });
    Promise.all([
      apiRequest("reports/inventory"),
      apiRequest("reports/repayments?" + params.toString()),
    ]).then(([stockResult, repaymentsResult]) => {
      if (!live) return;
      if (stockResult.ok) setInventory(stockResult.data?.totals);
      if (repaymentsResult.ok) setRepayments((repaymentsResult.data?.repayments || []).slice(0, 4));
    }).catch(() => undefined);
    return () => { live = false; };
  }, [account, summary]);

  const initials = useMemo(() => {
    const name = account?.current.name || "LipaTrack";
    return name.trim().split(/\s+/).slice(0, 2).map((word) => word[0]?.toUpperCase()).join("");
  }, [account]);

  if (error) {
    return <div className="inv dash"><div className="wrap"><div className="dash-error"><CircleAlert size={24}/><h2>We couldn’t load your workspace</h2><p>{error}</p><button className="dash-button primary" onClick={() => setRetry((value) => value + 1)}>Try again</button></div></div></div>;
  }
  if (!account || !summary) {
    return <div className="inv dash"><div className="wrap"><div className="dash-skeleton"><i/><i/><i/></div></div></div>;
  }

  const manager = roleCanReport(account.role);
  const canSell = account.role !== "Storekeeper";
  const sales = summary.sales_today;
  const debt = summary.outstanding_debts;

  return (
    <div className="inv dash">
      <div className="wrap">
        <header className="dash-welcome">
          <div className="dash-welcome-copy">
            <span className="dash-eyebrow">{readableDate(summary.date)}</span>
            <h1>{greeting(account.user)}</h1>
            <p>Here’s how <strong>{account.current.name}</strong> is performing today.</p>
          </div>
          <div className="dash-welcome-actions">
            <button className="dash-button secondary" onClick={() => navigate("/notifications")} aria-label={summary.unread_notifications + " notifications"}>
              <Bell size={17}/><span>Alerts</span>
              {summary.unread_notifications > 0 && <b className="dash-alert-count">{summary.unread_notifications}</b>}
            </button>
            {canSell && <button className="dash-button primary" onClick={() => navigate("/transaction")}><Plus size={17}/> New transaction</button>}
            <button className="dash-avatar" onClick={() => navigate("/account")} title={account.role + " settings"}>{initials}</button>
          </div>
        </header>

        {metricsError && <div className="dash-inline-error" role="alert">{metricsError}<button onClick={() => setRetry((value) => value + 1)}>Reload</button></div>}

        {canSell && sales && (
          <>
            <section className="dash-section dash-finance">
              <div className="dash-section-heading">
                <div><span className="dash-eyebrow">FINANCIAL OVERVIEW</span><h2>Your business at a glance</h2></div>
                <span className="dash-live"><i/> Updated {summary.date} · EAT</span>
              </div>

              <div className="dash-money-grid">
                <button className="dash-money-card featured" onClick={() => navigate("/sales")}>
                  <span className="dash-card-top"><span className="dash-icon"><ChartNoAxesColumnIncreasing size={18}/></span><span className="dash-card-arrow"><ArrowUpRight size={17}/></span></span>
                  <span className="dash-money-label">Sales today</span>
                  <strong>{formatKsh(sales.total)}</strong>
                  <span className="dash-card-note"><span className="dash-dot lime"/> {sales.count} recorded {sales.count === 1 ? "sale" : "sales"}</span>
                </button>
                <button className="dash-money-card" onClick={() => navigate("/sales")}>
                  <span className="dash-card-top"><span className="dash-icon mint"><Banknote size={18}/></span><span className="dash-card-arrow"><ArrowUpRight size={17}/></span></span>
                  <span className="dash-money-label">Cash sales</span>
                  <strong>{formatKsh(sales.cash)}</strong>
                  <span className="dash-card-note">Collected at checkout</span>
                </button>
                <button className="dash-money-card" onClick={() => navigate("/sales")}>
                  <span className="dash-card-top"><span className="dash-icon violet"><CreditCard size={18}/></span><span className="dash-card-arrow"><ArrowUpRight size={17}/></span></span>
                  <span className="dash-money-label">Credit sales</span>
                  <strong>{formatKsh(sales.credit)}</strong>
                  <span className="dash-card-note">Added to customer accounts</span>
                </button>
                <button className={"dash-money-card debt-card" + ((debt?.overdue_count || 0) > 0 ? " has-overdue" : "")} onClick={() => navigate("/debts")}>
                  <span className="dash-card-top"><span className="dash-icon amber"><WalletCards size={18}/></span><span className="dash-card-arrow"><ArrowUpRight size={17}/></span></span>
                  <span className="dash-money-label">Outstanding debts</span>
                  <strong>{formatKsh(debt?.total || "0.00")}</strong>
                  <span className="dash-card-note">{debt?.count || 0} open balances{(debt?.overdue_count || 0) > 0 ? " · " + debt?.overdue_count + " overdue" : ""}</span>
                </button>
              </div>
            </section>

            <section className="dash-chart-panel">
              <div className="dash-chart-header">
                <div><span className="dash-eyebrow">SALES PERFORMANCE</span><h2>{period === "today" ? "Today’s sales mix" : period === "week" ? "This week’s sales" : "This month’s sales"}</h2></div>
                <div className="dash-period-switch" role="group" aria-label="Sales chart period">
                  {(["today", "week", "month"] as Period[]).map((option) => <button key={option} aria-pressed={period === option} disabled={!manager && option !== "today"} title={!manager && option !== "today" ? "Manager access required for sales reports" : undefined} onClick={() => setPeriod(option)}>{option === "today" ? "Today" : option === "week" ? "This week" : "This month"}</button>)}
                </div>
              </div>
              {period === "today" ? (
                <div className="dash-today-mix">
                  <div className="dash-today-total"><span>Sales so far today</span><strong>{formatKsh(sales.total)}</strong><small>{sales.count} transactions recorded</small></div>
                  <div className="dash-mix-bars">
                    <div className="dash-mix-row"><span><i className="cash-dot"/>Cash sales</span><strong>{formatKsh(sales.cash)}</strong></div>
                    <div className="dash-mix-track"><i style={{ width: sales.total === "0.00" ? "0%" : (Number(sales.cash) / Math.max(Number(sales.total), 1) * 100) + "%" }}/></div>
                    <div className="dash-mix-row"><span><i className="credit-dot"/>Credit sales</span><strong>{formatKsh(sales.credit)}</strong></div>
                    <div className="dash-mix-track credit"><i style={{ width: sales.total === "0.00" ? "0%" : (Number(sales.credit) / Math.max(Number(sales.total), 1) * 100) + "%" }}/></div>
                  </div>
                </div>
              ) : trendBusy ? <div className="dash-chart-loading"><i/><i/><i/><i/><i/><i/><i/></div>
              : trendError ? <div className="dash-empty-state"><CircleAlert size={18}/><span>{trendError}</span></div>
              : salesReport ? <SalesChart report={salesReport} period={period}/> : <div className="dash-empty-state"><span>No sales data is available for this period yet.</span></div>}
            </section>

            <div className="dash-section-grid">
              <section className="dash-panel">
                <div className="dash-panel-heading"><div><span className="dash-eyebrow">CUSTOMER CREDIT</span><h2>Debt book</h2></div><button className="dash-text-link" onClick={() => navigate("/debts")}>Open debt book <ArrowRight size={15}/></button></div>
                <div className="dash-debt-summary">
                  <div className="dash-debt-total"><span>Total outstanding</span><strong>{formatKsh(debt?.total || "0.00")}</strong><small>{debt?.count || 0} open accounts</small></div>
                  <div className="dash-debt-status">
                    <div><span className="status-dot paid"/>In good standing<strong>{Math.max((debt?.count || 0) - (debt?.overdue_count || 0), 0)}</strong></div>
                    <div><span className="status-dot late"/>Overdue<strong>{debt?.overdue_count || 0}</strong></div>
                  </div>
                </div>
                {manager && repayments.length > 0 && <div className="dash-repayments"><h3>Recent repayments</h3>{repayments.slice(0, 3).map((repayment) => <div className="dash-repayment-row" key={repayment.id}><span className="dash-repayment-icon"><CircleDollarSign size={16}/></span><span><strong>{repayment.customer_name}</strong><small>{new Date(repayment.created_at).toLocaleString("en-KE", { timeZone: "Africa/Nairobi", day: "numeric", month: "short", hour: "numeric", minute: "2-digit" })} · {repayment.method}</small></span><b>{formatKsh(repayment.amount)}</b></div>)}</div>}
                {manager && repayments.length === 0 && <div className="dash-subtle-empty">Repayments recorded this month will appear here.</div>}
              </section>

              <section className="dash-panel dash-inventory-panel">
                <div className="dash-panel-heading"><div><span className="dash-eyebrow">STOCK HEALTH</span><h2>Inventory overview</h2></div><button className="dash-text-link" onClick={() => navigate("/inventory")}>View inventory <ArrowRight size={15}/></button></div>
                {manager && inventory ? <div className="dash-inventory-metrics"><div><span>Products</span><strong>{inventory.product_count}</strong></div><div><span>Retail stock value</span><strong>{formatKsh(inventory.retail_value)}</strong></div><div className={inventory.low_stock_count > 0 ? "alert" : ""}><span>Low stock</span><strong>{inventory.low_stock_count}</strong></div></div> : <div className="dash-inventory-metrics"><div><span>Products to check</span><strong>{summary.low_stock_count}</strong></div></div>}
                {summary.low_stock_products.length > 0 ? <div className="dash-low-stock-list">{summary.low_stock_products.slice(0, 3).map((product) => <div className="dash-stock-row" key={product.id}><span className="dash-stock-icon"><Boxes size={16}/></span><span><strong>{product.name}</strong><small>{product.category}</small></span><b>{product.quantity} / {product.threshold} {product.unit}</b></div>)}</div> : <div className="dash-subtle-empty"><span className="stock-good-dot"/>Everything is above its low-stock threshold.</div>}
              </section>
            </div>

            <section className="dash-panel dash-recent-panel">
              <div className="dash-panel-heading"><div><span className="dash-eyebrow">LATEST ACTIVITY</span><h2>Recent sales</h2></div><button className="dash-text-link" onClick={() => navigate("/sales")}>All transactions <ArrowRight size={15}/></button></div>
              {summary.recent_transactions?.length ? <div className="dash-transactions">
                <div className="dash-transaction-head"><span>Customer / reference</span><span>Type</span><span>Date & time</span><span className="align-right">Amount</span></div>
                {summary.recent_transactions.slice(0, 5).map((sale) => <button className="dash-transaction-row" key={sale.id} onClick={() => navigate("/sales")} aria-label={"Open sale for " + sale.customer_name + ", " + formatKsh(sale.total)}>
                  <span className="dash-customer-cell"><i>{(sale.customer_name || "W").trim().charAt(0).toUpperCase()}</i><span><strong>{sale.customer_name || "Walk-in customer"}</strong><small>Ref. {sale.id.slice(0, 8).toUpperCase()}</small></span></span>
                  <span><b className={"dash-sale-badge " + sale.sale_type.toLowerCase()}>{sale.sale_type === "CREDIT" ? "Credit sale" : "Cash sale"}</b></span>
                  <span className="dash-date-cell">{new Date(sale.created_at).toLocaleString("en-KE", { timeZone: "Africa/Nairobi", day: "numeric", month: "short", hour: "numeric", minute: "2-digit" })}</span>
                  <strong className="dash-amount-cell">{formatKsh(sale.total)}</strong>
                </button>)}
              </div> : <div className="dash-empty-state"><ReceiptText size={20}/><span>No transactions yet. Your sales will show here.</span></div>}
            </section>
          </>
        )}

        {!canSell && (
          <section className="dash-section-grid">
            <div className="dash-panel"><div className="dash-panel-heading"><div><span className="dash-eyebrow">STOCK HEALTH</span><h2>Inventory overview</h2></div><button className="dash-text-link" onClick={() => navigate("/inventory")}>View inventory <ArrowRight size={15}/></button></div><div className="dash-inventory-metrics"><div className={(summary.low_stock_count > 0 ? "alert" : "")}><span>Products needing attention</span><strong>{summary.low_stock_count}</strong></div></div>{summary.low_stock_products.length === 0 ? <div className="dash-subtle-empty">Everything is above its low-stock threshold.</div> : summary.low_stock_products.map((product) => <div className="dash-stock-row" key={product.id}><span className="dash-stock-icon"><Boxes size={16}/></span><span><strong>{product.name}</strong><small>{product.category}</small></span><b>{product.quantity} / {product.threshold} {product.unit}</b></div>)}</div>
            <div className="dash-panel"><div className="dash-panel-heading"><div><span className="dash-eyebrow">STOCK SHORTCUT</span><h2>Quick stock actions</h2></div></div><button className="dash-stock-action" onClick={() => navigate("/inventory")}><PackageIcon/>Open inventory<ArrowRight size={16}/></button></div>
          </section>
        )}

        {manager && (summary.overdue_borrowings_count || 0) > 0 && (
          <section className="dash-overdue-strip"><span><CircleAlert size={18}/><strong>{summary.overdue_borrowings_count} overdue borrowed items</strong></span><button onClick={() => navigate("/borrowings")}>Review returns <ArrowRight size={15}/></button></section>
        )}

        <footer className="dash-footer"><span className="dash-footer-mark"><ChartNoAxesColumnIncreasing size={14}/></span> Business records are securely saved to your LipaTrack account.</footer>
      </div>
    </div>
  );
}

function PackageIcon() { return <ShoppingBag size={17}/>; }

function SalesChart({ report, period }: { report: SalesReport; period: Period }) {
  const buckets = report.buckets;
  if (buckets.length === 0) return <div className="dash-empty-state"><ReceiptText size={20}/><span>No sales recorded in this date range.</span></div>;
  const max = Math.max(...buckets.map((bucket) => Number(bucket.total)), 1);
  const shown = period === "week" ? buckets.slice(-7) : buckets.slice(-31);
  return (
    <div className="dash-sales-chart">
      <div className="dash-chart-summary"><strong>{formatKsh(report.totals.total)}</strong><span>{report.totals.sales_count} transactions</span><span className="dash-chart-legend"><i className="cash-dot"/>Cash <i className="credit-dot"/>Credit</span></div>
      <div className="dash-chart-bars" role="img" aria-label={"Daily sales chart with " + shown.length + " days"}>
        {shown.map((bucket) => {
          const total = Math.max(Number(bucket.total), .01);
          const cashHeight = Number(bucket.cash) / total * Number(bucket.total) / max * 100;
          const creditHeight = Number(bucket.credit) / total * Number(bucket.total) / max * 100;
          const label = new Date(bucket.period + "T12:00:00Z").toLocaleDateString("en-KE", { timeZone: "Africa/Nairobi", day: "numeric", month: "short" });
          return <div className="dash-chart-column" key={bucket.period} title={label + " · " + formatKsh(bucket.total) + " total"}>
            <div className="dash-chart-bar-wrap"><i className="chart-credit" style={{ height: creditHeight + "%" }}/><i className="chart-cash" style={{ height: cashHeight + "%" }}/></div>
            <small>{label}</small>
          </div>;
        })}
      </div>
    </div>
  );
}
