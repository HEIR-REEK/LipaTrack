import { useState, useEffect, type FormEvent } from "react";
import { Link, useNavigate } from "react-router-dom";
import Decimal from "decimal.js";
import { ArrowLeft, ChevronRight, Wallet, CheckCircle2 } from "lucide-react";
import { post } from "./api";
import "./inventory.css";
import "./sales.css";
import "./debts.css";
const D = Decimal.clone({ precision: 48 });
const labels = {
  UNPAID: "Unpaid",
  PARTIALLY_PAID: "Partially paid",
  PAID: "Paid",
};
type Debt = {
  id: string;
  customer_name: string;
  customer_id: string;
  original_amount: string;
  amount_paid: string;
  balance: string;
  status: keyof typeof labels;
  created_at: string;
  sale_id: string;
};
type Payment = {
  id: string;
  amount: string;
  method: string;
  reference: string | null;
  verification: string;
  created_at: string;
};
type Detail = Debt & { payments: Payment[] };
type Profile = { name: string; phone: string; location: string; notes: string };
type Sale = {
  id: string;
  total: string;
  sale_type: string;
  created_at: string;
};
const money = (s: string | Decimal) =>
  "KSh " + new D(s).toFixed(2).replace(/\B(?=(\d{3})+\.)/g, ",");
const date = (s: string) =>
  new Date(s).toLocaleString("en-KE", {
    timeZone: "Africa/Nairobi",
    dateStyle: "medium",
    timeStyle: "short",
  });
