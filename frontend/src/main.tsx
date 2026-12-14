import { Lending } from "./Lending";
import { Debts } from "./Debts";
import { Sales } from "./Sales";
import { Inventory } from "./Inventory";
import { createRoot } from "react-dom/client";
import { BrowserRouter, useLocation } from "react-router-dom";
import { ChartNoAxesColumnIncreasing } from "lucide-react";
import { AuthForm } from "./AuthForm";
import { Dashboard } from "./Dashboard";
import "./style.css";
function App() {
  const page = useLocation().pathname.slice(1);
  if (page === "borrowings") return <Lending />;
  if (
    page === "debts" ||
    page.startsWith("debts/") ||
    page.startsWith("customers/")
  )
    return <Debts key={page} page={page} />;
  if (page === "inventory") return <Inventory />;
  if (["customers", "sales", "transaction"].includes(page))
    return <Sales key={page} page={page} />;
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
          {page === "register" || page === "login" ? (
            <AuthForm key={page} page={page} />
          ) : (
            <Dashboard />
          )}
        </div>
      </article>
    </main>
  );
}
createRoot(document.getElementById("root")!).render(
  <BrowserRouter>
    <App />
  </BrowserRouter>,
);
