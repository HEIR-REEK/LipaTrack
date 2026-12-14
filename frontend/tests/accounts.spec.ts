import { test, expect } from "@playwright/test";
import { randomUUID } from "node:crypto";
test.use({
  baseURL: "http://localhost:5173",
  launchOptions: { executablePath: process.env.CHROMIUM_PATH },
});
for (const width of [390, 1280])
  test(`Account flow at ${width}px`, async ({ page, context }) => {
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
    await page.reload();
    await expect(profile).toBeVisible();
    await context.clearCookies({ name: "access" });
    await page.reload();
    await expect(profile).toBeVisible();
    await page.route("**/businesses", (r) => r.fulfill({ status: 503 }), {
      times: 1,
    });
    await page.reload();
    await page.getByText("Retry").click();
    await expect(profile).toBeVisible();
    await page.route("**/logout", (r) => r.fulfill({ status: 503 }), {
      times: 1,
    });
    const logout = page.getByRole("button", { name: "Sign out" });
    await logout.click();
    await expect(page.getByRole("alert")).toContainText("failed");
    await expect(profile).toBeVisible();
    await logout.click();
    await page.locator("[name=email]").fill(email);
    await page.locator("[name=password]").fill(password);
    await page.getByRole("button", { name: "Sign in" }).click();
    await expect(profile).toBeVisible();
    await logout.click();
    await expect(page).toHaveURL(/login$/);
  });
