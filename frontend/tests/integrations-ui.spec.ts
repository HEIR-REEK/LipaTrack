import { test, expect } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { randomUUID } from "node:crypto";

test.use({
  baseURL: "http://localhost:5173",
  launchOptions: { executablePath: process.env.CHROMIUM_PATH },
});

const root = "http://localhost:5173/api/v1/";

async function account(page) {
  await page.goto("/login");
  const registered = await page.request.post(root + "auth/register", {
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
}

async function product(page) {
  return (
    await page.request.post(root + "products", {
      data: {
        name: "Sugar",
        unit: "kg",
        quantity: 50,
        price: 180,
        cost: 140,
        threshold: 5,
        category: "Food",
      },
    })
  ).json();
}

test("Report exports download PDF and Excel with current filters", async ({
  page,
}) => {
  await account(page);
  await product(page);
  const customer = await (
    await page.request.post(root + "customers", {
      data: { name: "John", phone: "0712345678" },
    })
  ).json();
  const item = await (await page.request.get(root + "products")).json();
  const sale = await page.request.post(root + "sales", {
    data: {
      sale_type: "CREDIT",
      customer_id: customer.id,
      items: [{ product_id: item[0].id, quantity: 5, unit: "kg" }],
    },
    headers: { "Idempotency-Key": randomUUID() },
  });
  expect(sale.ok()).toBeTruthy();

  await page.goto("/reports");
  await expect(page.getByRole("button", { name: "Export PDF" })).toBeVisible();

  const [pdf] = await Promise.all([
    page.waitForEvent("download"),
    page.getByRole("button", { name: "Export PDF" }).click(),
  ]);
  expect(pdf.suggestedFilename()).toMatch(/^lipatrack-sales-.*\.pdf$/);
  const pdfPath = await pdf.path();
  expect(pdfPath).toBeTruthy();
  expect((await readFile(pdfPath!)).subarray(0, 5).toString()).toBe("%PDF-");

  const [xlsx] = await Promise.all([
    page.waitForEvent("download"),
    page.getByRole("button", { name: "Export Excel" }).click(),
  ]);
  expect(xlsx.suggestedFilename()).toMatch(/^lipatrack-sales-.*\.xlsx$/);
  const xlsxPath = await xlsx.path();
  expect(xlsxPath).toBeTruthy();
  expect((await readFile(xlsxPath!)).subarray(0, 2).toString()).toBe("PK");
});

test("M-Pesa and reminder controls appear when configured", async ({ page }) => {
  await account(page);
  const sugar = await product(page);
  const customer = await (
    await page.request.post(root + "customers", {
      data: { name: "John", phone: "0712345678" },
    })
  ).json();
  const sale = await page.request.post(root + "sales", {
    data: {
      sale_type: "CREDIT",
      customer_id: customer.id,
      items: [{ product_id: sugar.id, quantity: 5, unit: "kg" }],
    },
    headers: { "Idempotency-Key": randomUUID() },
  });
  expect(sale.ok()).toBeTruthy();
  const lending = await (
    await page.request.post(root + "items-for-lending", {
      data: { name: "Crates", total: 10 },
    })
  ).json();
  const yesterday = new Intl.DateTimeFormat("sv-SE", {
    timeZone: "Africa/Nairobi",
  }).format(new Date(Date.now() - 86400000));
  const loan = await page.request.post(root + "borrowings", {
    data: {
      item_id: lending.id,
      customer_id: customer.id,
      quantity: 3,
      borrowed_on: yesterday,
      due_date: yesterday,
      condition: "Good",
    },
    headers: { "Idempotency-Key": randomUUID() },
  });
  expect(loan.ok()).toBeTruthy();

  const mpesa = await (await page.request.get(root + "mpesa/status")).json();
  const reminders = await (
    await page.request.get(root + "reminders/status")
  ).json();
  test.skip(
    !mpesa.configured && !reminders.sms && !reminders.whatsapp,
    "M-Pesa and reminder providers are not configured",
  );

  await page.goto("/debts");
  await page.getByRole("link", { name: /John/ }).first().click();

  if (mpesa.configured) {
    await expect(
      page.getByRole("button", { name: "Pay with M-Pesa" }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Pay with M-Pesa" }).click();
    await expect(
      page.getByRole("button", { name: "Send STK Push" }),
    ).toBeVisible();
    await expect(page.getByText(/Whole KSh only/)).toBeVisible();
    await page
      .locator(".mpesa-panel")
      .getByRole("button", { name: "Cancel" })
      .click();
  }

  if (reminders.sms || reminders.whatsapp) {
    await expect(
      page.getByRole("button", { name: "Send reminder" }).first(),
    ).toBeVisible();
    await page.getByRole("button", { name: "Send reminder" }).first().click();
    await expect(page.getByText(/may incur provider charges/)).toBeVisible();
    await page
      .locator(".integration-panel", { hasText: "Send reminder" })
      .getByRole("button", { name: "Cancel" })
      .click();
  }

  await page.goto("/borrowings");
  if (reminders.sms || reminders.whatsapp) {
    await expect(
      page.getByRole("button", { name: "Send reminder" }).first(),
    ).toBeVisible();
  }
});
