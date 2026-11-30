"use client";
import Link from "next/link";
import { usePathname } from "next/navigation";
import {
  LayoutDashboard, Users, ClipboardList, CalendarClock, BedDouble, AlertTriangle, BarChart3, Bell, ScrollText, Settings, LogOut, Building2, UserCog, GitCompareArrows, FileText,
} from "lucide-react";
import { useLanguage } from "@/components/providers/language-provider";
import { useUser } from "@/components/providers/user-provider";
import { isManagerRole, type PermissionKey } from "@/lib/permissions";
import { cn } from "@/lib/utils";

interface NavItem {
  href: string;
  key: string;
  icon: React.ComponentType<{ className?: string }>;
  /** Shown only to users holding this permission. */
  permission?: PermissionKey;
  /** Shown only to manager roles (they see the whole hospital's scores and escalations). */
  managerOnly?: boolean;
}

interface NavGroup {
  key: string;
  items: NavItem[];
}

/**
 * Every item is visible only to the people who can actually use it, so no one is shown a link
 * that ends in "access denied". Import lives inside the staff screen (it is part of managing staff).
 */
const GROUPS: NavGroup[] = [
  {
    key: "nav_group_work",
    items: [
      { href: "/dashboard", key: "dashboard", icon: LayoutDashboard },
      { href: "/followups", key: "followups", icon: CalendarClock },
      { href: "/beds", key: "beds", icon: BedDouble },
      { href: "/beds/import-his", key: "import_his_beds", icon: FileText, permission: "data.sensitive" },
      { href: "/staff", key: "staff_directory", icon: Users },
      { href: "/history", key: "history", icon: ClipboardList },
      { href: "/notifications", key: "notifications", icon: Bell },
    ],
  },
  {
    key: "nav_group_reports",
    items: [
      { href: "/analytics", key: "analytics", icon: BarChart3 },
      { href: "/escalations", key: "escalations", icon: AlertTriangle, managerOnly: true },
      { href: "/activity", key: "activity_logs", icon: ScrollText, permission: "activity.view" },
    ],
  },
  {
    key: "nav_group_admin",
    items: [
      { href: "/admin/users", key: "users", icon: UserCog, permission: "users.manage" },
      { href: "/admin/hospitals", key: "hospitals", icon: Building2, permission: "hospitals.manage" },
      { href: "/admin/comparison", key: "comparison", icon: GitCompareArrows, permission: "comparison.view" },
    ],
  },
];

/** The nav list itself — rendered inside the desktop sidebar and the mobile drawer. */
export function SidebarContent({ onNavigate }: { onNavigate?: () => void }) {
  const pathname = usePathname();
  const { t } = useLanguage();
  const { role, profile, hospital, signOut, formHref, can } = useUser();

  const visible = (i: NavItem) => (!i.permission || can(i.permission)) && (!i.managerOnly || isManagerRole(role));
  const groups = GROUPS.map((g) => ({ ...g, items: g.items.filter(visible) })).filter((g) => g.items.length > 0);
  const isActive = (href: string) => pathname === href || pathname.startsWith(href + "/");

  const linkClass = (active: boolean) =>
    cn(
      "flex items-center gap-3 rounded-lg px-3 py-2 text-sm transition-colors",
      active ? "bg-primary font-medium text-primary-foreground shadow-sm" : "text-foreground/80 hover:bg-accent hover:text-accent-foreground"
    );

  return (
    <div className="flex h-full flex-col">
      <Link href="/dashboard" onClick={onNavigate} className="flex items-center gap-3 border-b px-4 py-3">
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img src="/logo.png" alt="Holool His" className="h-9 w-auto max-w-[170px] object-contain" />
      </Link>

      {/* who is signed in, with what role, in which hospital */}
      <div className="mx-2 mt-3 flex items-center gap-3 rounded-lg bg-muted/60 p-2.5">
        <span aria-hidden className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-primary text-sm font-bold text-primary-foreground">
          {(profile?.full_name ?? "?").trim().charAt(0).toUpperCase()}
        </span>
        <div className="min-w-0">
          <p className="truncate text-sm font-semibold">{profile?.full_name ?? "—"}</p>
          <p className="truncate text-xs text-muted-foreground">
            {role ? t(`role_${role}`) : ""}{hospital ? ` · ${hospital.name}` : ""}
          </p>
        </div>
      </div>

      <nav className="flex-1 space-y-4 overflow-y-auto p-2 pt-3" aria-label={t("menu")}>
        {groups.map((g) => (
          <div key={g.key}>
            <p className="px-3 pb-1 text-[11px] font-semibold uppercase tracking-wide text-muted-foreground">{t(g.key)}</p>
            <div className="space-y-0.5">
              {g.items.map((item) => {
                const Icon = item.icon;
                const active = isActive(item.href);
                return (
                  <Link key={item.href} href={item.href} onClick={onNavigate} aria-current={active ? "page" : undefined} className={linkClass(active)}>
                    <Icon className="h-4 w-4 shrink-0" />
                    <span>{t(item.key)}</span>
                  </Link>
                );
              })}
            </div>
          </div>
        ))}
      </nav>

      <div className="space-y-0.5 border-t p-2">
        {formHref && (
          <Link href={formHref} onClick={onNavigate} className="mb-1 flex items-center gap-3 rounded-lg border border-primary/30 bg-accent px-3 py-2 text-sm font-medium text-accent-foreground hover:bg-accent/70">
            <FileText className="h-4 w-4 shrink-0" />
            {t("evaluation_form")}
          </Link>
        )}
        <Link href="/settings" onClick={onNavigate} aria-current={isActive("/settings") ? "page" : undefined} className={linkClass(isActive("/settings"))}>
          <Settings className="h-4 w-4 shrink-0" />
          {t("settings")}
        </Link>
        <button
          type="button"
          onClick={() => { onNavigate?.(); signOut(); }}
          className="flex w-full items-center gap-3 rounded-lg px-3 py-2 text-sm text-muted-foreground transition-colors hover:bg-accent hover:text-accent-foreground"
        >
          <LogOut className="h-4 w-4" />
          {t("logout")}
        </button>
      </div>
    </div>
  );
}

export function Sidebar() {
  return (
    <aside className="sticky top-0 hidden h-screen w-64 shrink-0 border-e bg-card md:block no-print">
      <SidebarContent />
    </aside>
  );
}
