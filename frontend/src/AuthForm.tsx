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

function messageFrom(detail: unknown): string {
  return typeof detail === "string"
    ? detail
    : "Check your details and try again.";
}

export function AuthForm({ page }: { page: string }) {
  const navigate = useNavigate();
  const register = page === "register";
  const forgot = page === "forgot-password";
  const reset = page === "reset-password";
  const token = reset
    ? new URLSearchParams(window.location.search).get("token") || ""
    : "";
  const [show, toggle] = useState(false),
    [error, setError] = useState(""),
    [done, setDone] = useState(""),
    [busy, setBusy] = useState(false);

  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (busy) return;
    const values = Object.fromEntries(new FormData(e.currentTarget));
    setBusy(true);
    setError("");
    setDone("");
    try {
      if (forgot) {
        const res = await post("forgot-password", { email: values.email });
        if (res.ok) {
          setDone(
            "If that email is registered, a reset link is on its way. Check your inbox.",
          );
        } else {
          const { detail } = await res.json();
          setError(messageFrom(detail));
        }
        return;
      }
      if (reset) {
        if (!token) {
          setError("This reset link is missing its token. Request a new link.");
          return;
        }
        if (values.password !== values.confirm) {
          setError("The two passwords do not match.");
          return;
        }
        const res = await post("reset-password", {
          token,
          password: values.password,
        });
        if (res.ok) {
          setDone("Password updated. You can now sign in with the new password.");
        } else {
          const { detail } = await res.json();
          setError(messageFrom(detail));
        }
        return;
      }
      const { email, password, owner, ...business } = values;
      const res = await post(
        register ? "register" : "login",
        register ? { email, password, owner, business } : { email, password },
      );
      if (res.ok) navigate("/dashboard", { replace: true });
      else {
        const { detail } = await res.json();
        setError(messageFrom(detail));
      }
    } catch {
      setError("Unable to reach server");
    } finally {
      setBusy(false);
    }
  }

  const heading = forgot
    ? "Forgot your password?"
    : reset
      ? "Choose a new password"
      : register
        ? "Create your account"
        : "Welcome back";
  const description = forgot
    ? "Enter the email address on your account and we’ll send a reset link."
    : reset
      ? "Pick a new password of at least 8 characters. All other devices will be signed out."
      : register
        ? "Register your business on LipaTrack."
        : "Sign in to your LipaTrack account.";

  return (
    <>
      <h2>{heading}</h2>
      <p>{description}</p>

      {done ? (
        <div role="status" className="mt-4">
          <p className="text-emerald-800">{done}</p>
          {reset && (
            <Link className="inline-block mt-3" to="/login">
              Sign in with the new password →
            </Link>
          )}
          {forgot && (
            <Link className="inline-block mt-3" to="/login">
              Back to sign in →
            </Link>
          )}
        </div>
      ) : (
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

          {reset && !token && (
            <p role="alert" className="text-red-700 mt-3">
              This reset link is missing its token.{" "}
              <Link to="/forgot-password">Request a new link</Link>.
            </p>
          )}

          {!reset && (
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
          )}

          {!forgot && (
            <label>
              {reset ? "New password" : "Password"}
              <div>
                <LockKeyhole />
                <input
                  name="password"
                  required
                  minLength={8}
                  maxLength={128}
                  type={show ? "text" : "password"}
                  placeholder={
                    register || reset
                      ? "At least 8 characters"
                      : "Enter your password"
                  }
                  autoComplete={
                    register || reset ? "new-password" : "current-password"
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
          )}

          {reset && (
            <label>
              Confirm new password
              <div>
                <LockKeyhole />
                <input
                  name="confirm"
                  required
                  minLength={8}
                  maxLength={128}
                  type={show ? "text" : "password"}
                  placeholder="Repeat the new password"
                  autoComplete="new-password"
                />
              </div>
            </label>
          )}

          {error && (
            <div role="alert" className="text-red-700 mt-3">
              {error}
            </div>
          )}

          <button disabled={busy} className="primary">
            {busy
              ? "Please wait…"
              : forgot
                ? "Send reset link"
                : reset
                  ? "Save new password"
                  : register
                    ? "Create account"
                    : "Sign in"}{" "}
            <ArrowRight size={19} />
          </button>

          {!register && !forgot && !reset && (
            <p className="mt-3 text-sm">
              <Link to="/forgot-password">Forgot password?</Link>
            </p>
          )}
        </form>
      )}

      <footer>
        {forgot || reset ? (
          <>
            Remembered your password? <Link to="/login">Sign in</Link>
          </>
        ) : (
          <>
            {register ? "Already have an account?" : "Don’t have an account?"}{" "}
            <Link to={register ? "/login" : "/register"}>
              {register ? "Sign in" : "Create account"}
            </Link>
          </>
        )}
      </footer>
      <small>
        <ShieldCheck size={17} /> Secure access to your business data
      </small>
    </>
  );
}
