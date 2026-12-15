import { useEffect, useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router-dom";
import { ArrowLeft, Plus, Trash2, ReceiptText } from "lucide-react";
import Decimal from "decimal.js";
import { post } from "./api";
import { currentOwner, enqueueOffline } from "./offlineQueue";
import "./inventory.css";
import "./sales.css";
const D = Decimal.clone({ precision: 60 });
type Product = {
  id: string;
  name: string;
  price: string;
  quantity: string;
  unit: string;
  code: string | null;
};
type Unit = { name: string; base: string; factor: string; decimals: boolean };
type Stock = {
  products: Product[];
  units: Unit[];
  role: string;
  business: string;
};
type Customer = {
  id: string;
  name: string;
  phone: string;
  location: string;
  notes: string;
};
type Sale = {
  id: string;
  customer_id: string;
  customer_name: string;
  total: string;
  discount: string;
  created_at: string;
  sale_type: string;
};
type Receipt = Sale & {
  items: {
    name: string;
    quantity: string;
    unit: string;
    unit_price: string;
    line_total: string;
  }[];
};
type Line = { product_id: string; quantity: string; unit: string };
const money = (s: string | Decimal) =>
  "KSh " + new D(s).toFixed(2).replace(/\B(?=(\d{3})+\.)/g, ",");
const date = (s: string) =>
  new Date(s).toLocaleString("en-KE", { timeZone: "Africa/Nairobi" });
const blank = { id: "", name: "", phone: "", location: "", notes: "" };
export function Sales({ page }: { page: string }) {
  const navigate = useNavigate(),
    [stock, setStock] = useState<Stock>(),
    [customers, setCustomers] = useState<Customer[]>([]),
    [sales, setSales] = useState<Sale[]>([]),
    [receipt, show] = useState<Receipt>(),
    [error, fail] = useState(""),
    [queued, setQueued] = useState(""),
    [busy, setBusy] = useState(false),
    [contact, edit] = useState<Customer>(),
    [cid, choose] = useState(""),
    [credit, setCredit] = useState(false),
    [review, setReview] = useState(false),
    [discount, setDiscount] = useState("0"),
    [cart, setCart] = useState<Line[]>([]),
    [key, setKey] = useState("");
  async function api(
    path: string,
    body?: unknown,
    method = "POST",
    token?: string,
  ) {
    const send = () =>
      fetch(
        "/api/v1/" + path,
        body
          ? {
              method,
              headers: {
                "Content-Type": "application/json",
                ...(token ? { "Idempotency-Key": token } : {}),
              },
              body: JSON.stringify(body),
            }
          : {},
      );
    let res = await send();
    if (res.status === 401) {
      const r = await post("refresh");
      res = r.ok ? await send() : r;
    }
    if (res.status === 401) {
      navigate("/login");
      throw Error("Sign in required");
    }
    if (!res.ok)
      throw Error(
        (await res.json().catch(() => null))?.detail ||
          "Could not complete request. Please retry.",
      );
    return res.json();
  }
  async function run(action: () => Promise<void>) {
    if (busy) return;
    fail("");
    setBusy(true);
    try {
      await action();
    } catch (e) {
      fail(e instanceof Error ? e.message : "Please retry");
    } finally {
      setBusy(false);
    }
  }
  async function load() {
    const list = await api("customers");
    if (page !== "transaction") setSales(await api("sales"));
    setStock(await api("inventory"));
    setCustomers(list);
  }
  useEffect(() => {
    void run(load);
    const refresh = () => void run(load);
    window.addEventListener("lipatrack-synced", refresh);
    return () => window.removeEventListener("lipatrack-synced", refresh);
  }, []);
  function saveCustomer(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const data = Object.fromEntries(new FormData(e.currentTarget));
    void run(async () => {
      const updated = await api(
        contact?.id ? "customers/" + contact.id : "customers",
        data,
        contact?.id ? "PUT" : "POST",
      );
      setCustomers((prev) => [
        updated,
        ...prev.filter((c) => c.id !== updated.id),
      ]);
      choose(updated.id);
      edit(undefined);
    });
  }
  if (!stock)
    return (
      <div className="p-8">
        <Link to="/dashboard">Dashboard</Link>
        <p>{error || "Loading…"}</p>
        {error && <button onClick={() => run(load)}>Retry</button>}
      </div>
    );
  const product = (id: string) => stock.products.find((p) => p.id === id)!,
    unit = (name: string) => stock.units.find((u) => u.name === name)!;
  const amount = (line: Line) => {
    const p = product(line.product_id);
    return new D(line.quantity || 0)
      .times(unit(line.unit).factor)
      .div(unit(p.unit).factor)
      .times(p.price)
      .toDecimalPlaces(2);
  };
  const total = cart
    .reduce((acc, l) => acc.plus(amount(l)), new D(0))
    .minus(discount || 0);
  function change(index: number, data: Partial<Line>) {
    setCart(cart.map((l, i) => (index === i ? { ...l, ...data } : l)));
  }
  function confirm() {
    void run(async () => {
      const body = {
        sale_type: credit ? "CREDIT" : "CASH",
        customer_id: cid || null,
        discount: discount || "0",
        items: cart.map((l) => ({
          ...l,
          expected_price: product(l.product_id).price,
        })),
      };
      try {
        const result = await api("sales", body, "POST", key);
        show(result);
        setQueued("");
      } catch (e) {
        if (!(e instanceof TypeError)) throw e;
        try {
          await enqueueOffline({
            path: "sales",
            label: `${credit ? "Credit" : "Cash"} sale · ${money(total)}`,
            body,
            idempotencyKey: key,
            owner: currentOwner(),
          });
        } catch {
          fail("Could not save this sale on the device. Keep the page open and retry.");
          return;
        }
        fail("");
        setQueued(
          "Offline — sale saved on this device and will sync when the connection returns.",
        );
      }
      setCart([]);
      setReview(false);
    });
  }
  const customer = customers.find((c) => c.id === cid);
  const history = (list: Sale[]) =>
    list.length ? (
      list.map((s) => (
        <div className="row" key={s.id}>
          <strong>{s.customer_name}</strong>
          <div>
            {date(s.created_at)} · {s.sale_type}
          </div>
          <b>{money(s.total)}</b>
          <button
            disabled={busy}
            onClick={() => run(async () => show(await api("sales/" + s.id)))}
          >
            <ReceiptText size={16} />
            Receipt
          </button>
        </div>
      ))
    ) : (
      <p>No sales yet.</p>
    );
  return (
    <div className="inv pos">
      <div className="wrap">
        <nav>
          <Link to="/dashboard">
            <ArrowLeft size={18} /> Dashboard
          </Link>
          <Link to="/customers">Customers</Link>
          <Link to="/debts">Debts</Link>
          <Link to="/sales">Sales history</Link>
          <Link to="/transaction">Add transaction</Link>
        </nav>
        <header>
          <h2>
            {receipt
              ? "Receipt"
              : page === "customers"
                ? "Customers"
                : page === "sales"
                  ? "Sales history"
                  : review
                    ? "Review sale"
                    : "Add transaction"}
          </h2>
          <strong>{stock.business}</strong>
        </header>
        <div className="sheet">
          {contact ? (
            <form onSubmit={saveCustomer}>
              <strong>{contact.id ? "Edit customer" : "Add customer"}</strong>
              {(["name", "phone", "location", "notes"] as const).map((k) => (
                <label key={k} className="capitalize">
                  {k}
                  <input
                    name={k}
                    required={k === "name"}
                    defaultValue={contact[k]}
                  />
                </label>
              ))}
              <div className="actions">
                <button className="green" disabled={busy}>
                  Save customer
                </button>
                <button type="button" onClick={() => edit(undefined)}>
                  Cancel
                </button>
              </div>
            </form>
          ) : receipt ? (
            <>
              <strong>
                {receipt.customer_name} ·{" "}
                {receipt.sale_type === "CREDIT" ? "Credit sale" : "Cash · Paid"}
              </strong>
              <p>
                {date(receipt.created_at)} · #{receipt.id}
              </p>
              {receipt.items.map((l, i) => (
                <div className="row" key={i}>
                  <strong>{l.name}</strong>
                  <div>
                    {new D(l.quantity).toString()} {l.unit} ×{" "}
                    {money(l.unit_price)}
                  </div>
                  <b>{money(l.line_total)}</b>
                </div>
              ))}
              {new D(receipt.discount).gt(0) && (
                <p>Discount: {money(receipt.discount)}</p>
              )}
              <h3>Total {money(receipt.total)}</h3>
              <div className="actions">
                <button onClick={() => window.print()}>Print receipt</button>
                <button
                  className="green"
                  onClick={() => {
                    if (page === "transaction") window.location.reload();
                    else show(undefined);
                  }}
                >
                  {page === "transaction" ? "New sale" : "Back"}
                </button>
              </div>
            </>
          ) : page === "sales" ? (
            history(sales)
          ) : page === "customers" ? (
            <>
              <button className="green" onClick={() => edit(blank)}>
                <Plus size={16} />
                Add customer
              </button>
              {customers.map((c) => (
                <div key={c.id}>
                  <div className="row">
                    <b>{c.name}</b>
                    <Link to={"/customers/" + c.id}>Profile</Link>
                    <div>
                      {c.phone} {c.location}
                    </div>
                    <button onClick={() => choose(cid === c.id ? "" : c.id)}>
                      View sales
                    </button>
                    <button onClick={() => edit(c)}>Edit</button>
                  </div>
                  {cid === c.id && (
                    <div className="bg-slate-50 p-4">
                      {c.notes}
                      {history(sales.filter((s) => s.customer_id === c.id))}
                    </div>
                  )}
                </div>
              ))}
            </>
          ) : (
            <form
              onSubmit={(e) => {
                e.preventDefault();
                if (review) return;
                setKey(crypto.randomUUID());
                setReview(true);
                setQueued("");
                fail("");
              }}
            >
              <fieldset disabled={busy}>
                {review ? (
                  <strong>
                    {credit ? "Credit sale" : "Cash sale"} ·{" "}
                    {customer?.name || "Walk-in"}
                  </strong>
                ) : (
                  <>
                    <div className="actions">
                      <button
                        type="button"
                        aria-pressed={!credit}
                        onClick={() => setCredit(false)}
                      >
                        Cash sale
                      </button>
                      <button
                        type="button"
                        aria-pressed={credit}
                        onClick={() => setCredit(true)}
                      >
                        Credit sale
                      </button>
                    </div>
                    <label>
                      Customer
                      <select
                        value={cid}
                        required={credit}
                        onChange={(e) => choose(e.target.value)}
                      >
                        <option value="">
                          {credit ? "Select customer" : "Walk-in"}
                        </option>
                        {customers.map((c) => (
                          <option key={c.id} value={c.id}>
                            {c.name} {c.phone}
                          </option>
                        ))}
                      </select>
                    </label>
                    <button type="button" onClick={() => edit(blank)}>
                      + New customer
                    </button>
                    {stock.products.length ? (
                      <label>
                        Add product
                        <select
                          value=""
                          onChange={(e) => {
                            const p = product(e.target.value);
                            if (p)
                              setCart([
                                ...cart,
                                {
                                  product_id: p.id,
                                  quantity: "1",
                                  unit: p.unit,
                                },
                              ]);
                          }}
                        >
                          <option value="">Choose product</option>
                          {stock.products.map((p) => (
                            <option
                              key={p.id}
                              value={p.id}
                              disabled={!new D(p.quantity).gt(0)}
                            >
                              {p.name} {p.code} · {money(p.price)} / {p.unit} ·{" "}
                              {new D(p.quantity).toString()} available
                            </option>
                          ))}
                        </select>
                      </label>
                    ) : (
                      <Link to="/inventory">
                        Add stock in inventory first →
                      </Link>
                    )}
                  </>
                )}
                {cart.map((l, i) => {
                  const p = product(l.product_id);
                  return (
                    <div className="row" key={i}>
                      <strong>
                        {p.name} · {money(p.price)}/{p.unit}
                      </strong>
                      {review ? (
                        <div>
                          {l.quantity} {l.unit}
                        </div>
                      ) : (
                        <div className="actions">
                          <input
                            aria-label="Quantity"
                            type="number"
                            required
                            min={unit(l.unit).decimals ? "0.000001" : "1"}
                            step={unit(l.unit).decimals ? "0.000001" : "1"}
                            value={l.quantity}
                            onChange={(e) =>
                              change(i, { quantity: e.target.value })
                            }
                          />
                          <select
                            aria-label="Unit"
                            value={l.unit}
                            onChange={(e) =>
                              change(i, { unit: e.target.value })
                            }
                          >
                            {stock.units
                              .filter((u) => u.base === unit(p.unit).base)
                              .map((u) => (
                                <option key={u.name}>{u.name}</option>
                              ))}
                          </select>
                          <button
                            type="button"
                            aria-label="Remove"
                            onClick={() =>
                              setCart(cart.filter((_, j) => i !== j))
                            }
                          >
                            <Trash2 size={16} />
                          </button>
                        </div>
                      )}
                      <b>{money(amount(l))}</b>
                    </div>
                  );
                })}
                {review
                  ? new D(discount || 0).gt(0) && (
                      <p>Discount: {money(discount)}</p>
                    )
                  : stock.role !== "Cashier" && (
                      <label>
                        Discount (KSh)
                        <input
                          type="number"
                          min="0"
                          step="0.01"
                          value={discount}
                          onChange={(e) => setDiscount(e.target.value)}
                        />
                      </label>
                    )}
                <h3>Total {money(total)}</h3>
                {review ? (
                  <div className="actions">
                    <button
                      type="button"
                      onClick={() => {
                        setReview(false);
                        setQueued("");
                        fail("");
                      }}
                    >
                      Edit cart
                    </button>
                    <button type="button" className="green" onClick={confirm}>
                      Confirm sale
                    </button>
                  </div>
                ) : (
                  <button
                    disabled={!cart.length || total.lte(0)}
                    className="green"
                  >
                    Review sale
                  </button>
                )}
              </fieldset>
            </form>
          )}
          {queued && (
            <p role="status" className="text-amber-800">
              {queued}
            </p>
          )}
          {error && (
            <p role="alert" className="text-red-700">
              {error}
            </p>
          )}
        </div>
      </div>
    </div>
  );
}
