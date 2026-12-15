import { useEffect, useState, type FormEvent } from "react";
import { ArrowLeft, PackageOpen, Plus } from "lucide-react";
import { Link, useSearchParams, useNavigate } from "react-router-dom";
import { post } from "./api";
import { ReminderControl, type ReminderStatus } from "./ReminderControl";
import "./inventory.css";
import "./sales.css";
import "./lending.css";
type Item = { id: string; name: string; total: number; available: number };
type Contact = { id: string; name: string; phone: string };
const labels = {
  OUT: "Out",
  OVERDUE: "Overdue",
  PARTIALLY_RETURNED: "Partially returned",
  RETURNED: "Closed",
};
type Loan = {
  id: string;
  customer: string;
  customer_id: string;
  item: string;
  quantity: number;
  outstanding: number;
  condition: string;
  borrowed_on: string;
  due_date: string;
  status: keyof typeof labels;
  returns: { condition: string; quantity: number; created_at: string }[];
};
type Dialog = {
  mode: "Add item" | "Edit item" | "Borrow item" | "Return item";
  item?: Item;
  loan?: Loan;
  key: string;
};
const today = () =>
  new Intl.DateTimeFormat("sv-SE", { timeZone: "Africa/Nairobi" }).format(
    new Date(),
  );
export function Lending() {
  const navigate = useNavigate(),
    [params] = useSearchParams(),
    cid = params.get("customer") || "";
  const [data, setData] = useState<{
      items: Item[];
      contacts: Contact[];
      loans: Loan[];
      role: string;
      reminders?: ReminderStatus;
    }>(),
    [dialog, show] = useState<Dialog>(),
    [error, fail] = useState(""),
    [busy, setBusy] = useState(false),
    [tab, filter] = useState(cid ? "History" : "Outstanding");
  async function api(path: string, options?: RequestInit) {
    const send = () => fetch("/api/v1/" + path, options);
    let r = await send();
    if (r.status === 401) {
      const refresh = await post("refresh");
      r = refresh.ok ? await send() : refresh;
    }
    if (r.status === 401) navigate("/login", { replace: true });
    if (!r.ok)
      throw Error(
        (await r.json().catch(() => null))?.detail ||
          "Could not complete request",
      );
    return r.json();
  }
  async function load() {
    fail("");
    try {
      const { role } = await api("businesses");
      const items = await api("items-for-lending"),
        contacts = await api("customers"),
        loans = await api("borrowings");
      const reminders = ["Owner", "Manager"].includes(role)
        ? await api("reminders/status").catch(() => undefined)
        : undefined;
      setData({ items, contacts, loans, role, reminders });
    } catch (e) {
      fail(String(e));
    }
  }
  useEffect(() => {
    void load();
  }, []);
  function open(mode: Dialog["mode"], item?: Item, loan?: Loan) {
    fail("");
    show({ mode, item, loan, key: crypto.randomUUID() });
  }
  async function save(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (busy || !dialog) return;
    setBusy(true);
    fail("");
    const { mode, item, loan, key } = dialog;
    const values = Object.fromEntries(new FormData(e.currentTarget));
    const management = mode === "Add item" || mode === "Edit item";
    const path = management
      ? "items-for-lending" + (item ? "/" + item.id : "")
      : loan
        ? "borrowings/" + loan.id + "/returns"
        : "borrowings";
    try {
      await api(path, {
        method: mode === "Edit item" ? "PUT" : "POST",
        headers: { "Content-Type": "application/json", "Idempotency-Key": key },
        body: JSON.stringify(
          management
            ? { ...values, total: Number(values.total) }
            : { ...values, quantity: Number(values.quantity) },
        ),
      });
      show(undefined);
      filter(management ? "Items" : loan ? "History" : "Outstanding");
      await load();
    } catch (e) {
      fail(String(e));
    } finally {
      setBusy(false);
    }
  }
  if (!data)
    return (
      <div className="p-8">
        <Link to="/dashboard">Dashboard</Link>
        {error ? (
          <button onClick={load}>{error} · Retry</button>
        ) : (
          <p>Loading items…</p>
        )}
      </div>
    );
  const { items, contacts, loans, role } = data,
    manage = ["Owner", "Manager"].includes(role),
    name = contacts.find((c) => c.id === cid)?.name;
  const filtered = loans.filter(
    (l) =>
      (!cid || l.customer_id === cid) &&
      (tab === "History" ||
        (tab === "Overdue" ? l.status === "OVERDUE" : l.outstanding > 0)),
  );
  return (
    <div className="inv pos lending">
      <div className="wrap">
        <nav>
          <Link to={cid ? "/customers/" + cid : "/dashboard"}>
            <ArrowLeft size={18} />
            {name || "Dashboard"}
          </Link>
          <Link to="/customers">Customers</Link>
        </nav>
        <header>
          <h2>Borrowed items</h2>
          <div className="actions">
            {manage && (
              <button onClick={() => open("Add item")}>
                <Plus size={16} />
                Add item
              </button>
            )}
            <button className="green" onClick={() => open("Borrow item")}>
              <PackageOpen size={17} />
              Borrow item
            </button>
          </div>
        </header>
        {cid && (
          <p>
            Borrowings for {name} ·{" "}
            <Link className="inline-flex" to="/borrowings">
              Show all customers
            </Link>
          </p>
        )}
        <div className="sheet">
          <div className="actions">
            {["Outstanding", "Overdue", "History", "Items"].map((t) => (
              <button
                key={t}
                onClick={() => filter(t)}
                aria-pressed={tab === t}
              >
                {t}
              </button>
            ))}
          </div>
          {error && !dialog && (
            <button role="alert" onClick={load}>
              {error} · Refresh
            </button>
          )}
          {tab === "Items" ? (
            items.length ? (
              items.map((i) => (
                <div className="row" key={i.id}>
                  <strong>{i.name}</strong>
                  <b>
                    {i.available} of {i.total} available
                  </b>
                  {manage && (
                    <button onClick={() => open("Edit item", i)}>Edit</button>
                  )}
                </div>
              ))
            ) : (
              <p>No reusable items registered.</p>
            )
          ) : !filtered.length ? (
            <p>
              No {tab === "History" ? "recorded" : tab.toLowerCase()}{" "}
              borrowings.
            </p>
          ) : (
            filtered.map((l) => (
              <div key={l.id} className="loan">
                <div className="row">
                  <div>
                    <strong>
                      {l.item} · {l.outstanding} outstanding
                    </strong>
                    <Link to={"/customers/" + l.customer_id}>{l.customer}</Link>
                  </div>
                  <div className={l.status === "OVERDUE" ? "late" : ""}>
                    <b>{labels[l.status]}</b>
                    <div>Due {l.due_date}</div>
                  </div>
                  {l.outstanding > 0 && (
                    <button onClick={() => open("Return item", undefined, l)}>
                      Return item
                    </button>
                  )}
                </div>
                {l.status === "OVERDUE" && (
                  <ReminderControl
                    kind="OVERDUE_BORROWING"
                    entityId={l.id}
                    status={data.reminders}
                  />
                )}
                <p>
                  Borrowed {l.quantity} on {l.borrowed_on} · {l.condition}
                </p>
                {l.returns.map((r, i) => (
                  <p key={i}>
                    {new Date(r.created_at).toLocaleString("en-KE", {
                      timeZone: "Africa/Nairobi",
                    })}{" "}
                    · {r.quantity} {r.condition.toLowerCase()}
                  </p>
                ))}
              </div>
            ))
          )}
        </div>
      </div>
      {dialog && (
        <div className="shade">
          <form role="dialog" onSubmit={save}>
            <h3>{dialog.mode}</h3>
            <fieldset disabled={busy}>
              {dialog.loan ? (
                <>
                  <strong>
                    {dialog.loan.customer} · {dialog.loan.item}
                  </strong>
                  <p>{dialog.loan.outstanding} outstanding</p>
                  <label>
                    Return condition
                    <select name="condition">
                      <option value="GOOD">Good</option>
                      <option value="DAMAGED">Damaged</option>
                      <option value="MISSING">Missing</option>
                    </select>
                  </label>
                  <p>
                    Only good items go back into stock. No charge is created.
                  </p>
                </>
              ) : dialog.mode === "Borrow item" ? (
                <>
                  {!contacts.length && (
                    <Link to="/customers">Register a customer first →</Link>
                  )}
                  {!items.length && <p>Register an item first.</p>}
                  <label>
                    Customer
                    <select name="customer_id" defaultValue={cid} required>
                      <option value="">Select customer</option>
                      {contacts
                        .filter((c) => !cid || c.id === cid)
                        .map((c) => (
                          <option key={c.id} value={c.id}>
                            {c.name} {c.phone}
                          </option>
                        ))}
                    </select>
                  </label>
                  <label>
                    Reusable item
                    <select required name="item_id">
                      <option value="">Select item</option>
                      {items.map((i) => (
                        <option key={i.id} value={i.id} disabled={!i.available}>
                          {i.name} · {i.available} available
                        </option>
                      ))}
                    </select>
                  </label>
                  <label>
                    Borrowed on
                    <input
                      type="date"
                      required
                      name="borrowed_on"
                      defaultValue={today()}
                      max={today()}
                    />
                  </label>
                  <label>
                    Expected return
                    <input type="date" name="due_date" required />
                  </label>
                  <label>
                    Initial condition
                    <input name="condition" defaultValue="Good" required />
                  </label>
                </>
              ) : (
                <>
                  <label>
                    Item name
                    <input
                      name="name"
                      required
                      defaultValue={dialog.item?.name}
                    />
                  </label>
                  <label>
                    Total quantity
                    <input
                      type="number"
                      name="total"
                      required
                      min="1"
                      defaultValue={dialog.item?.total}
                    />
                  </label>
                </>
              )}
              {(dialog.loan || dialog.mode === "Borrow item") && (
                <label>
                  Quantity
                  <input
                    name="quantity"
                    type="number"
                    min="1"
                    required
                    max={dialog.loan?.outstanding}
                  />
                </label>
              )}
              {error && (
                <p role="alert" className="text-red-700">
                  {error}
                </p>
              )}
              <button className="green">Save</button>
              <button
                type="button"
                className="mt-3"
                onClick={() => {
                  show(undefined);
                  fail("");
                }}
              >
                Cancel
              </button>
            </fieldset>
          </form>
        </div>
      )}
    </div>
  );
}
