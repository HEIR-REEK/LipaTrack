import { useEffect, useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router-dom";
import {
  Package,
  Plus,
  TriangleAlert,
  Search,
  ArrowLeft,
  Ruler,
  X,
  Pencil,
} from "lucide-react";
import { post } from "./api";
import "./inventory.css";
type Product = {
  id: string;
  name: string;
  category: string;
  description: string;
  code: string | null;
  quantity: string;
  threshold: string;
  price: string;
  cost: string;
  unit: string;
  low: boolean;
};
type Unit = { name: string; base: string; decimals: boolean };
type Stock = {
  products: Product[];
  units: Unit[];
  business: string;
  role: string;
};
type Mode =
  "Add product" | "Edit product" | "Restock" | "Adjust stock" | "Custom unit";
const tidy = (s: string) => s.replace(/\.?0+$/, "") || "0";
export function Inventory() {
  const [stock, setStock] = useState<Stock>(),
    [query, search] = useState(""),
    [low, filter] = useState(false),
    [error, fail] = useState(""),
    [mode, setMode] = useState<Mode>(),
    [item, select] = useState<Product>(),
    [busy, setBusy] = useState(false);
  const navigate = useNavigate();
  async function request(path: string, options?: RequestInit) {
    const send = () => fetch("/api/v1/" + path, options);
    let res = await send();
    if (res.status === 401) {
      const refresh = await post("refresh");
      res = refresh.ok ? await send() : refresh;
    }
    if (res.status === 401) {
      navigate("/login");
      throw Error("Sign in again");
    }
    if (!res.ok)
      throw Error(
        (await res.json().catch(() => null))?.detail ||
          "Request failed. Check your connection.",
      );
    return res.json();
  }
  async function load() {
    fail("");
    try {
      setStock(await request("inventory"));
    } catch (e) {
      fail(String(e));
    }
  }
  useEffect(() => {
    void load();
  }, []);
  function open(action?: Mode, p?: Product) {
    fail("");
    select(p);
    setMode(action);
  }
  async function save(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (busy) return;
    setBusy(true);
    fail("");
    const data = Object.fromEntries(new FormData(e.currentTarget));
    const edit = mode === "Edit product",
      custom = mode === "Custom unit",
      change = mode === "Restock" || mode === "Adjust stock";
    const path = edit
      ? "products/" + item!.id
      : custom
        ? "units"
        : change
          ? "inventory/" + (mode === "Restock" ? "receipts" : "adjustments")
          : "products";
    try {
      await request(path, {
        method: edit ? "PUT" : "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(
          change
            ? { ...data, product_id: item!.id }
            : custom
              ? { ...data, decimals: !!data.decimals }
              : data,
        ),
      });
      open();
      search("");
      filter(false);
      await load();
    } catch (err) {
      fail(String(err));
    } finally {
      setBusy(false);
    }
  }
  if (!stock)
    return (
      <div className="p-8">
        {error ? (
          <button onClick={load}>{error} — Retry</button>
        ) : (
          "Loading inventory…"
        )}
      </div>
    );
  const write = stock.role !== "Cashier",
    base = stock.units.find((u) => u.name === item?.unit)?.base;
  const shown = stock.products.filter(
    (p) =>
      (!low || p.low) &&
      [p.name, p.category, p.code]
        .join(" ")
        .toLowerCase()
        .includes(query.toLowerCase()),
  );
  const options = (units: Unit[]) =>
    units.map((u) => <option key={u.name}>{u.name}</option>);
  return (
    <div className="inv">
      <div className="wrap">
        <nav>
          <Link to="/dashboard">
            <ArrowLeft size={18} /> Dashboard
          </Link>
          <strong>{stock.business}</strong>
        </nav>
        <header>
          <h2>Inventory</h2>
          {write && (
            <div className="actions">
              <button onClick={() => open("Custom unit")}>
                <Ruler size={17} />
                Custom unit
              </button>
              <button className="green" onClick={() => open("Add product")}>
                <Plus size={18} />
                Add product
              </button>
            </div>
          )}
        </header>
        <div className="sheet">
          <div className="tools">
            <div className="actions">
              <button aria-pressed={!low} onClick={() => filter(false)}>
                All products ({stock.products.length})
              </button>
              <button aria-pressed={low} onClick={() => filter(true)}>
                <TriangleAlert size={16} />
                Low stock ({stock.products.filter((p) => p.low).length})
              </button>
            </div>
            <div className="search">
              <Search size={18} />
              <input
                aria-label="Search products"
                placeholder="Search products or codes"
                value={query}
                onChange={(e) => search(e.target.value)}
              />
            </div>
          </div>
          {error && !mode && (
            <button role="alert" onClick={load}>
              {error} — Retry
            </button>
          )}
          {!shown.length && (
            <div className="p-14 text-center">
              <Package className="mx-auto mb-4 text-emerald-700" size={44} />
              <strong>
                {stock.products.length
                  ? "No matching products"
                  : "No products yet"}
              </strong>
              {write && !stock.products.length && (
                <p>Add a product to start tracking stock.</p>
              )}
            </div>
          )}
          {shown.map((p) => (
            <div key={p.id} className="row">
              <div>
                <strong>{p.name}</strong>
                <div className="muted">
                  {p.category} {p.code && "· " + p.code}
                </div>
              </div>
              <div>
                KSh {p.price} / {p.unit}
              </div>
              <div>
                <strong>
                  {tidy(p.quantity)} {p.unit}
                </strong>
                {p.low && <div className="text-amber-700">Low stock</div>}
              </div>
              {write && (
                <div className="actions">
                  <button onClick={() => open("Restock", p)}>Restock</button>
                  <button onClick={() => open("Adjust stock", p)}>
                    Adjust
                  </button>
                  <button
                    aria-label={"Edit " + p.name}
                    onClick={() => open("Edit product", p)}
                  >
                    <Pencil size={16} />
                  </button>
                </div>
              )}
            </div>
          ))}
        </div>
      </div>
      {mode && (
        <div className="shade">
          <form role="dialog" aria-label={mode} onSubmit={save}>
            <header>
              <strong>
                {mode}
                {item && " · " + item.name}
              </strong>
              <button
                type="button"
                disabled={busy}
                aria-label="Close"
                onClick={() => open()}
              >
                <X />
              </button>
            </header>
            {mode === "Custom unit" ? (
              <>
                <label>
                  Unit name
                  <input name="name" required />
                </label>
                <label>
                  Base unit
                  <select name="base">
                    {options(stock.units.filter((u) => u.base === u.name))}
                  </select>
                </label>
                <label>
                  Base units per custom unit
                  <input
                    name="factor"
                    type="number"
                    min="0.000001"
                    step="0.000001"
                    required
                  />
                </label>
                <label>
                  <input type="checkbox" name="decimals" /> Allow fractional
                  quantities
                </label>
              </>
            ) : mode === "Restock" || mode === "Adjust stock" ? (
              <>
                <p>
                  Available: {tidy(item!.quantity)} {item!.unit}
                </p>
                <label>
                  {mode === "Restock"
                    ? "Quantity received"
                    : "Quantity change (+ or −)"}
                  <input
                    name="quantity"
                    required
                    type="number"
                    step="0.000001"
                    min={mode === "Restock" ? "0.000001" : undefined}
                  />
                </label>
                <label>
                  Unit
                  <select name="unit" defaultValue={item!.unit}>
                    {options(stock.units.filter((u) => u.base === base))}
                  </select>
                </label>
                <label>
                  Reason{mode === "Restock" ? " (optional)" : ""}
                  <input name="reason" required={mode === "Adjust stock"} />
                </label>
              </>
            ) : (
              <>
                <label>
                  Product name
                  <input name="name" required defaultValue={item?.name} />
                </label>
                <div className="pair">
                  <label>
                    Category
                    <input
                      name="category"
                      required
                      list="cats"
                      defaultValue={item?.category}
                    />
                  </label>
                  <datalist id="cats">
                    {Array.from(
                      new Set(stock.products.map((p) => p.category)),
                    ).map((c) => (
                      <option key={c}>{c}</option>
                    ))}
                  </datalist>
                  <label>
                    Code (optional)
                    <input name="code" defaultValue={item?.code || ""} />
                  </label>
                  <label>
                    Cost (KSh)
                    <input
                      name="cost"
                      type="number"
                      min="0"
                      step="0.01"
                      required
                      defaultValue={item?.cost}
                    />
                  </label>
                  <label>
                    Selling price (KSh)
                    <input
                      name="price"
                      type="number"
                      min="0.01"
                      step="0.01"
                      required
                      defaultValue={item?.price}
                    />
                  </label>
                  {!item && (
                    <>
                      <label>
                        Unit
                        <select name="unit" defaultValue="piece">
                          {options(stock.units)}
                        </select>
                      </label>
                      <label>
                        Opening stock
                        <input
                          name="quantity"
                          type="number"
                          min="0"
                          step="0.000001"
                          required
                          defaultValue="0"
                        />
                      </label>
                    </>
                  )}
                  <label>
                    Low stock at {item && `(${item.unit})`}
                    <input
                      name="threshold"
                      type="number"
                      min="0"
                      step="0.000001"
                      required
                      defaultValue={item ? tidy(item.threshold) : "0"}
                    />
                  </label>
                </div>
                <label>
                  Description (optional)
                  <input name="description" defaultValue={item?.description} />
                </label>
              </>
            )}
            {error && (
              <p role="alert" className="text-red-700">
                {error}
              </p>
            )}
            <button className="green" disabled={busy}>
              {busy ? "Saving…" : "Save"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
