import { test, expect, type APIRequestContext } from "@playwright/test";
import { randomUUID } from "node:crypto";

test.use({
  baseURL: "http://localhost:5173",
  launchOptions: { executablePath: process.env.CHROMIUM_PATH },
});

const nairobiYesterday = () =>
  new Intl.DateTimeFormat("sv-SE", { timeZone: "Africa/Nairobi" }).format(
    new Date(Date.now() - 86400000),
  );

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
  const sugar = await create("products", {
    name: "Sugar",
    category: "Food",
    unit: "kg",
    quantity: 50,
    price: 180,
    cost: 140,
    threshold: 10,
  });
  await create("products", {
    name: "Soap",
    category: "Home",
    unit: "piece",
    quantity: 5,
    price: 50,
    cost: 30,
    threshold: 5,
  });
  const customer = await create("customers", { name: "John" });
  await create("sales", {
    sale_type: "CASH",
    items: [{ product_id: sugar.id, quantity: 1.5, unit: "kg" }],
  });
  await create("sales", {
    sale_type: "CREDIT",
    customer_id: customer.id,
    items: [{ product_id: sugar.id, quantity: 20, unit: "kg" }],
  });
  const debts = await (await api.get("/api/v1/debts")).json();
  await create(`debts/${debts[0].id}/payments`, {
    amount: "1500.00",
    method: "CASH",
  });
  const item = await create("items-for-lending", { name: "Crates", total: 10 });
  const yesterday = nairobiYesterday();
  await create("borrowings", {
    item_id: item.id,
    customer_id: customer.id,
    quantity: 5,
    borrowed_on: yesterday,
    due_date: yesterday,
  });
}

for (const width of [390, 1280])
  test(`Dashboard, reports and notifications at ${width}px`, async ({ page }) => {
    await seed(page.request);
    await page.setViewportSize({ width, height: 844 });

    await page.goto("/dashboard");
    await expect(page.getByText("KSh 3,870.00").first()).toBeVisible();
    await expect(page.getByText("KSh 2,100.00").first()).toBeVisible();
    await expect(page.getByText("Soap").first()).toBeVisible();
    await expect(page.getByText("Crates").first()).toBeVisible();
    expect(
      await page.evaluate(() => document.body.scrollWidth),
    ).toBeLessThanOrEqual(width);

    await page.getByRole("button", { name: "Reports" }).click();
    await expect(page).toHaveURL(/\/reports$/);
    await expect(page.getByText("KSh 3,870.00").first()).toBeVisible();
    await page.getByRole("tab", { name: "Debts" }).click();
    await expect(page.getByText("KSh 2,100.00").first()).toBeVisible();
    await page.getByRole("tab", { name: "Inventory" }).click();
    await expect(page.getByText("KSh 5,380.00").first()).toBeVisible();
    await page.getByRole("tab", { name: "Borrowed items" }).click();
    await expect(page.getByText("Crates").first()).toBeVisible();
    await page.getByRole("tab", { name: "Repayments" }).click();
    await expect(page.getByText("KSh 1,500.00").first()).toBeVisible();
    await expect(page.getByText("Manual", { exact: true }).first()).toBeVisible();
    expect(
      await page.evaluate(() => document.body.scrollWidth),
    ).toBeLessThanOrEqual(width);

    await page.getByRole("button", { name: "Notifications" }).click();
    await expect(page).toHaveURL(/\/notifications$/);
    await page.getByRole("button", { name: "Refresh alerts" }).click();
    await expect(page.getByText("Low stock: Soap")).toBeVisible();
    await expect(page.getByText("Overdue item: Crates")).toBeVisible();
    await expect(page.getByText("Repayment received: John")).toBeVisible();
    await page.getByRole("button", { name: "Mark all read" }).click();
    await expect(page.getByText("0 unread alerts")).toBeVisible();
    expect(
      await page.evaluate(() => document.body.scrollWidth),
    ).toBeLessThanOrEqual(width);
  });
