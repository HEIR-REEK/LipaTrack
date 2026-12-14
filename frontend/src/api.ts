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

export async function loadAccount(): Promise<Account | null> {
  const get = () => fetch(api + "businesses", { cache: "no-store" });
  let res = await get();
  if (res.status === 401) {
    const refresh = await post("refresh");
    res = refresh.ok ? await get() : refresh;
  }
  if (res.status === 401) return null;
  if (!res.ok) throw new Error("Account unavailable");
  return res.json();
}
