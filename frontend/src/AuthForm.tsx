import { useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router-dom";
import {
  Mail,
  LockKeyhole,
  Eye,
  EyeOff,
  ArrowRight,
  ShieldCheck,
} from "lucide-react";
import { post } from "./api";
export function AuthForm({ page }: { page: string }) {
  const navigate = useNavigate(),
    register = page === "register";
  const [show, toggle] = useState(false),
    [error, setError] = useState(""),
    [busy, setBusy] = useState(false);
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
      if (res.ok) navigate("/dashboard", { replace: true });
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
                register ? "At least 8 characters" : "Enter your password"
              }
              autoComplete={register ? "new-password" : "current-password"}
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
          {busy ? "Please wait…" : register ? "Create account" : "Sign in"}{" "}
          <ArrowRight size={19} />
        </button>
      </form>
      <footer>
        {register ? "Already have an account?" : "Don’t have an account?"}{" "}
        <Link to={register ? "/login" : "/register"}>
          {register ? "Sign in" : "Create account"}
        </Link>
      </footer>
      <small>
        <ShieldCheck size={17} /> Secure access to your business data
      </small>
    </>
  );
}
