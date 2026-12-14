import { useState, useEffect } from "react";
import { useNavigate } from "react-router-dom";
import { Store } from "lucide-react";
import { post, loadAccount, type Account } from "./api";
export function Dashboard() {
  const navigate = useNavigate();
  const [account, setAccount] = useState<Account>(),
    [error, setError] = useState(""),
    [busy, setBusy] = useState(false),
    [retry, setRetry] = useState(0);
  useEffect(() => {
    let active = true;
    setError("");
    loadAccount()
      .then((data) => {
        if (!active) return;
        if (!data) navigate("/login", { replace: true });
        else setAccount(data);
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
    <>
      {error && (
        <p role="alert" className="text-red-700">
          {error}
        </p>
      )}
      {account ? (
        <>
          <Store size={36} />
          <h2>Welcome, {account.user}</h2>
          <p>
            {account.current.name} · {account.role}
          </p>
          <p>
            {account.current.category} · {account.current.location}
          </p>
          {account.role !== "Storekeeper" && (
            <>
              <button
                className="primary"
                onClick={() => navigate("/transaction")}
              >
                Add transaction
              </button>
              <button
                className="primary"
                onClick={() => navigate("/borrowings")}
              >
                Borrowed items
              </button>
              <div className="flex gap-3 justify-between mt-5 text-emerald-800 font-semibold">
                <button onClick={() => navigate("/customers")}>
                  Customers
                </button>
                <button onClick={() => navigate("/debts")}>Debts</button>
                <button onClick={() => navigate("/sales")}>
                  Sales history
                </button>
              </div>
            </>
          )}
          <button className="primary" onClick={() => navigate("/inventory")}>
            Open inventory
          </button>
          <button className="primary" disabled={busy} onClick={logout}>
            Sign out
          </button>
        </>
      ) : error ? (
        <button className="primary" onClick={() => setRetry(retry + 1)}>
          Retry
        </button>
      ) : (
        "Loading…"
      )}
    </>
  );
}
