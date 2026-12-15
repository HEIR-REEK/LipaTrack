import { test, expect } from "@playwright/test";
import { randomUUID } from "node:crypto";

test.use({
  baseURL: "http://localhost:5173",
  launchOptions: { executablePath: process.env.CHROMIUM_PATH },
});

test("Offline sale queues and syncs exactly once", async ({ page, context }) => {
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
  await api.post(root + "products", {
    data: {
      name: "Sugar",
      unit: "kg",
      quantity: 50,
      price: 180,
      cost: 140,
      threshold: 5,
      category: "Food",
    },
  });

  await page.goto("/transaction");
  await page.getByLabel("Add product").selectOption({ index: 1 });
  await page.getByLabel("Quantity").fill("1.5");
  await page.getByRole("button", { name: "Review sale", exact: true }).click();
  await expect(page.getByText("Total KSh 270.00")).toBeVisible();

  await context.setOffline(true);
  await page.getByRole("button", { name: "Confirm sale", exact: true }).click();
  await expect(page.getByText(/sale saved on this device/i)).toBeVisible();
  await expect(page.getByText(/will queue safely/i)).toBeVisible();

  await context.setOffline(false);
  expect(await (await api.get(root + "sales")).json()).toEqual([]);
  await page.getByRole("button", { name: "Sync now" }).click();
  await expect(page.getByText(/Synced 1/)).toBeVisible();
  await expect(page.getByText("0 queued offline submissions")).toBeVisible();

  const sales = await (await api.get(root + "sales")).json();
  expect(sales).toHaveLength(1);
  expect(sales[0].total).toBe("270.00");
  const inventory = await (await api.get(root + "inventory")).json();
  expect(Number(inventory.products[0].quantity)).toBe(48.5);
});
