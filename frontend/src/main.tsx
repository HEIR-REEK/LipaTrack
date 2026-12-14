import { useState, useEffect, type FormEvent } from "react";
import { createRoot } from "react-dom/client";
import {
  BrowserRouter,
  Link,
  useNavigate,
  useLocation,
} from "react-router-dom";
import {
  ChartNoAxesColumnIncreasing,
  ArrowRight,
  Eye,
  EyeOff,
  Mail,
  LockKeyhole,
  ShieldCheck,
  Store,
} from "lucide-react";
import "./style.css";
const api = "/api/v1/";
const post = (path: string, data = {}) =>
  fetch(api + "auth/" + path, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(data),
  });
type Account = {
  user: string;
  role: string;
  current: { name: string; location: string; category: string };
};
function App() {
  const navigate = useNavigate(),
    page = useLocation().pathname.slice(1),
    register = page === "register";
  const [show, toggle] = useState(false),
    [error, setError] = useState(""),
    [busy, setBusy] = useState(false),
    [account, setAccount] = useState<Account>();
  useEffect(() => {
    setError("");
    toggle(false);
    if (page === "dashboard" || !page) {
      (async () => {
        let res = await fetch(api + "businesses");
        if (res.status === 401 && (await post("refresh")).ok)
          res = await fetch(api + "businesses");
        if (!res.ok) return navigate("/login", { replace: true });
        setAccount(await res.json());
        navigate("/dashboard", { replace: true });
      })().catch(() => setError("Unable to reach server"));
    }
  }, [page]);
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setBusy(true);
    setError("");
    const { email, password, owner, ...business } = Object.fromEntries(
      new FormData(e.currentTarget),
    );
    try {
      const res = await post(
        register ? "register" : "login",
        register ? { email, password, owner, business } : { email, password },
      );
      if (res.ok) navigate("/dashboard");
      else {
        const { detail } = await res.json();
        setError(
          typeof detail === "string"
            ? detail
            : "Check your details and try again.",
        );
      }
    } catch {
      setError("Unable to reach server");
    } finally {
      setBusy(false);
    }
  }
  return (
    <main>
      <aside>
        <div className="brand">
          <ChartNoAxesColumnIncreasing size={40} strokeWidth={3} />
          Lipa<span>Track</span>
        </div>
        <section>
          <h1>
            Every transaction
            <br />
            <span>accounted for.</span>
          </h1>
          <p>
            Manage sales, inventory and customer debts
            <br className="hidden lg:block" /> in one simple place.
          </p>
        </section>
        <img src="/shop.png" alt="" />
      </aside>
      <article>
        <div className="w-full max-w-[410px]">
          {page === "dashboard" && account ? (
            <>
              <Store size={36} />
              <h2>Welcome, {account.user}</h2>
              <p>
                {account.current.name} · {account.role}
              </p>
              <p>
                {account.current.category} · {account.current.location}
              </p>
              <button
                className="primary"
                onClick={async () => {
                  await post("logout");
                  setAccount(undefined);
                  navigate("/login");
                }}
              >
                Sign out
              </button>
            </>
          ) : page === "dashboard" ? (
            error || "Loading…"
          ) : (
            <>
              <h2>{register ? "Create your account" : "Welcome back"}</h2>
              <p>
                {register
                  ? "Register your business on LipaTrack."
                  : "Sign in to your LipaTrack account."}
              </p>
              <form key={page} onSubmit={submit}>
                {register && (
                  <div className="grid grid-cols-2 gap-x-4">
                    {Object.entries({
                      owner: "Full name",
                      name: "Business name",
                      category: "Category",
                      location: "Location",
                      contact: "Business phone",
                    }).map(([key, label]) => (
                      <label
                        key={key}
                        className={key === "contact" ? "col-span-2" : ""}
                      >
                        {label}
                        <input required name={key} maxLength={160} />
                      </label>
                    ))}
                  </div>
                )}
                <label>
                  Email address
                  <div>
                    <Mail />
                    <input
                      type="email"
                      name="email"
                      required
                      placeholder="you@example.com"
                      autoComplete="email"
                    />
                  </div>
                </label>
                <label>
                  Password
                  <div>
                    <LockKeyhole />
                    <input
                      name="password"
                      required
                      minLength={8}
                      maxLength={128}
                      type={show ? "text" : "password"}
                      placeholder={
                        register
                          ? "At least 8 characters"
                          : "Enter your password"
                      }
                      autoComplete={
                        register ? "new-password" : "current-password"
                      }
                    />
                    <button
                      type="button"
                      aria-label="Toggle password visibility"
                      onClick={() => toggle(!show)}
                    >
                      {show ? <EyeOff /> : <Eye />}
                    </button>
                  </div>
                </label>
                {error && (
                  <div role="alert" className="text-red-700 mt-3">
                    {error}
                  </div>
                )}
                <button disabled={busy} className="primary">
                  {busy
                    ? "Please wait…"
                    : register
                      ? "Create account"
                      : "Sign in"}{" "}
                  <ArrowRight size={19} />
                </button>
              </form>
              <footer>
                {register
                  ? "Already have an account?"
                  : "Don’t have an account?"}{" "}
                <Link to={register ? "/login" : "/register"}>
                  {register ? "Sign in" : "Create account"}
                </Link>
              </footer>
              <small>
                <ShieldCheck size={17} /> Secure access to your business data
              </small>
            </>
          )}
        </div>
      </article>
    </main>
  );
}
createRoot(document.getElementById("root")!).render(
  <BrowserRouter>
    <App />
  </BrowserRouter>,
);
