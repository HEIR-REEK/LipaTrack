import { test, expect, type APIRequestContext } from "@playwright/test";
import { randomUUID } from "node:crypto";
test.use({
  baseURL: "http://localhost:5173",
  launchOptions: { executablePath: process.env.CHROMIUM_PATH },
});
async function seed(api: APIRequestContext) {
  async function create(path: string, data: object) {
    const r = await api.post("/api/v1/" + path, {
      data,
      headers: { "Idempotency-Key": randomUUID() },
    });
    expect(r.ok()).toBeTruthy();
    return r.json();
  }
  await create("auth/register", {
    email: randomUUID() + "@example.com",
    password: randomUUID(),
    owner: "Jane",
    business: {
      name: "Shop",
      location: "Nyeri",
      contact: "0700000000",
      category: "Retail",
    },
  });
  const customer = await create("customers", { name: "John" });
  const p = await create("products", {
    name: "Rice",
    unit: "kg",
    quantity: 50,
    price: 200,
    cost: 140,
    threshold: 5,
    category: "Shop",
  });
  await create("sales", {
    sale_type: "CREDIT",
    customer_id: customer.id,
    items: [{ product_id: p.id, quantity: 25, unit: "kg" }],
  });
  return (await (await api.get("/api/v1/debts")).json())[0].id;
}
for (const width of [390, 1280])
  test(`Repayment at ${width}px`, async ({ page }) => {
    await seed(page.request);
    await page.setViewportSize({ width, height: 844 });
    await page.goto("/dashboard");
    const click = (name: string) =>
      page.getByRole("button", { name, exact: true }).click({ timeout: 4500 });
    await click("Debts");
    await click("Unpaid");
    await page.getByText("KSh 5,000.00 due").click();
    await click("Record repayment");
    await page.getByLabel("Amount (KSh)").fill("1500");
    await page.getByLabel("Payment method").selectOption("MPESA");
    await page.getByLabel("Reference").fill("REF123");
    await click("Save repayment");
    await expect(page.getByText("KSh 3,500.00", { exact: true })).toBeVisible();
    await expect(page.getByText("M-Pesa · Manual")).toBeVisible();
    await page.getByText("John", { exact: true }).click();
    await expect(page.getByText("KSh 3,500.00 due")).toBeVisible();
    await expect(page.getByText(/REF123/)).toBeVisible();
    await page.getByText("KSh 3,500.00 due").click();
    await click("Record repayment");
    await page.getByLabel("Amount (KSh)").fill("3500");
    await click("Save repayment");
    await expect(page.getByText("Repayment recorded")).toBeVisible();
    await page.reload();
    await expect(page.getByText("Paid", { exact: true })).toBeVisible();
    expect(
      await page.evaluate(() => document.body.scrollWidth),
    ).toBeLessThanOrEqual(width);
  });
test("Concurrent repayments never overpay", async ({ page }) => {
  const id = await seed(page.request);
  const path = "/api/v1/debts/" + id;
  const pay = (key: string, amount: number) =>
    page.request.post(path + "/payments", {
      data: { amount, method: "CASH" },
      headers: { "Idempotency-Key": key },
    });
  const key = randomUUID();
  const same = await Promise.all([pay(key, 1000), pay(key, 1000)]);
  expect(same.map((r) => r.status())).toEqual([201, 201]);
  const distinct = await Promise.all([
    pay(randomUUID(), 4000),
    pay(randomUUID(), 4000),
  ]);
  expect(distinct.map((r) => r.status()).sort()).toEqual([201, 422]);
  const result = await (await page.request.get(path)).json();
  expect(result.balance).toBe("0.00");
  expect(result.payments).toHaveLength(2);
});
