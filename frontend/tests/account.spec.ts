import { test, expect } from "@playwright/test";
import { randomUUID } from "node:crypto";

test.use({
  baseURL: "http://localhost:5173",
  launchOptions: { executablePath: process.env.CHROMIUM_PATH },
});

const root = "http://localhost:5173/api/v1/";

test("Change password from the account page and sign in with it", async ({
  page,
}) => {
  await page.goto("/login");
  const email = randomUUID() + "@example.com";
  const oldPassword = randomUUID();
  const newPassword = randomUUID();
  const registered = await page.request.post(root + "auth/register", {
    data: {
      email,
      password: oldPassword,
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

  await page.goto("/account");
  await expect(
    page.getByRole("heading", { name: "Account & security" }),
  ).toBeVisible();
  await page.locator("[name=current_password]").fill(oldPassword);
  await page.locator("[name=new_password]").fill(newPassword);
  await page.locator("[name=confirm]").fill(newPassword);
  await page.getByRole("button", { name: "Change password" }).click();
  await expect(page.getByText(/Password changed/)).toBeVisible();

  await page.goto("/dashboard");
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page).toHaveURL(/\/login$/);

  await page.locator("[name=email]").fill(email);
  await page.locator("[name=password]").fill(newPassword);
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page).toHaveURL(/\/dashboard$/);
  await expect(page.getByText("Shop · Owner")).toBeVisible();
});

test("Forgot and reset pages show safe, clear states", async ({ page }) => {
  await page.goto("/login");
  await page.getByRole("link", { name: "Forgot password?" }).click();
  await expect(page).toHaveURL(/\/forgot-password$/);

  await page.locator("[name=email]").fill(randomUUID() + "@example.com");
  await page.getByRole("button", { name: "Send reset link" }).click();
  await expect(page.getByText(/reset link is on its way/)).toBeVisible();

  await page.goto("/reset-password");
  await expect(page.getByText(/missing its token/)).toBeVisible();

  await page.goto("/reset-password?token=" + "x".repeat(40));
  await page.locator("[name=password]").fill("NewPass123");
  await page.locator("[name=confirm]").fill("NewPass123");
  await page.getByRole("button", { name: "Save new password" }).click();
  await expect(page.getByText(/invalid or has expired/)).toBeVisible();
});
