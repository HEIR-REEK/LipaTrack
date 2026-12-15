import { useEffect, useState, type FormEvent } from "react";
import { useNavigate } from "react-router-dom";
import { ArrowLeft, KeyRound, ShieldCheck } from "lucide-react";
import { apiRequest, loadAccount, type Account as AccountInfo } from "./api";
import "./inventory.css";
import "./dashboard.css";

export function Account() {
  const navigate = useNavigate();
  const [account, setAccount] = useState<AccountInfo>();
  const [error, setError] = useState("");
  const [done, setDone] = useState("");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    loadAccount()
      .then((value) => {
        if (!value) navigate("/login", { replace: true });
        else setAccount(value);
      })
      .catch(() => setError("Could not load your account. Refresh to retry."));
  }, [navigate]);

  async function change(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (busy) return;
    const values = Object.fromEntries(new FormData(e.currentTarget));
    setBusy(true);
    setError("");
    setDone("");
    if (values.new_password !== values.confirm) {
      setError("The two new passwords do not match.");
      setBusy(false);
      return;
    }
    try {
      const res = await apiRequest("auth/change-password", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          current_password: values.current_password,
          new_password: values.new_password,
        }),
      });
      if (res.status === 401) {
        navigate("/login", { replace: true });
        return;
      }
      if (!res.ok) {
        setError(res.data?.detail || "Could not change the password.");
        return;
      }
      setDone("Password changed. Other devices have been signed out.");
      (e.target as HTMLFormElement).reset();
    } catch {
      setError("Network unavailable. Try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="inv dash">
      <div className="wrap">
        <nav>
          <button onClick={() => navigate("/dashboard")}>
            <ArrowLeft size={16} />
            Dashboard
          </button>
        </nav>
        <header>
          <div>
            <div className="flex items-center gap-2 text-emerald-800">
              <ShieldCheck size={24} />
              <h2>Account &amp; security</h2>
            </div>
            <p>
              {account
                ? `${account.current.name} · ${account.role}`
                : "Loading…"}
            </p>
          </div>
        </header>

        <div className="sheet p-6">
          <h3 className="flex items-center gap-2">
            <KeyRound size={18} />
            Change password
          </h3>
          <p>
            Use at least 8 characters. Changing it signs out every other
            device.
          </p>
          {done && (
            <p role="status" className="text-emerald-800">
              {done}
            </p>
          )}
          {error && (
            <p role="alert" className="text-red-700">
              {error}
            </p>
          )}
          <form onSubmit={change}>
            <fieldset disabled={busy}>
              <label>
                Current password
                <input
                  required
                  type="password"
                  name="current_password"
                  minLength={8}
                  maxLength={128}
                  autoComplete="current-password"
                />
              </label>
              <label>
                New password
                <input
                  required
                  type="password"
                  name="new_password"
                  minLength={8}
                  maxLength={128}
                  autoComplete="new-password"
                />
              </label>
              <label>
                Confirm new password
                <input
                  required
                  type="password"
                  name="confirm"
                  minLength={8}
                  maxLength={128}
                  autoComplete="new-password"
                />
              </label>
              <button className="green" disabled={busy}>
                {busy ? "Saving…" : "Change password"}
              </button>
            </fieldset>
          </form>
        </div>
      </div>
    </div>
  );
}
