import { useEffect, useState, type FormEvent } from "react";
import { ArrowLeft, BarChart3 } from "lucide-react";
import { Link, useNavigate } from "react-router-dom";
import { apiRequest, formatKsh, loadAccount, type Account } from "./api";
import "./inventory.css";
import "./dashboard.css";
import "./reports.css";

type Tab = "sales" | "debts" | "inventory" | "borrowings" | "repayments";
type Period = "daily" | "weekly" | "monthly";

const nairobiDate = (offsetDays = 0) => {
  const d = new Date(Date.now() + offsetDays * 86400000);
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Africa/Nairobi" }).format(
    d,
  );
};

export function Reports() {
  const navigate = useNavigate();
  const [account, setAccount] = useState<Account>();
  const [tab, setTab] = useState<Tab>("sales");
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);

  const [period, setPeriod] = useState<Period>("daily");
  const [start, setStart] = useState(() => nairobiDate(-29));
  const [end, setEnd] = useState(() => nairobiDate(0));

  const [debtStatus, setDebtStatus] = useState("");
  const [overdueOnly, setOverdueOnly] = useState(false);
  const [lowOnly, setLowOnly] = useState(false);
  const [customerId, setCustomerId] = useState("");
  const [customers, setCustomers] = useState<{ id: string; name: string }[]>(
    [],
  );

  const [salesData, setSalesData] = useState<any>();
  const [debtsData, setDebtsData] = useState<any>();
  const [inventoryData, setInventoryData] = useState<any>();
  const [borrowingsData, setBorrowingsData] = useState<any>();
  const [repaymentsData, setRepaymentsData] = useState<any>();

  async function fetchJson(path: string) {
    const res = await apiRequest(path);
    if (res.status === 401) {
      navigate("/login", { replace: true });
      return null;
    }
    if (!res.ok) {
      throw new Error(res.data?.detail || "Could not load report");
    }
    return res.data;
  }

  async function loadTab(currentTab: Tab, role: string) {
    setError("");
    setLoading(true);
    try {
      if (currentTab === "sales" && role !== "Storekeeper" && role !== "Cashier") {
        const q = new URLSearchParams({ period, start, end });
        setSalesData(await fetchJson(`reports/sales?${q}`));
      } else if (
        currentTab === "debts" &&
        role !== "Storekeeper" &&
        role !== "Cashier"
      ) {
        const q = new URLSearchParams();
        if (debtStatus) q.set("status", debtStatus);
        if (overdueOnly) q.set("overdue_only", "true");
        setDebtsData(await fetchJson(`reports/debts?${q}`));
      } else if (currentTab === "inventory" && role !== "Cashier") {
        const q = new URLSearchParams();
        if (lowOnly) q.set("low_stock_only", "true");
        setInventoryData(await fetchJson(`reports/inventory?${q}`));
      } else if (
        currentTab === "borrowings" &&
        role !== "Storekeeper" &&
        role !== "Cashier"
      ) {
        setBorrowingsData(await fetchJson("reports/borrowings"));
      } else if (
        currentTab === "repayments" &&
        role !== "Storekeeper" &&
        role !== "Cashier"
      ) {
        const q = new URLSearchParams({ start, end });
        if (customerId) q.set("customer_id", customerId);
        const [rep, cust] = await Promise.all([
          fetchJson(`reports/repayments?${q}`),
          customers.length ? Promise.resolve(customers) : fetchJson("customers"),
        ]);
        setRepaymentsData(rep);
        if (cust) setCustomers(cust);
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not load report");
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    let active = true;
    loadAccount()
      .then((acc) => {
        if (!active) return;
        if (!acc) {
          navigate("/login", { replace: true });
          return;
        }
        setAccount(acc);
        const initial: Tab = acc.role === "Storekeeper" ? "inventory" : "sales";
        setTab(initial);
        void loadTab(initial, acc.role);
      })
      .catch(() => {
        if (active) {
          setError("Could not load your business.");
          setLoading(false);
        }
      });
    return () => {
      active = false;
    };
  }, [navigate]);

  function switchTab(next: Tab) {
    setTab(next);
    if (account) void loadTab(next, account.role);
  }

  function applyFilters(e: FormEvent) {
    e.preventDefault();
    if (account) void loadTab(tab, account.role);
  }

  function exportReport(format: "pdf" | "xlsx") {
    const q = new URLSearchParams({ format });
    if (tab === "sales") {
      q.set("period", period);
      q.set("start", start);
      q.set("end", end);
    } else if (tab === "debts") {
      if (debtStatus) q.set("status", debtStatus);
      if (overdueOnly) q.set("overdue_only", "true");
    } else if (tab === "inventory") {
      if (lowOnly) q.set("low_stock_only", "true");
    } else if (tab === "repayments") {
      q.set("start", start);
      q.set("end", end);
      if (customerId) q.set("customer_id", customerId);
    }
    const link = document.createElement("a");
    link.href = `/api/v1/reports/${tab}/export?${q.toString()}`;
    link.download = "";
    document.body.appendChild(link);
    link.click();
    link.remove();
  }

  const isManager =
    account?.role === "Owner" || account?.role === "Manager";
  const canInventory = isManager || account?.role === "Storekeeper";

  return (
    <div className="inv dash reports">
      <div className="wrap">
        <nav>
          <button onClick={() => navigate("/dashboard")}>
            <ArrowLeft size={16} />
            Dashboard
          </button>
          <div className="actions">
            <button onClick={() => navigate("/notifications")}>
              Notifications
            </button>
          </div>
        </nav>

        <header>
          <div>
            <div className="flex items-center gap-2 text-emerald-800">
              <BarChart3 size={24} />
              <h2>Reports</h2>
            </div>
            <p>
              {account
                ? `${account.current.name} · ${account.role} · Africa/Nairobi`
                : "Loading…"}
            </p>
          </div>
        </header>

        {error && (
          <p role="alert" className="text-red-700 mb-4">
            {error}
          </p>
        )}

        {account && account.role === "Cashier" ? (
          <div className="sheet p-6">
            <p>Reports are available to owners and managers.</p>
            <button
              className="mt-4"
              onClick={() => navigate("/dashboard")}
            >
              Back to dashboard
            </button>
          </div>
        ) : account ? (
          <>
            <div className="tabs" role="tablist" aria-label="Report sections">
              {isManager && (
                <button
                  role="tab"
                  aria-pressed={tab === "sales"}
                  aria-selected={tab === "sales"}
                  onClick={() => switchTab("sales")}
                >
                  Sales
                </button>
              )}
              {isManager && (
                <button
                  role="tab"
                  aria-pressed={tab === "debts"}
                  aria-selected={tab === "debts"}
                  onClick={() => switchTab("debts")}
                >
                  Debts
                </button>
              )}
              {canInventory && (
                <button
                  role="tab"
                  aria-pressed={tab === "inventory"}
                  aria-selected={tab === "inventory"}
                  onClick={() => switchTab("inventory")}
                >
                  Inventory
                </button>
              )}
              {isManager && (
                <button
                  role="tab"
                  aria-pressed={tab === "borrowings"}
                  aria-selected={tab === "borrowings"}
                  onClick={() => switchTab("borrowings")}
                >
                  Borrowed items
                </button>
              )}
              {isManager && (
                <button
                  role="tab"
                  aria-pressed={tab === "repayments"}
                  aria-selected={tab === "repayments"}
                  onClick={() => switchTab("repayments")}
                >
                  Repayments
                </button>
              )}
            </div>

            {(isManager ||
              (account.role === "Storekeeper" && tab === "inventory")) && (
              <div className="actions report-export">
                <button onClick={() => exportReport("pdf")}>
                  Export PDF
                </button>
                <button onClick={() => exportReport("xlsx")}>
                  Export Excel
                </button>
              </div>
            )}

            {tab === "sales" && isManager && (
              <>
                {salesData && (
                  <div className="kpis">
                    <div className="kpi hero">
                      <div className="label">Total sales</div>
                      <div className="value">
                        {formatKsh(salesData.totals.total)}
                      </div>
                      <div className="sub">
                        {salesData.totals.sales_count} sale
                        {salesData.totals.sales_count === 1 ? "" : "s"}
                      </div>
                    </div>
                    <div className="kpi">
                      <div className="label">Cash sales</div>
                      <div className="value">
                        {formatKsh(salesData.totals.cash)}
                      </div>
                    </div>
                    <div className="kpi">
                      <div className="label">Credit sales</div>
                      <div className="value">
                        {formatKsh(salesData.totals.credit)}
                      </div>
                    </div>
                    <div className="kpi">
                      <div className="label">Discounts</div>
                      <div className="value">
                        {formatKsh(salesData.totals.discount)}
                      </div>
                    </div>
                  </div>
                )}
                <div className="sheet">
                  <form className="filters" onSubmit={applyFilters}>
                    <label>
                      Period
                      <select
                        value={period}
                        onChange={(e) => setPeriod(e.target.value as Period)}
                      >
                        <option value="daily">Daily</option>
                        <option value="weekly">Weekly</option>
                        <option value="monthly">Monthly</option>
                      </select>
                    </label>
                    <label>
                      Start date
                      <input
                        type="date"
                        value={start}
                        onChange={(e) => setStart(e.target.value)}
                      />
                    </label>
                    <label>
                      End date
                      <input
                        type="date"
                        value={end}
                        onChange={(e) => setEnd(e.target.value)}
                      />
                    </label>
                    <button type="submit" className="green">
                      Apply
                    </button>
                  </form>
                  {loading ? (
                    <div className="empty">Loading…</div>
                  ) : !salesData?.buckets?.length ? (
                    <div className="empty">No sales in this date range.</div>
                  ) : (
                    <div className="table-wrap">
                      <table>
                        <thead>
                          <tr>
                            <th>Period</th>
                            <th className="num">Sales</th>
                            <th className="num">Cash</th>
                            <th className="num">Credit</th>
                            <th className="num">Discount</th>
                            <th className="num">Total</th>
                          </tr>
                        </thead>
                        <tbody>
                          {salesData.buckets.map((b: any) => (
                            <tr key={b.period}>
                              <td>{b.period}</td>
                              <td className="num">{b.sales_count}</td>
                              <td className="num">{formatKsh(b.cash)}</td>
                              <td className="num">{formatKsh(b.credit)}</td>
                              <td className="num">{formatKsh(b.discount)}</td>
                              <td className="num">
                                <strong>{formatKsh(b.total)}</strong>
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  )}
                </div>
              </>
            )}

            {tab === "debts" && isManager && (
              <>
                {debtsData && (
                  <div className="kpis">
                    <div className="kpi hero">
                      <div className="label">Outstanding</div>
                      <div className="value">
                        {formatKsh(debtsData.totals.outstanding)}
                      </div>
                      <div className="sub">
                        {debtsData.totals.count} debt
                        {debtsData.totals.count === 1 ? "" : "s"}
                      </div>
                    </div>
                    <div
                      className={`kpi ${debtsData.totals.overdue_count > 0 ? "warn" : ""}`}
                    >
                      <div className="label">
                        Overdue (&gt;{debtsData.overdue_days}d)
                      </div>
                      <div className="value">
                        {formatKsh(debtsData.totals.overdue_amount)}
                      </div>
                      <div className="sub">
                        {debtsData.totals.overdue_count} overdue
                      </div>
                    </div>
                    <div className="kpi">
                      <div className="label">Original total</div>
                      <div className="value">
                        {formatKsh(debtsData.totals.original_amount)}
                      </div>
                    </div>
                    <div className="kpi">
                      <div className="label">Collected</div>
                      <div className="value">
                        {formatKsh(debtsData.totals.amount_paid)}
                      </div>
                    </div>
                  </div>
                )}
                <div className="sheet">
                  <form className="filters" onSubmit={applyFilters}>
                    <label>
                      Status
                      <select
                        value={debtStatus}
                        onChange={(e) => setDebtStatus(e.target.value)}
                      >
                        <option value="">All</option>
                        <option value="UNPAID">Unpaid</option>
                        <option value="PARTIALLY_PAID">Partially paid</option>
                        <option value="PAID">Paid</option>
                      </select>
                    </label>
                    <label className="check">
                      <input
                        type="checkbox"
                        checked={overdueOnly}
                        onChange={(e) => setOverdueOnly(e.target.checked)}
                      />
                      Overdue only
                    </label>
                    <button type="submit" className="green">
                      Apply
                    </button>
                  </form>
                  {loading ? (
                    <div className="empty">Loading…</div>
                  ) : !debtsData?.debts?.length ? (
                    <div className="empty">No matching debts.</div>
                  ) : (
                    <div className="table-wrap">
                      <table>
                        <thead>
                          <tr>
                            <th>Customer</th>
                            <th>Status</th>
                            <th className="num">Age (days)</th>
                            <th className="num">Original</th>
                            <th className="num">Paid</th>
                            <th className="num">Balance</th>
                          </tr>
                        </thead>
                        <tbody>
                          {debtsData.debts.map((d: any) => (
                            <tr
                              key={d.id}
                              className={d.overdue ? "warn" : ""}
                            >
                              <td>
                                <Link to={`/debts/${d.id}`}>
                                  {d.customer_name}
                                </Link>
                              </td>
                              <td>
                                <span
                                  className={`pill ${d.overdue ? "warn" : ""}`}
                                >
                                  {d.overdue ? "OVERDUE" : d.status}
                                </span>
                              </td>
                              <td className="num">{d.age_days}</td>
                              <td className="num">
                                {formatKsh(d.original_amount)}
                              </td>
                              <td className="num">
                                {formatKsh(d.amount_paid)}
                              </td>
                              <td className="num">
                                <strong>{formatKsh(d.balance)}</strong>
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  )}
                </div>
              </>
            )}

            {tab === "inventory" && canInventory && (
              <>
                {inventoryData && (
                  <div className="kpis">
                    <div className="kpi">
                      <div className="label">Products</div>
                      <div className="value">
                        {inventoryData.totals.product_count}
                      </div>
                    </div>
                    <div
                      className={`kpi ${inventoryData.totals.low_stock_count > 0 ? "warn" : ""}`}
                    >
                      <div className="label">Low stock</div>
                      <div className="value">
                        {inventoryData.totals.low_stock_count}
                      </div>
                    </div>
                    <div className="kpi">
                      <div className="label">Cost value</div>
                      <div className="value">
                        {formatKsh(inventoryData.totals.cost_value)}
                      </div>
                    </div>
                    <div className="kpi hero">
                      <div className="label">Retail value</div>
                      <div className="value">
                        {formatKsh(inventoryData.totals.retail_value)}
                      </div>
                    </div>
                  </div>
                )}
                <div className="sheet">
                  <form className="filters" onSubmit={applyFilters}>
                    <label className="check">
                      <input
                        type="checkbox"
                        checked={lowOnly}
                        onChange={(e) => setLowOnly(e.target.checked)}
                      />
                      Low stock only
                    </label>
                    <button type="submit" className="green">
                      Apply
                    </button>
                  </form>
                  {loading ? (
                    <div className="empty">Loading…</div>
                  ) : !inventoryData?.products?.length ? (
                    <div className="empty">No matching products.</div>
                  ) : (
                    <div className="table-wrap">
                      <table>
                        <thead>
                          <tr>
                            <th>Product</th>
                            <th>Category</th>
                            <th className="num">Stock</th>
                            <th className="num">Threshold</th>
                            <th className="num">Cost value</th>
                            <th className="num">Retail value</th>
                          </tr>
                        </thead>
                        <tbody>
                          {inventoryData.products.map((p: any) => (
                            <tr key={p.id} className={p.low ? "warn" : ""}>
                              <td>
                                <strong>{p.name}</strong>
                              </td>
                              <td>{p.category}</td>
                              <td className="num">
                                {p.quantity} {p.unit}
                              </td>
                              <td className="num">
                                {p.threshold} {p.unit}
                              </td>
                              <td className="num">
                                {formatKsh(p.cost_value)}
                              </td>
                              <td className="num">
                                <strong>{formatKsh(p.retail_value)}</strong>
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  )}
                </div>
              </>
            )}

            {tab === "borrowings" && isManager && (
              <>
                {borrowingsData && (
                  <div className="kpis">
                    <div className="kpi">
                      <div className="label">Active loans</div>
                      <div className="value">
                        {borrowingsData.totals.active_loans}
                      </div>
                    </div>
                    <div
                      className={`kpi ${borrowingsData.totals.overdue_loans > 0 ? "warn" : ""}`}
                    >
                      <div className="label">Overdue loans</div>
                      <div className="value">
                        {borrowingsData.totals.overdue_loans}
                      </div>
                    </div>
                    <div className="kpi">
                      <div className="label">Units out</div>
                      <div className="value">
                        {borrowingsData.totals.total_outstanding_units}
                      </div>
                    </div>
                    <div
                      className={`kpi ${borrowingsData.totals.overdue_units > 0 ? "warn" : ""}`}
                    >
                      <div className="label">Overdue units</div>
                      <div className="value">
                        {borrowingsData.totals.overdue_units}
                      </div>
                    </div>
                  </div>
                )}
                <div className="sheet">
                  {loading ? (
                    <div className="empty">Loading…</div>
                  ) : !borrowingsData?.borrowings?.length ? (
                    <div className="empty">No unreturned borrowed items.</div>
                  ) : (
                    <div className="table-wrap">
                      <table>
                        <thead>
                          <tr>
                            <th>Item</th>
                            <th>Customer</th>
                            <th>Due date</th>
                            <th>Status</th>
                            <th className="num">Borrowed</th>
                            <th className="num">Good</th>
                            <th className="num">Damaged</th>
                            <th className="num">Missing</th>
                            <th className="num">Out</th>
                          </tr>
                        </thead>
                        <tbody>
                          {borrowingsData.borrowings.map((b: any) => (
                            <tr
                              key={b.id}
                              className={b.overdue ? "warn" : ""}
                            >
                              <td>
                                <strong>{b.item_name}</strong>
                              </td>
                              <td>{b.customer_name}</td>
                              <td>{b.due_date}</td>
                              <td>
                                <span
                                  className={`pill ${b.overdue ? "warn" : ""}`}
                                >
                                  {b.overdue
                                    ? `OVERDUE (${b.days_overdue}d)`
                                    : b.status}
                                </span>
                              </td>
                              <td className="num">{b.quantity}</td>
                              <td className="num">{b.returned_good}</td>
                              <td className="num">{b.returned_damaged}</td>
                              <td className="num">{b.returned_missing}</td>
                              <td className="num">
                                <strong>{b.outstanding}</strong>
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  )}
                </div>
              </>
            )}

            {tab === "repayments" && isManager && (
              <>
                {repaymentsData && (
                  <div className="kpis">
                    <div className="kpi hero">
                      <div className="label">Total collected</div>
                      <div className="value">
                        {formatKsh(repaymentsData.totals.total)}
                      </div>
                      <div className="sub">
                        {repaymentsData.totals.count} payment
                        {repaymentsData.totals.count === 1 ? "" : "s"}
                      </div>
                    </div>
                    <div className="kpi">
                      <div className="label">Cash</div>
                      <div className="value">
                        {formatKsh(repaymentsData.totals.cash)}
                      </div>
                    </div>
                    <div className="kpi">
                      <div className="label">M-Pesa</div>
                      <div className="value">
                        {formatKsh(repaymentsData.totals.mpesa)}
                      </div>
                    </div>
                  </div>
                )}
                <div className="sheet">
                  <form className="filters" onSubmit={applyFilters}>
                    <label>
                      Start date
                      <input
                        type="date"
                        value={start}
                        onChange={(e) => setStart(e.target.value)}
                      />
                    </label>
                    <label>
                      End date
                      <input
                        type="date"
                        value={end}
                        onChange={(e) => setEnd(e.target.value)}
                      />
                    </label>
                    <label>
                      Customer
                      <select
                        value={customerId}
                        onChange={(e) => setCustomerId(e.target.value)}
                      >
                        <option value="">All customers</option>
                        {customers.map((c) => (
                          <option key={c.id} value={c.id}>
                            {c.name}
                          </option>
                        ))}
                      </select>
                    </label>
                    <button type="submit" className="green">
                      Apply
                    </button>
                  </form>
                  {loading ? (
                    <div className="empty">Loading…</div>
                  ) : !repaymentsData?.repayments?.length ? (
                    <div className="empty">
                      No repayments in this date range.
                    </div>
                  ) : (
                    <div className="table-wrap">
                      <table>
                        <thead>
                          <tr>
                            <th>Date</th>
                            <th>Customer</th>
                            <th>Method</th>
                            <th>Verification</th>
                            <th>Reference</th>
                            <th className="num">Amount</th>
                          </tr>
                        </thead>
                        <tbody>
                          {repaymentsData.repayments.map((r: any) => (
                            <tr key={r.id}>
                              <td>
                                {new Date(r.created_at).toLocaleString(
                                  "en-KE",
                                  { timeZone: "Africa/Nairobi" },
                                )}
                              </td>
                              <td>
                                <Link to={`/customers/${r.customer_id}`}>
                                  {r.customer_name}
                                </Link>
                              </td>
                              <td>{r.method}</td>
                              <td>
                                {r.verification === "PROVIDER_VERIFIED"
                                  ? "Provider verified"
                                  : "Manual"}
                              </td>
                              <td>{r.reference || "—"}</td>
                              <td className="num">
                                <strong>{formatKsh(r.amount)}</strong>
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  )}
                </div>
              </>
            )}
          </>
        ) : null}
      </div>
    </div>
  );
}
