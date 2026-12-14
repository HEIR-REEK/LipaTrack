import { test, expect } from "@playwright/test";
import { randomUUID } from "node:crypto";
test.use({
  baseURL: "http://localhost:5173",
  launchOptions: { executablePath: process.env.CHROMIUM_PATH },
});
for (const width of [390, 1280])
  test(`Sales flow at ${width}px`, async ({ page, context }) => {
    await page.setViewportSize({ width, height: 844 });
    await page.goto("/");
    await page.getByText("Create account").click();
    const email = randomUUID() + "@example.com",
      password = randomUUID();
    for (const [key, val] of Object.entries({
      owner: "Jane",
      name: "Shop",
      location: "Nyeri",
      category: "Retail",
      contact: "0700000000",
      email,
      password,
    }))
      await page.locator(`[name=${key}]`).fill(val);
    expect(
      await page.evaluate(() => document.body.scrollWidth),
    ).toBeLessThanOrEqual(width);
    await page.getByText("Create account", { exact: true }).click();
    const profile = page.getByText("Shop · Owner");
    await expect(profile).toBeVisible();
    const click = async (name: string) =>
      page.getByRole("button", { name, exact: true }).click({ timeout: 4500 });
    await click("Open inventory");
    await click("Add product");
    for (const [key, val] of Object.entries({
      name: "Sugar",
      category: "Food",
      cost: "140",
      price: "180",
      quantity: "50",
      threshold: "5",
    }))
      await page.locator(`[name=${key}]`).fill(val);
    await page.locator("select[name=unit]").selectOption("kg");
    await click("Save");
    await expect(page.getByText("50 kg", { exact: true })).toBeVisible();
    await page.goto("/dashboard");
    await click("Add transaction");
    const pick = async () =>
      page
        .getByLabel("Add product")
        .selectOption({ index: 1 }, { timeout: 4000 });
    await pick();
    await page.getByLabel("Quantity").fill("1.5");
    await click("Review sale");
    await expect(page.getByText("Total KSh 270.00")).toBeVisible();
    await click("Confirm sale");
    await expect(page.getByText("Walk-in · Cash · Paid")).toBeVisible();
    await click("New sale");
    await click("Credit sale");
    await click("+ New customer");
    await page.locator("[name=name]").fill("Jane Doe");
    await click("Save customer");
    await pick();
    await click("Review sale");
    await click("Confirm sale");
    await expect(page.getByText("Jane Doe · Credit sale")).toBeVisible();
    expect(
      await page.evaluate(() => document.body.scrollWidth),
    ).toBeLessThanOrEqual(width);
    await page.getByText("Customers", { exact: true }).click();
    await click("View sales");
    await click("Receipt");
    await expect(page.getByText("Jane Doe · Credit sale")).toBeVisible();
  });
test("Concurrent last-stock check and duplicate retries", async ({ page }) => {
  await page.goto("/login");
  const api = page.request;
  const root = "http://localhost:5173/api/v1/";
  const registered = await api.post(root + "auth/register", {
    data: {
      email: randomUUID() + "@example.com",
      password: randomUUID(),
      owner: "Jane",
      business: {
        name: "Shop",
        location: "Nyeri",
        contact: "0700000000",
        category: "Retail",
      },
    },
  });
  expect(registered.ok()).toBeTruthy();
  for (const duplicate of [true, false]) {
    const { id } = await (
      await api.post(root + "products", {
        data: {
          name: "Soap",
          unit: "piece",
          quantity: 1,
          price: 150,
          cost: 100,
          threshold: 0,
          category: "Shop",
        },
      })
    ).json();
    const send = (key: string) =>
      api.post(root + "sales", {
        headers: { "Idempotency-Key": key },
        data: {
          sale_type: "CASH",
          items: [{ product_id: id, quantity: 1, unit: "piece" }],
        },
      });
    const key = randomUUID();
    const results = await Promise.all([
      send(key),
      send(duplicate ? key : randomUUID()),
    ]);
    expect(results.map((r) => r.status()).sort()).toEqual(
      duplicate ? [201, 201] : [201, 422],
    );
    if (duplicate)
      expect(await results[0].json()).toEqual(await results[1].json());
  }
  expect((await (await api.get(root + "sales")).json()).length).toBe(2);
});
