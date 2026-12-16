import { Reports } from "./Reports";
import { Notifications } from "./Notifications";
import { OfflineBar } from "./OfflineBar";
import { Lending } from "./Lending";
import { Debts } from "./Debts";
import { Sales } from "./Sales";
import { Inventory } from "./Inventory";
import { createRoot } from "react-dom/client";
import { BrowserRouter, useLocation } from "react-router-dom";
import { ChartNoAxesColumnIncreasing } from "lucide-react";
import { AppNavigation } from "./AppNavigation";
import { AuthForm } from "./AuthForm";
import { Dashboard } from "./Dashboard";
import { Account } from "./Account";
import "./style.css";
const AUTH_PAGES = ["register", "login", "forgot-password", "reset-password"];
function Page({ page }: { page: string }) {
  if (page === "reports") return <Reports />;
  if (page === "notifications") return <Notifications />;
  if (page === "borrowings") return <Lending />;
  if (
    page === "debts" ||
    page.startsWith("debts/") ||
    page.startsWith("customers/")
  )
    return <Debts key={page} page={page} />;
  if (page === "inventory") return <Inventory />;
  if (page === "account") return <Account />;
  if (["customers", "sales", "transaction"].includes(page))
    return <Sales key={page} page={page} />;
  if (!AUTH_PAGES.includes(page)) return <Dashboard />;
  return (
    <main>
      <aside>
        <div className="brand">
          <ChartNoAxesColumnIncreasing size={40} strokeWidth={3} />
          Lipa<span>Track</span>
        </div>
        <section>
          <h1>
            Every transaction
            <br />
            <span>accounted for.</span>
          </h1>
          <p>
            Manage sales, inventory and customer debts
            <br className="hidden lg:block" /> in one simple place.
          </p>
        </section>
        <img src="/shop.png" alt="" />
      </aside>
      <article>
        <div className="w-full max-w-[410px]">
          <AuthForm key={page} page={page} />
        </div>
      </article>
    </main>
  );
}
function App() {
  const page = useLocation().pathname.slice(1);
  const signedIn = !AUTH_PAGES.includes(page);
  if (!signedIn) return <Page page={page} />;
  return (
    <AppNavigation
      page={page}
      offlineBar={
        <OfflineBar onSynced={() => window.dispatchEvent(new Event("lipatrack-synced"))} />
      }
    >
      <Page page={page} />
    </AppNavigation>
  );
}
createRoot(document.getElementById("root")!).render(
  <BrowserRouter>
    <App />
  </BrowserRouter>,
);

if (
  import.meta.env.PROD &&
  "serviceWorker" in navigator &&
  (location.protocol === "https:" || location.hostname === "localhost")
) {
  window.addEventListener("load", () => {
    navigator.serviceWorker.register("/sw.js").catch(() => {
      // Service worker registration is optional enhancement.
    });
  });
}
