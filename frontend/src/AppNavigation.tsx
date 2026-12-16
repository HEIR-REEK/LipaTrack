import { useEffect, useState, type ReactNode } from "react";
import {
  ArrowUpRight, BarChart3, Bell, Boxes, ChartNoAxesColumnIncreasing,
  ChevronDown, House, LogOut, Menu, Package, Plus, Settings2,
  ShoppingBag, UsersRound, WalletCards, X,
} from "lucide-react";
import { NavLink, useLocation, useNavigate } from "react-router-dom";
import { loadAccount, post, type Account } from "./api";

type Props = { children: ReactNode; page: string; offlineBar?: ReactNode };

const today = new Intl.DateTimeFormat("en-KE", {
  weekday: "long", day: "numeric", month: "long", timeZone: "Africa/Nairobi",
}).format(new Date());

export function AppNavigation({ children, page, offlineBar }: Props) {
  const location = useLocation();
  const navigate = useNavigate();
  const [account, setAccount] = useState<Account>();
  const [menuOpen, setMenuOpen] = useState(false);
  const [loggingOut, setLoggingOut] = useState(false);

  useEffect(() => {
    let live = true;
    loadAccount().then((value) => { if (live && value) setAccount(value); }).catch(() => undefined);
    return () => { live = false; };
  }, []);
  useEffect(() => setMenuOpen(false), [location.pathname]);

  const role = account?.role ?? "";
  const manager = role === "Owner" || role === "Manager";
  const canSell = role !== "Storekeeper";
  const displayName = account?.user.split("@")[0] || "Business owner";
  const initials = displayName.trim().split(/\s+/).slice(0, 2).map((part) => part[0]?.toUpperCase()).join("") || "LT";
  const pageTitle = page === "transaction" ? "New transaction" :
    page.startsWith("customers") ? "Customers" :
    page.startsWith("debts") ? "Debts & payments" :
    page === "borrowings" ? "Borrowed items" :
    page === "inventory" ? "Products" :
    page === "sales" ? "Sales" :
    page === "reports" ? "Reports" :
    page === "notifications" ? "Notifications" :
    page === "account" ? "Settings" : "Overview";

  const primaryItems = [
    { to: "/", label: "Overview", icon: House, show: true, end: true },
    { to: "/customers", label: "Customers", icon: UsersRound, show: canSell },
    { to: "/inventory", label: "Products", icon: Package, show: role !== "Cashier" },
    { to: "/sales", label: "Sales", icon: ShoppingBag, show: canSell },
    { to: "/debts", label: "Debts & payments", icon: WalletCards, show: canSell },
    { to: "/borrowings", label: "Borrowed items", icon: Boxes, show: manager },
    { to: "/reports", label: "Reports", icon: BarChart3, show: manager },
  ].filter((item) => item.show);

  async function signOut() {
    if (loggingOut) return;
    setLoggingOut(true);
    try {
      const result = await post("logout");
      if (!result.ok && result.status !== 401) throw new Error();
      navigate("/login", { replace: true });
    } catch {
      window.dispatchEvent(new CustomEvent("lipatrack-toast", { detail: "Could not sign out. Try again." }));
    } finally {
      setLoggingOut(false);
    }
  }

  function navLink(to: string, label: string, Icon: typeof House, end = false) {
    return (
      <NavLink key={to} to={to} end={end} className={({ isActive }) => "app-nav-link" + (isActive ? " active" : "")}>
        <Icon size={19} strokeWidth={1.9} /><span>{label}</span>
      </NavLink>
    );
  }

  return (
    <div className="app-frame">
      <aside className="app-sidebar">
        <NavLink to="/" className="app-brand" aria-label="LipaTrack home">
          <span className="app-brand-mark"><ChartNoAxesColumnIncreasing size={23} strokeWidth={2.7} /></span>
          <span>Lipa<span className="app-brand-accent">Track</span><small>BUSINESS FINANCE</small></span>
        </NavLink>
        <div className="app-business-card">
          <span className="app-business-avatar">{(account?.current.name || "L").trim().charAt(0).toUpperCase()}</span>
          <span className="app-business-copy"><strong>{account?.current.name || "Your business"}</strong><small>{role || "Business account"}</small></span>
          <ChevronDown size={15} />
        </div>
        <div className="app-nav-caption">WORKSPACE</div>
        <nav className="app-nav" aria-label="Main navigation">
          {primaryItems.map(({ to, label, icon, end }) => navLink(to, label, icon, end))}
        </nav>
        {canSell && (
          <>
            <div className="app-nav-caption app-nav-secondary-caption">SHORTCUTS</div>
            {navLink("/transaction", "New transaction", Plus)}
          </>
        )}
        <div className="app-sidebar-spacer" />
        <div className="app-sidebar-status"><span /> Offline-ready records</div>
        <button className="app-profile-button" onClick={() => navigate("/account")}>
          <span className="app-user-avatar">{initials}</span>
          <span className="app-business-copy"><strong>{displayName}</strong><small>{role || "Signed in"}</small></span>
          <Settings2 size={17} />
        </button>
      </aside>

      <div className="app-main">
        <header className="app-topbar">
          <button className="app-mobile-brand" onClick={() => navigate("/")} aria-label="Go to overview">
            <span className="app-brand-mark"><ChartNoAxesColumnIncreasing size={21} strokeWidth={2.7} /></span>
            <strong>Lipa<span className="app-brand-accent">Track</span></strong>
          </button>
          <div className="app-topbar-title"><span>{pageTitle}</span><small>{account?.current.name || "Business workspace"}</small></div>
          <div className="app-topbar-actions">
            <span className="app-date">{today}</span>
            <button className="app-icon-button" onClick={() => navigate("/notifications")} aria-label="Notifications"><Bell size={19} /></button>
            <button className="app-user-chip" onClick={() => navigate("/account")} aria-label="Open settings"><span className="app-user-avatar">{initials}</span><ChevronDown size={14} /></button>
          </div>
          <button className="app-mobile-menu-button" onClick={() => setMenuOpen(true)} aria-label="Open navigation"><Menu size={21} /></button>
        </header>
        {offlineBar && <div className="app-offline-container">{offlineBar}</div>}
        <div className="app-content">{children}</div>
      </div>

      <nav className="app-mobile-nav" aria-label="Mobile navigation">
        <NavLink to="/" end className={({ isActive }) => "app-mobile-link" + (isActive ? " active" : "")}><House size={20} /><span>Home</span></NavLink>
        {canSell ? <NavLink to="/customers" className={({ isActive }) => "app-mobile-link" + (isActive ? " active" : "")}><UsersRound size={20} /><span>People</span></NavLink> : <NavLink to="/inventory" className={({ isActive }) => "app-mobile-link" + (isActive ? " active" : "")}><Package size={20} /><span>Products</span></NavLink>}
        {canSell ? <NavLink to="/transaction" className="app-mobile-add"><span><Plus size={23} /></span><small>Add</small></NavLink> : <NavLink to="/inventory" className="app-mobile-add"><span><Package size={21} /></span><small>Stock</small></NavLink>}
        {role !== "Cashier" && role !== "Storekeeper" ? <NavLink to="/inventory" className={({ isActive }) => "app-mobile-link" + (isActive ? " active" : "")}><Package size={20} /><span>Products</span></NavLink> : canSell ? <NavLink to="/sales" className={({ isActive }) => "app-mobile-link" + (isActive ? " active" : "")}><ShoppingBag size={20} /><span>Sales</span></NavLink> : <NavLink to="/notifications" className={({ isActive }) => "app-mobile-link" + (isActive ? " active" : "")}><Bell size={20} /><span>Alerts</span></NavLink>}
        <button className="app-mobile-link" onClick={() => setMenuOpen(true)}><Menu size={20} /><span>More</span></button>
      </nav>

      {menuOpen && (
        <div className="app-mobile-sheet-backdrop" onClick={() => setMenuOpen(false)}>
          <section className="app-mobile-sheet" role="dialog" aria-modal="true" aria-label="More navigation" onClick={(event) => event.stopPropagation()}>
            <div className="app-sheet-grabber" />
            <div className="app-sheet-header"><div><small>YOUR WORKSPACE</small><h2>More from LipaTrack</h2></div><button className="app-icon-button" onClick={() => setMenuOpen(false)} aria-label="Close menu"><X size={19} /></button></div>
            <div className="app-sheet-links">
              {canSell && <NavLink to="/sales"><ShoppingBag size={19} /><span>Sales history</span><ArrowUpRight size={15} /></NavLink>}
              {canSell && <NavLink to="/debts"><WalletCards size={19} /><span>Debts & payments</span><ArrowUpRight size={15} /></NavLink>}
              {manager && <NavLink to="/borrowings"><Boxes size={19} /><span>Borrowed items</span><ArrowUpRight size={15} /></NavLink>}
              {manager && <NavLink to="/reports"><BarChart3 size={19} /><span>Reports</span><ArrowUpRight size={15} /></NavLink>}
              <NavLink to="/notifications"><Bell size={19} /><span>Notifications</span><ArrowUpRight size={15} /></NavLink>
              <NavLink to="/account"><Settings2 size={19} /><span>Settings & account</span><ArrowUpRight size={15} /></NavLink>
              <button onClick={signOut} disabled={loggingOut}><LogOut size={19} /><span>{loggingOut ? "Signing out…" : "Sign out"}</span></button>
            </div>
          </section>
        </div>
      )}
    </div>
  );
}
