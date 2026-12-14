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
  return customer.id;
}
for (const width of [390, 1280])
  test(`Borrow and return at ${width}px`, async ({ page }) => {
    await seed(page.request);
    await page.setViewportSize({ width, height: 844 });
    await page.goto("/dashboard");
    const click = (name: string) =>
      page.getByRole("button", { name, exact: true }).click({ timeout: 5000 });
    await click("Borrowed items");
    await click("Add item");
    await page.getByLabel("Item name").fill("Crates");
    await page.getByLabel("Total quantity").fill("20");
    await click("Save");
    await expect(page.getByText("20 of 20 available")).toBeVisible();
    await click("Borrow item");
    await page
      .locator("select[name=customer_id]")
      .selectOption({ index: 1 });
    await page.getByLabel("Reusable item").selectOption({ index: 1 });
    await page.getByLabel("Borrowed on").fill("2025-01-01");
    await page.getByLabel("Expected return").fill("2025-01-02");
    await page.getByLabel("Quantity").fill("5");
    await click("Save");
    await click("Overdue");
    await expect(page.getByText("Crates · 5 outstanding")).toBeVisible();
    for (const [condition, count] of [
      ["GOOD", "2"],
      ["DAMAGED", "1"],
      ["GOOD", "2"],
    ]) {
      await click("Return item");
      await page.getByLabel("Return condition").selectOption(condition);
      await page.getByLabel("Quantity").fill(count);
      await click("Save");
      await expect(page.getByRole("dialog")).toHaveCount(0);
    }
    await expect(page.getByText("Closed")).toBeVisible();
    await click("Items");
    await expect(page.getByText("19 of 20 available")).toBeVisible();
    expect(
      await page.evaluate(() => document.body.scrollWidth),
    ).toBeLessThanOrEqual(width);
  });
test("Concurrent borrowing and return", async ({ page }) => {
  const api = page.request,
    customer_id = await seed(api);
  const item_id = (
    await (
      await api.post("/api/v1/items-for-lending", {
        data: { name: "Ladder", total: 1 },
      })
    ).json()
  ).id;
  const path = "/api/v1/borrowings";
  const borrow = () =>
    api.post(path, {
      data: { customer_id, item_id, quantity: 1, due_date: "2099-01-01" },
    });
  const results = await Promise.all([borrow(), borrow()]);
  expect(results.map((r) => r.status()).sort()).toEqual([201, 422]);
  const { id } = await results.find((r) => r.ok())!.json();
  const receive = () =>
    api.post(path + "/" + id + "/returns", {
      data: { quantity: 1, condition: "GOOD" },
    });
  expect(
    (await Promise.all([receive(), receive()])).map((r) => r.status()).sort(),
  ).toEqual([201, 422]);
});
