import { useState, useEffect, type FormEvent } from "react";
import { Link, useNavigate } from "react-router-dom";
import Decimal from "decimal.js";
import {
  ArrowLeft,
  ChevronRight,
  Wallet,
  CheckCircle2,
  Smartphone,
} from "lucide-react";
import { post } from "./api";
import { currentOwner, enqueueOffline } from "./offlineQueue";
import { ReminderControl, type ReminderStatus } from "./ReminderControl";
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
type MpesaStatus = { configured: boolean; environment: string };
type MpesaRequest = {
  id: string;
  debt_id: string;
  phone: string;
  amount: string;
  checkout_request_id: string | null;
  mpesa_receipt: string | null;
  status:
    | "PENDING"
    | "CONFIRMED"
    | "FAILED"
    | "CANCELLED"
    | "RECONCILE_REQUIRED";
  result_code: number | null;
  result_desc: string | null;
  callback_received_at: string | null;
  created_at: string;
};
const mpesaLabels: Record<MpesaRequest["status"], string> = {
  PENDING: "Waiting for PIN",
  CONFIRMED: "Paid",
  FAILED: "Failed",
  CANCELLED: "Cancelled",
  RECONCILE_REQUIRED: "Needs review",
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
    [queued, setQueued] = useState(""),
    [busy, setBusy] = useState(false),
    [key, setKey] = useState(""),
    [saved, setSaved] = useState(false),
    [mpesa, setMpesa] = useState<MpesaStatus>(),
    [mpesaRequests, setMpesaRequests] = useState<MpesaRequest[]>([]),
    [mpesaForm, setMpesaForm] = useState(false),
    [mpesaKey, setMpesaKey] = useState(""),
    [mpesaPhone, setMpesaPhone] = useState(""),
    [mpesaAmount, setMpesaAmount] = useState(""),
    [mpesaNote, setMpesaNote] = useState(""),
    [mpesaBusy, setMpesaBusy] = useState(false),
    [reminders, setReminders] = useState<ReminderStatus>(),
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
      } else if (id) {
        const [current, mpesaStatus, reminderStatus] = await Promise.all([
          api<Detail>(page),
          api<MpesaStatus>("mpesa/status").catch(() => undefined),
          api<ReminderStatus>("reminders/status").catch(() => undefined),
        ]);
        setDetail(current);
        setMpesa(mpesaStatus);
        setReminders(reminderStatus);
        if (mpesaStatus?.configured) {
          setMpesaRequests(
            await api<MpesaRequest[]>(page + "/mpesa-requests"),
          );
          if (current.status !== "PAID") {
            const contact = await api<Profile>(
              "customers/" + current.customer_id,
            );
            setMpesaPhone((phone) => phone || contact.phone);
            const whole = Math.floor(Number(current.balance));
            setMpesaAmount((amount) =>
              amount || (whole > 0 ? String(whole) : ""),
            );
          }
        }
      } else setDebts(await api<Debt[]>("debts"));
    }
    void load().catch((e) => fail(e.message));
  }, [attempt]);
  useEffect(() => {
    const refresh = () => setAttempt((current) => current + 1);
    window.addEventListener("lipatrack-synced", refresh);
    return () => window.removeEventListener("lipatrack-synced", refresh);
  }, []);
  async function repay(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (busy) return;
    const body = Object.fromEntries(new FormData(e.currentTarget));
    setBusy(true);
    fail("");
    setQueued("");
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
      if (e instanceof TypeError) {
        try {
          await enqueueOffline({
            path: page + "/payments",
            label: `Repayment · ${money(String(body.amount))} · ${
              detail?.customer_name ?? "Customer"
            }`,
            body,
            idempotencyKey: key,
            owner: currentOwner(),
          });
        } catch {
          fail("Could not save this repayment on the device. Keep the page open and retry.");
          return;
        }
        setSaved(false);
        setKey("");
        setQueued(
          "Offline — repayment saved on this device and will sync when the connection returns.",
        );
      } else {
        fail(
          e instanceof Error
            ? e.message
            : "Check payment history before retrying.",
        );
      }
    } finally {
      setBusy(false);
    }
  }
  useEffect(() => {
    if (profile || !id) return;
    const recentlyPending = mpesaRequests.some(
      (request) =>
        request.status === "PENDING" &&
        Date.now() - Date.parse(request.created_at) < 10 * 60 * 1000,
    );
    if (!recentlyPending) return;
    const timer = setInterval(() => {
      void (async () => {
        try {
          const rows = await api<MpesaRequest[]>(page + "/mpesa-requests");
          setMpesaRequests(rows);
          if (rows.some((request) => request.status === "CONFIRMED")) {
            setDetail(await api<Detail>(page));
            setMpesaNote("M-Pesa payment confirmed.");
          }
        } catch {
          // Keep the request visible; the user can check again manually.
        }
      })();
    }, 5000);
    return () => clearInterval(timer);
  }, [profile, id, page, mpesaRequests]);
  function openMpesa() {
    setMpesaForm(true);
    setMpesaKey(crypto.randomUUID());
    setMpesaNote("");
    setMpesaPhone((phone) => phone || "");
    setMpesaAmount((amount) =>
      amount ||
      (detail ? String(Math.floor(Number(detail.balance)) || "") : ""),
    );
  }
  async function sendStk(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (mpesaBusy || !detail) return;
    setMpesaBusy(true);
    fail("");
    setMpesaNote("");
    try {
      const request = await api<MpesaRequest>(page + "/mpesa-stk", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": mpesaKey,
        },
        body: JSON.stringify({ phone: mpesaPhone, amount: mpesaAmount }),
      });
      setMpesaRequests((rows) => [
        request,
        ...rows.filter((row) => row.id !== request.id),
      ]);
      setMpesaForm(false);
      setMpesaKey("");
      setMpesaNote(
        `STK Push sent to ${request.phone}. Ask the customer to enter their M-Pesa PIN.`,
      );
    } catch (e) {
      fail(e instanceof Error ? e.message : "Could not start M-Pesa payment.");
    } finally {
      setMpesaBusy(false);
    }
  }
  async function refreshMpesa() {
    try {
      const rows = await api<MpesaRequest[]>(page + "/mpesa-requests");
      setMpesaRequests(rows);
      if (rows.some((request) => request.status === "CONFIRMED")) {
        setDetail(await api<Detail>(page));
        setMpesaNote("M-Pesa payment confirmed.");
      }
    } catch (e) {
      fail(e instanceof Error ? e.message : "Could not check M-Pesa status.");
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
            {queued && (
              <div
                role="status"
                className="flex items-center gap-2 my-4 text-amber-800"
              >
                <CheckCircle2 size={18} />
                {queued}
              </div>
            )}
            {mpesa?.configured && detail.status !== "PAID" && (
              <div className="integration-panel mpesa-panel">
                <div className="integration-head">
                  <strong>
                    <Smartphone size={16} /> M-Pesa payment
                  </strong>
                  <span className="status-pill">{mpesa.environment}</span>
                </div>
                {mpesaNote && (
                  <p role="status" className="text-emerald-800">
                    {mpesaNote}
                  </p>
                )}
                {mpesaForm ? (
                  <form onSubmit={sendStk}>
                    <fieldset disabled={mpesaBusy}>
                      <label>
                        Customer phone
                        <input
                          required
                          name="phone"
                          inputMode="tel"
                          placeholder="0712345678"
                          value={mpesaPhone}
                          onChange={(e) => {
                            setMpesaPhone(e.target.value);
                            setMpesaKey(crypto.randomUUID());
                          }}
                        />
                      </label>
                      <label>
                        Amount (KSh)
                        <input
                          required
                          name="amount"
                          type="number"
                          min="1"
                          step="1"
                          max={detail.balance}
                          value={mpesaAmount}
                          onChange={(e) => {
                            setMpesaAmount(e.target.value);
                            setMpesaKey(crypto.randomUUID());
                          }}
                        />
                      </label>
                      <p>
                        Whole KSh only. LipaTrack sends an STK Push and records
                        the payment only after Safaricom confirms it.
                      </p>
                      <div className="actions">
                        <button className="green">Send STK Push</button>
                        <button
                          type="button"
                          onClick={() => {
                            setMpesaForm(false);
                            setMpesaKey("");
                          }}
                        >
                          Cancel
                        </button>
                      </div>
                    </fieldset>
                  </form>
                ) : (
                  <button className="green mt-2" onClick={openMpesa}>
                    Pay with M-Pesa
                  </button>
                )}
              </div>
            )}
            {mpesaRequests.length > 0 && (
              <div className="integration-panel mpesa-requests">
                <div className="integration-head">
                  <strong>M-Pesa requests</strong>
                  <button type="button" onClick={() => void refreshMpesa()}>
                    Check status
                  </button>
                </div>
                {mpesaRequests.slice(0, 5).map((request) => (
                  <div className="row" key={request.id}>
                    <div>
                      <strong>
                        {money(request.amount)} · {request.phone}
                      </strong>
                      <p>
                        {date(request.created_at)}
                        {request.mpesa_receipt
                          ? ` · ${request.mpesa_receipt}`
                          : ""}
                        {request.result_desc ? ` · ${request.result_desc}` : ""}
                      </p>
                    </div>
                    <span className={`status-pill ${request.status}`}>
                      {mpesaLabels[request.status]}
                    </span>
                  </div>
                ))}
                {mpesaRequests.some(
                  (request) => request.status === "RECONCILE_REQUIRED",
                ) && (
                  <p className="mpesa-note">
                    No payment was recorded for the request needing review.
                    Check the M-Pesa statement; if funds arrived, record a
                    manual M-Pesa repayment below.
                  </p>
                )}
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
                    setQueued("");
                    setKey(crypto.randomUUID());
                  }}
                >
                  Record repayment
                </button>
              ))}
            {detail.status !== "PAID" && (
              <ReminderControl
                kind="OVERDUE_DEBT"
                entityId={detail.id}
                status={reminders}
              />
            )}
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
