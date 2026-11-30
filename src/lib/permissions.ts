import type { Role } from "@/lib/types";

/**
 * THE permission list — the single source of truth for what each role may do.
 *
 * Every capability the app checks (sidebar, page guards, action buttons) resolves through
 * can(), and the database enforces the same keys in supabase/migrations/0013_roles_cleanup.sql
 * (public.has_permission). Keep the two lists identical.
 *
 *   staff.manage        add / edit / deactivate staff and assign engineers
 *   data.sensitive      the hard-to-undo actions: reset a score, clear evaluations, bulk-import staff, delete beds
 *   escalations.review  create, edit and approve / reject escalation letters
 *   followups.manage    change the status of any follow-up in the hospital
 *   beds.manage         add / delete / import beds, edit owner and location
 *   beds.assigned       tick tasks and edit patient data on beds
 *   notifications.send  send messages to the team
 *   activity.view       the /activity audit log
 *   users.manage        the /admin/users screen          (fixed by role — never overridden)
 *   hospitals.manage    the /admin/hospitals screen      (super_admin only — never overridden)
 *   comparison.view     the cross-hospital comparison    (super_admin only — never overridden)
 *
 * Three roles per hospital + a global one:
 *   super_admin     → everything, across all hospitals
 *   hospital_admin  → everything inside his own hospital
 *   supervisor      → runs the day-to-day work (staff, follow-ups, escalations, beds, messages)
 *                     and adds / resets his team's accounts — but NOT the hard-to-undo actions
 *                     (data.sensitive) nor the audit log; those stay with the hospital admin
 *   member          → the field engineer: evaluates, works his own follow-ups and his assigned beds
 *
 * profiles.permissions (jsonb) can adjust ONLY the keys listed in TOGGLEABLE_BY_ROLE for that role
 * (e.g. {"activity.view": true} gives a supervisor the audit log). Anything else is ignored, so the
 * UI and the database can never disagree. Users can never change their own overrides.
 */
export const PERMISSION_KEYS = [
  "staff.manage",
  "data.sensitive",
  "escalations.review",
  "followups.manage",
  "beds.manage",
  "beds.assigned",
  "notifications.send",
  "activity.view",
  "users.manage",
  "hospitals.manage",
  "comparison.view",
] as const;

export type PermissionKey = (typeof PERMISSION_KEYS)[number];

/** Always super_admin-only — no override can ever grant them to a lower role. */
export const SUPER_ONLY_PERMISSIONS: PermissionKey[] = ["hospitals.manage", "comparison.view"];

/** Decided purely by role (manager roles), never by an override. */
export const ROLE_FIXED_PERMISSIONS: PermissionKey[] = ["users.manage"];

/** What each role gets when profiles.permissions does not adjust it. Mirrors 0013 SQL. */
export const ROLE_PERMISSION_DEFAULTS: Record<Role, PermissionKey[]> = {
  super_admin: [...PERMISSION_KEYS],
  hospital_admin: [
    "staff.manage",
    "data.sensitive",
    "escalations.review",
    "followups.manage",
    "beds.manage",
    "notifications.send",
    "activity.view",
    "users.manage",
  ],
  supervisor: [
    "staff.manage",
    "escalations.review",
    "followups.manage",
    "beds.manage",
    "notifications.send",
    "users.manage",
  ],
  member: ["beds.assigned"],
};

/** The only keys an admin may switch on/off for a user of this role (what the edit dialog shows). */
export const TOGGLEABLE_BY_ROLE: Record<Role, PermissionKey[]> = {
  super_admin: [],
  hospital_admin: ["staff.manage", "data.sensitive", "escalations.review", "followups.manage", "beds.manage", "notifications.send", "activity.view"],
  supervisor: ["staff.manage", "data.sensitive", "escalations.review", "followups.manage", "beds.manage", "notifications.send", "activity.view"],
  member: ["beds.assigned"],
};

/** Roles that run a hospital's work (they see staff scores, escalations and the whole hospital's data). */
export const MANAGER_ROLES: Role[] = ["super_admin", "hospital_admin", "supervisor"];

export const isManagerRole = (role: Role | null | undefined): boolean => !!role && MANAGER_ROLES.includes(role);

/** Human-readable labels for the admin screens (TranslationKey-compatible keys). */
export const PERMISSION_LABEL_KEY: Record<PermissionKey, string> = {
  "staff.manage": "perm_staff_manage",
  "data.sensitive": "perm_data_sensitive",
  "escalations.review": "perm_escalations_review",
  "followups.manage": "perm_followups_manage",
  "beds.manage": "perm_beds_manage",
  "beds.assigned": "perm_beds_assigned",
  "notifications.send": "perm_notifications_send",
  "activity.view": "perm_activity_view",
  "users.manage": "perm_users_manage",
  "hospitals.manage": "perm_hospitals_manage",
  "comparison.view": "perm_comparison_view",
};

/**
 * Can this role (+ optional per-user overrides) perform this action?
 *  - unknown / missing role → false;
 *  - super_admin always true;
 *  - SUPER_ONLY and ROLE_FIXED keys ignore overrides;
 *  - an override only counts for keys in TOGGLEABLE_BY_ROLE[role], otherwise the role default applies.
 */
export function can(
  role: Role | null | undefined,
  permission: PermissionKey,
  overrides?: Record<string, boolean> | null
): boolean {
  if (!role) return false;
  if (role === "super_admin") return true;
  if (SUPER_ONLY_PERMISSIONS.includes(permission)) return false;
  const base = ROLE_PERMISSION_DEFAULTS[role].includes(permission);
  if (ROLE_FIXED_PERMISSIONS.includes(permission)) return base;
  if (!TOGGLEABLE_BY_ROLE[role].includes(permission)) return base;
  const override = overrides?.[permission];
  return typeof override === "boolean" ? override : base;
}

/** Convenience for components: every permission the profile currently has (for lists/badges). */
export function permissionsOf(
  role: Role | null | undefined,
  overrides?: Record<string, boolean> | null
): PermissionKey[] {
  if (!role) return [];
  return PERMISSION_KEYS.filter((k) => can(role, k, overrides));
}

/**
 * Reduces the checkboxes of the edit dialog to the overrides that actually differ from the
 * role's defaults, restricted to the keys that role may toggle. Keeps profiles.permissions tiny
 * and means a later change of a role default still reaches users who were never customised.
 */
export function diffOverrides(role: Role, state: Record<string, boolean>): Record<string, boolean> {
  const out: Record<string, boolean> = {};
  for (const k of TOGGLEABLE_BY_ROLE[role]) {
    const want = state[k];
    if (typeof want === "boolean" && want !== ROLE_PERMISSION_DEFAULTS[role].includes(k)) out[k] = want;
  }
  return out;
}

/**
 * Which roles may an actor create / edit through the accounts screen.
 *  super_admin → any role · hospital_admin → supervisor + member · supervisor → member only.
 */
export function assignableRoles(actor: Role | null | undefined): Role[] {
  if (actor === "super_admin") return ["super_admin", "hospital_admin", "supervisor", "member"];
  if (actor === "hospital_admin") return ["supervisor", "member"];
  if (actor === "supervisor") return ["member"];
  return [];
}

/** May `actor` edit / reset / (de)activate an account whose role is `target`? Mirrors the API route. */
export function canManageAccountOf(actor: Role | null | undefined, target: Role): boolean {
  return assignableRoles(actor).includes(target);
}
