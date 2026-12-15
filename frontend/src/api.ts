import { rememberOwner } from "./offlineQueue";

const api = "/api/v1/";
export const post = (path: string, data = {}) =>
  fetch(api + "auth/" + path, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(data),
  });
export type Account = {
  user: string;
  role: string;
  current: { name: string; location: string; category: string };
};

let accountRequest: Promise<Account | null> | undefined;

export function loadAccount(): Promise<Account | null> {
  // Dashboard and OfflineBar mount together; share one request so a transient
  // failure is observed once and no duplicate account call is made.
  if (accountRequest) return accountRequest;
  const request = (async () => {
    const get = () => fetch(api + "businesses", { cache: "no-store" });
    let res = await get();
    if (res.status === 401) {
      const refresh = await post("refresh");
      res = refresh.ok ? await get() : refresh;
    }
    if (res.status === 401) return null;
    if (!res.ok) throw new Error("Account unavailable");
    const account = await res.json();
    rememberOwner(account.user);
    return account;
  })();
  accountRequest = request;
  const clear = () => {
    if (accountRequest === request) accountRequest = undefined;
  };
  request.then(clear, clear);
  return request;
}

export async function apiRequest(
  path: string,
  options?: RequestInit,
): Promise<{ status: number; ok: boolean; data: any }> {
  const send = () => fetch(api + path, { cache: "no-store", ...options });
  let res = await send();
  if (res.status === 401) {
    const refresh = await post("refresh");
    res = refresh.ok ? await send() : refresh;
  }
  const data = await res.json().catch(() => null);
  return { status: res.status, ok: res.ok, data };
}

export function formatKsh(value: string): string {
  const neg = value.startsWith("-");
  const clean = neg ? value.slice(1) : value;
  const [wholeRaw = "0", fracRaw = "00"] = clean.split(".");
  const whole = wholeRaw.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  const frac = (fracRaw + "00").slice(0, 2);
  return `${neg ? "-" : ""}KSh ${whole}.${frac}`;
}