function History({ payments }: { payments: Payment[] }) {
  return (
    <>
      <h3>Payment history</h3>
      {!payments.length && <p>No repayments recorded.</p>}
      {payments.map((p) => (
        <div className="row" key={p.id}>
          <div>
            <strong>
              {p.method === "MPESA" ? "M-Pesa" : "Cash"} ·{" "}
              {p.verification === "MANUAL" ? "Manual" : "Provider verified"}
            </strong>
            <p>
              {date(p.created_at)} {p.reference && " · " + p.reference}
            </p>
          </div>
          <b>{money(p.amount)}</b>
        </div>
      ))}
    </>
  );
}
export function Debts({ page }: { page: string }) {
  const [section, id] = page.split("/"),
    profile = section === "customers",
    navigate = useNavigate();
  const [debts, setDebts] = useState<Debt[]>(),
    [detail, setDetail] = useState<Detail>(),
    [person, setPerson] = useState<Profile>(),
    [sales, setSales] = useState<Sale[]>([]),
    [payments, setPayments] = useState<Payment[]>([]),
    [status, filter] = useState(""),
    [error, fail] = useState(""),
    [busy, setBusy] = useState(false),
    [key, setKey] = useState(""),
    [saved, setSaved] = useState(false),
    [attempt, setAttempt] = useState(0);
  async function api<T>(path: string, options?: RequestInit): Promise<T> {
    const send = () => fetch("/api/v1/" + path, options);
    let res = await send();
    if (res.status === 401) {
      const r = await post("refresh");
      res = r.ok ? await send() : r;
    }
    if (res.status === 401) navigate("/login", { replace: true });
    if (!res.ok)
      throw Error(
        (await res.json().catch(() => null))?.detail ||
          "Request failed. Please retry.",
      );
    return res.json();
  }
  useEffect(() => {
    async function load() {
      fail("");
      if (profile) {
        setPerson(await api<Profile>(page));
        setSales(await api<Sale[]>("sales?customer_id=" + id));
        const list = await api<Detail[]>(
          "debts?include_payments=true&customer_id=" + id,
        );
        const history = list.flatMap((d) => d.payments);
        setPayments(
          history.sort(
            (a, b) => Date.parse(b.created_at) - Date.parse(a.created_at),
          ),
        );
        setDebts(list);
      } else if (id) setDetail(await api<Detail>(page));
      else setDebts(await api<Debt[]>("debts"));
    }
    void load().catch((e) => fail(e.message));
  }, [attempt]);
  async function repay(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (busy) return;
    const body = Object.fromEntries(new FormData(e.currentTarget));
    setBusy(true);
    fail("");
    try {
      const updated = await api<Detail>(page + "/payments", {
        method: "POST",
        headers: { "Content-Type": "application/json", "Idempotency-Key": key },
        body: JSON.stringify(body),
      });
      setDetail(updated);
      setKey("");
      setSaved(true);
    } catch (e) {
      fail(
        e instanceof Error
          ? e.message
          : "Check payment history before retrying.",
      );
    } finally {
      setBusy(false);
    }
  }
  const shown = debts?.filter((d) => !status || d.status === status) ?? [];
  const total =
    debts?.reduce((s, d) => s.plus(d.balance), new D(0)) ?? new D(0);
  const badge = (d: Debt) => (
    <span className={"badge " + d.status}>{labels[d.status]}</span>
  );
  return (
    <div className="inv pos ledger">
      <div className="wrap">
        <nav>
          <Link to={id ? (profile ? "/customers" : "/debts") : "/dashboard"}>
            <ArrowLeft size={18} />
            {id ? (profile ? "Customers" : "All debts") : "Dashboard"}
          </Link>
          <Link to="/sales">Sales history</Link>
          <Link to="/transaction">Add transaction</Link>
        </nav>
        <header>
          <h2>
            {person?.name ||
              (detail
                ? "Debt details"
                : profile
                  ? "Customer profile"
                  : "Debts")}
          </h2>
          {detail && badge(detail)}
        </header>
        {person && (
          <p>
            {[person.phone, person.location, person.notes]
              .filter(Boolean)
              .join(" · ")}
          </p>
        )}
        {!detail &&
          !debts &&
          (error ? (
            <button onClick={() => setAttempt(attempt + 1)}>
              {error} · Retry
            </button>
          ) : (
            "Loading…"
          ))}
        {(detail || debts) && (
          <div className="balance">
            <Wallet />
            <div>
              {detail ? "Remaining balance" : "Total outstanding"}
              <div className="text-3xl font-bold">
                {money(detail?.balance ?? total)}
              </div>
            </div>
          </div>
        )}
        {detail ? (
          <div className="sheet">
            <Link to={"/customers/" + detail.customer_id}>
              {detail.customer_name}
              <ChevronRight size={18} />
            </Link>
            <p>
              {date(detail.created_at)} · Sale #{detail.sale_id.slice(0, 8)}
            </p>
            <div className="row">
              <b>Original {money(detail.original_amount)}</b>
              <b>Paid {money(detail.amount_paid)}</b>
            </div>
            {saved && (
              <div
                role="status"
                className="flex items-center gap-2 my-4 text-emerald-800"
              >
                <CheckCircle2 size={18} />
                Repayment recorded
              </div>
            )}
            {detail.status !== "PAID" &&
              (key ? (
                <form onSubmit={repay}>
                  <fieldset disabled={busy}>
                    <label>
                      Amount (KSh)
                      <input
                        required
                        name="amount"
                        type="number"
                        step="0.01"
                        min="0.01"
                        max={detail.balance}
                      />
                    </label>
                    <label>
                      Payment method
                      <select name="method">
                        <option value="CASH">Cash</option>
                        <option value="MPESA">M-Pesa (manual)</option>
                      </select>
                    </label>
                    <label>
                      Reference (optional)
                      <input name="reference" maxLength={100} />
                    </label>
                    <p>
                      Manual record only. No payment is collected or verified by
                      LipaTrack.
                    </p>
                    <div className="actions">
                      <button className="green">Save repayment</button>
                      <button
                        type="button"
                        onClick={() => {
                          setKey("");
                          fail("");
                        }}
                      >
                        Cancel
                      </button>
                    </div>
                  </fieldset>
                </form>
              ) : (
                <button
                  className="green mt-5"
                  onClick={() => {
                    setSaved(false);
                    setKey(crypto.randomUUID());
                  }}
                >
                  Record repayment
                </button>
              ))}
            {error && (
              <p role="alert" className="text-red-700">
                {error}
              </p>
            )}
            <History payments={detail.payments} />
          </div>
        ) : (
          debts && (
            <div className="sheet">
              {profile ? (
                <h3>Debts</h3>
              ) : (
                <div className="actions">
                  {Object.entries({ "": "All", ...labels }).map(
                    ([value, label]) => (
                      <button
                        key={value}
                        aria-pressed={value === status}
                        onClick={() => filter(value)}
                      >
                        {label}
                      </button>
                    ),
                  )}
                </div>
              )}
              {!shown.length && <p>No matching debts.</p>}
              {shown.map((d) => (
                <Link className="row" to={"/debts/" + d.id} key={d.id}>
                  <div>
                    <strong>{d.customer_name}</strong>
                    <p>
                      {date(d.created_at)} · {money(d.original_amount)}
                    </p>
                  </div>
                  {badge(d)}
                  <b>{money(d.balance)} due</b>
                  <ChevronRight size={18} />
                </Link>
              ))}
              {profile && (
                <>
                  <History payments={payments} />
                  <Link to={"/borrowings?customer=" + id}>
                    Borrowed items →
                  </Link>
                  <h3>Transactions</h3>
                  {!sales.length && <p>No sales yet.</p>}
                  {sales.map((s) => (
                    <div className="row" key={s.id}>
                      {date(s.created_at)} · {s.sale_type}
                      <strong>{money(s.total)}</strong>
                    </div>
                  ))}
                </>
              )}
            </div>
          )
        )}
      </div>
    </div>
  );
}
