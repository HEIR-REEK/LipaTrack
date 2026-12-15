# LipaTrack Privacy Notice & Data Retention Policy (DRAFT)

> **Important:** This document is a draft operational template prepared for pilot planning in Kenya. It is **not legal advice**. Have a qualified Kenyan legal practitioner review it and verify registration/compliance requirements with the **Office of the Data Protection Commissioner (ODPC)** under the **Kenya Data Protection Act, 2019 (KDPA)** before onboarding live customers.

---

This template describes the hosted web app. The standalone Android app stores its username, salted PIN hash, and business and customer records in app-private SQLite on the device; it does not collect an email or upload those records to LipaTrack. There is no cloud backup or mobile server-side retention. See [mobile storage](MOBILE.md).

## Part 1: Privacy Notice

### 1. Who we are
- **Platform name:** LipaTrack
- **Role under KDPA:**
  - Each subscribing business acts as a **Data Controller** for the customer records it enters into LipaTrack.
  - LipaTrack operates as a **Data Processor** providing secure recordkeeping software on the business's instructions, and as a **Data Controller** for account/authentication records of registered business users.
- **Contact details / Data Protection Contact:** `[Insert legal entity name, physical address, email, and phone]`

### 2. What personal data we process
1. **Business user accounts:** Name, email address, securely hashed password (Argon2), business membership role, session identifiers, and audit trail entries.
2. **Business profile data:** Business name, contact details, category, and location.
3. **Customer records (entered by the business):** Name, optional phone number, optional location, notes, sales history, debts, repayments (including optional manual payment references), and borrowed item records.
4. **M-Pesa integration records (when enabled):** Customer phone number, requested amount, merchant/checkout identifiers, M-Pesa receipt number, callback outcome and reconciliation status.
5. **Reminder records (when enabled):** Customer phone number, rendered message, channel, provider reference and delivery status.
6. **Device-side offline queue:** While a sale or repayment is queued offline, its body (including customer ID and amount) is stored in the browser's IndexedDB on that device until it syncs or is discarded. It is not uploaded anywhere else in the meantime.
7. **Account security emails:** Email address and a single-use password-reset token stored only as a SHA-256 hash with a 30-minute expiry. The plaintext token is never stored or logged in production.

LipaTrack v1 is **recordkeeping only**. It does not perform credit scoring, charge interest, or provide debt-collection services.

### 3. Why we process data (lawful basis)
- **Contract performance:** To provide inventory, sales, debt, repayment, borrowing, dashboard, report, and notification features requested by the business.
- **Legal obligation:** To preserve financial, audit, and tax-related transaction histories.
- **Legitimate interests:** To secure accounts, prevent duplicate/fraudulent submissions, enforce business-level data isolation, and maintain system reliability.

### 4. How we protect data
- Business-level isolation: every business-owned record carries `business_id` and queries filter by the authenticated user's active business.
- Role-based access control (`Owner`, `Manager`, `Cashier`, `Storekeeper`).
- Passwords hashed with Argon2; sessions stored in `HttpOnly`, `Secure`, `SameSite=Lax` cookies.
- HTTPS encryption in transit; rate limiting on authentication and sensitive write endpoints.
- Immutable financial history and audit logging for sensitive actions (price changes, stock adjustments, sales, discounts, repayments, lending adjustments, M-Pesa requests, report exports and reminders).
- M-Pesa callbacks are authenticated with a shared token, duplicates are ignored, and a payment is only labelled `PROVIDER_VERIFIED` after server-side verification with Safaricom. Offline queue entries never contain passwords or session tokens.

### 5. Data sharing & cross-border transfers
- LipaTrack does not sell or rent personal data.
- Data is shared only with infrastructure providers strictly required to host the service (database/server hosting) under written processor agreements, or when required by Kenyan law.
- When the optional integrations are enabled, limited data is also sent to **Safaricom (M-Pesa Daraja)** for payment collection/verification, to the configured **SMS provider (e.g. Twilio or Africa's Talking)** for reminder delivery, and to **Resend** for password-reset emails. Each business should reflect these providers in its own privacy notice.
- If hosting infrastructure is located outside Kenya, transfer safeguards required under **Section 48 of the KDPA** must be documented and approved before launch.

### 6. Rights of data subjects (KDPA)
Individuals may request to:
- Be informed of the use of their personal data.
- Access their personal data.
- Rectify inaccurate or incomplete personal data.
- Object to processing or request restriction/erasure where no legal obligation requires retention (note: statutory financial records cannot be silently hard-deleted and must be handled via reversal/anonymization policies).

Businesses should handle requests from their own customers; account-level requests may be directed to `[Insert privacy contact email]`. Users also have the right to lodge a complaint with the **Office of the Data Protection Commissioner (ODPC)** (`https://www.odpc.go.ke`).

### 7. Breach notification
In the event of a personal data breach posing a risk to individuals, LipaTrack will follow KDPA breach-notification timelines (notifying affected controllers/ODPC within **72 hours** of becoming aware where required by law) and record remediation actions.

---

## Part 2: Data Retention Schedule (Draft)

| Record category | Storage | Retention target | Disposal / handling method |
|---|---|---|---|
| Active business & user accounts | PostgreSQL | Duration of active subscription | Deactivate account on closure; retain linked audit/financial records per schedule below |
| Sales, sale items, debts, repayments, price history, stock movements | PostgreSQL | **7 years** (typical statutory accounting/tax period — confirm locally) | Never hard-delete; archive/anonymize non-essential personal fields only after retention expiry |
| Audit logs (`audit_logs`) | PostgreSQL | **7 years** | Read-only append trail; purge only after retention expiry |
| Borrowed items & returns | PostgreSQL | Duration of open loan + **3–7 years** after closure | Confirm with business needs and legal advice |
| Customer contact notes (`customers`) | PostgreSQL | While active customer or while linked financial records remain within retention | On valid erasure request with no open debt/loan, clear optional fields (phone/location/notes) while keeping minimal receipt integrity if legally required |
| Notifications (`notifications`) | PostgreSQL | **12 months** (read alerts) | Prune expired read notifications via scheduled maintenance job |
| M-Pesa requests (`mpesa_requests`) | PostgreSQL | **7 years** alongside the linked repayment | Never hard-delete; keep reconciliation outcome and receipt reference |
| Reminder logs (`reminder_logs`) | PostgreSQL | **12 months** | Prune delivery logs after retention expiry while preserving audit entries |
| Password reset tokens (`password_resets`) | PostgreSQL | **30 minutes** or until used | Mark used on reset; purge expired/used rows during maintenance |
| Offline queue (IndexedDB) | User's device | Until sync succeeds or the user discards the item | Delete on successful replay or manual discard; never cached by the service worker |
| Report exports (PDF/XLSX) | Downloaded by the user | Controlled by the business | Generated on demand; the API does not store export files |
| Rate-limit windows (`auth_windows`) | PostgreSQL | **2 minutes** (stores HMAC-hashed IP keys only) | Automatically pruned on incoming traffic |
| Encrypted DB backups | Offsite storage | **30 days** daily; **7 years** monthly archives | Automatic expiry/deletion |

## Pre-pilot compliance checklist
- [ ] Fill in legal entity name, address, and privacy contact email.
- [ ] Confirm ODPC registration status (Data Controller / Data Processor threshold assessment).
- [ ] Confirm hosting region and any cross-border transfer documentation.
- [ ] Confirm retention durations with a Kenyan lawyer/tax advisor.
- [ ] Publish the approved privacy notice link on the registration and login screens before pilot onboarding.
