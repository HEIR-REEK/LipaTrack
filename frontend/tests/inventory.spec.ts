import { test, expect } from "@playwright/test";
import { randomUUID } from "node:crypto";
test.use({
  baseURL: "http://localhost:5173",
  launchOptions: { executablePath: process.env.CHROMIUM_PATH },
});
for (const width of [390, 1280])
  test(`Inventory flow at ${width}px`, async ({ page, context }) => {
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
    await click("Restock");
    await page.locator("[name=quantity]").fill("1.5");
    await click("Save");
    await expect(page.getByText("51.5 kg", { exact: true })).toBeVisible();
    await click("Adjust");
    await page.locator("[name=quantity]").fill("-47");
    await page.locator("[name=reason]").fill("Count");
    await click("Save");
    await expect(page.getByText("Low stock", { exact: true })).toBeVisible();
    await click("Edit Sugar");
    await page.locator("[name=price]").fill("190");
    await click("Save");
    await expect(page.getByText("KSh 190.00 / kg")).toBeVisible();
    await page.reload();
    await expect(page.getByText("4.5 kg", { exact: true })).toBeVisible();
    expect(
      await page.evaluate(() => document.body.scrollWidth),
    ).toBeLessThanOrEqual(width);
  });
