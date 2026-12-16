import { useEffect, useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router-dom";
import { ArrowLeft, Package, Plus, Ruler, Search, Pencil, X } from "lucide-react";
import { post } from "./api";
import "./inventory.css";

type Product = {
  id: string;
  name: string;
  category: string;
  description: string;
  code: string | null;
  price: string;
  unit: string;
};
type Unit = { name: string; base: string; factor: string; decimals: boolean };
type Stock = { products: Product[]; units: Unit[]; business: string; role: string };
type Mode = "Add product" | "Edit product" | "Add measurement";

export function Inventory() {
  const [stock, setStock] = useState<Stock>();
  const [query, setQuery] = useState("");
  const [error, setError] = useState("");
  const [mode, setMode] = useState<Mode>();
  const [item, setItem] = useState<Product>();
  const [selectedUnit, setSelectedUnit] = useState("");
  const [busy, setBusy] = useState(false);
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
    if (!res.ok) throw Error((await res.json().catch(() => null))?.detail || "Request failed. Check your connection.");
    return res.json();
  }

  async function load() {
    setError("");
    try {
      setStock(await request("inventory"));
    } catch (reason) {
      setError(String(reason));
    }
  }

  useEffect(() => { void load(); }, []);

  function open(next?: Mode, product?: Product) {
    setError("");
    setItem(product);
    setMode(next);
    setSelectedUnit(product?.unit || stock?.units[0]?.name || "");
  }

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    setBusy(true);
    setError("");
    const form = event.currentTarget;
    const data = Object.fromEntries(new FormData(form));
    const editing = mode === "Edit product";
    const measurement = mode === "Add measurement";
    try {
      if (measurement) {
        await request("units", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ ...data, decimals: !!data.decimals }),
        });
      } else {
        await request(editing ? "products/" + item!.id : "products", {
          method: editing ? "PUT" : "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...data,
            ...(editing ? {} : { unit: selectedUnit, quantity: "0", threshold: "0" }),
          }),
        });
      }
      open();
      await load();
    } catch (reason) {
      setError(String(reason));
    } finally {
      setBusy(false);
    }
  }

  if (!stock) return <div className="p-8">{error ? <button onClick={() => void load()}>{error} — Retry</button> : "Loading products…"}</div>;
  const canWrite = stock.role !== "Cashier";
  const shown = stock.products.filter((product) =>
    [product.name, product.category, product.code || ""].join(" ").toLowerCase().includes(query.trim().toLowerCase()),
  );
  const selected = stock.units.find((unit) => unit.name === selectedUnit);
  const unitOptions = (units: Unit[]) => units.map((unit) => <option key={unit.name} value={unit.name}>{unit.name}</option>);

  return (
    <div className="inv">
      <div className="wrap">
        <nav><Link to="/dashboard"><ArrowLeft size={18}/> Dashboard</Link><strong>{stock.business}</strong></nav>
        <header>
          <div><h2>Products</h2><p>Set a selling price for each measurement you offer.</p></div>
          {canWrite && <div className="actions">
            <button onClick={() => open("Add measurement")}><Ruler size={17}/> Add measurement</button>
            <button className="green" onClick={() => open("Add product")}><Plus size={18}/> Add product</button>
          </div>}
        </header>
        <div className="sheet">
          <div className="tools">
            <div className="product-count">{stock.products.length} products</div>
            <div className="search"><Search size={18}/><input aria-label="Search products" placeholder="Search products or codes" value={query} onChange={(event) => setQuery(event.target.value)}/></div>
          </div>
          {error && !mode && <button role="alert" onClick={() => void load()}>{error} — Retry</button>}
          {!shown.length && <div className="p-14 text-center"><Package className="mx-auto mb-4 text-emerald-700" size={44}/><strong>{stock.products.length ? "No matching products" : "No products yet"}</strong>{canWrite && !stock.products.length && <p>Add a product with its selling price and measurement.</p>}</div>}
          {shown.map((product) => <div key={product.id} className="row product-row">
            <div><strong>{product.name}</strong><div className="muted">{product.category}{product.code && " · " + product.code}</div></div>
            <div className="product-price"><strong>KSh {product.price}</strong><span>per {product.unit}</span></div>
            {canWrite && <div className="actions"><button aria-label={"Edit " + product.name} onClick={() => open("Edit product", product)}><Pencil size={16}/> Edit</button></div>}
          </div>)}
        </div>
      </div>

      {mode && <div className="shade">
        <form role="dialog" aria-label={mode} onSubmit={save}>
          <header><strong>{mode}{item && " · " + item.name}</strong><button type="button" disabled={busy} aria-label="Close" onClick={() => open()}><X/></button></header>
          {mode === "Add measurement" ? <>
            <p>Define how a package is measured. For example, a 2 kg packet is one packet containing 2 kg.</p>
            <label>Measurement name<input name="name" required placeholder="e.g. 2 kg packet"/></label>
            <label>Measured in<select name="base" required defaultValue={stock.units.find((unit) => unit.base === unit.name)?.name}>{unitOptions(stock.units.filter((unit) => unit.base === unit.name))}</select></label>
            <label>Amount in this measurement<input name="factor" type="number" min="0.000001" step="0.000001" required placeholder="2"/></label>
            <label className="check"><input type="checkbox" name="decimals"/> Allow fractional package quantities</label>
          </> : <>
            <label>Product name<input name="name" required defaultValue={item?.name}/></label>
            <label>Category<input name="category" required defaultValue={item?.category}/></label>
            <label>Code (optional)<input name="code" defaultValue={item?.code || ""}/></label>
            <label>Description (optional)<input name="description" defaultValue={item?.description || ""}/></label>
            <label>Selling price (KSh)<input name="price" type="number" min="0.01" step="0.01" required defaultValue={item?.price}/></label>
            {mode === "Add product" ? <label>Price applies to<select required value={selectedUnit} onChange={(event) => setSelectedUnit(event.target.value)}>{unitOptions(stock.units)}</select></label> : <label>Price applies to<input value={item?.unit || ""} disabled readOnly/></label>}
            {selected && <p className="measurement-note">Price is for 1 {selected.name}{selected.factor !== "1" ? " (" + selected.factor + " " + selected.base + ")" : ""}. Choose “Add measurement” for products sold in set weights such as 2 kg.</p>}
          </>}
          {error && <p role="alert" className="text-red-700">{error}</p>}
          <button className="green" disabled={busy}>{busy ? "Saving…" : mode === "Add measurement" ? "Save measurement" : "Save product"}</button>
        </form>
      </div>}
    </div>
  );
}
