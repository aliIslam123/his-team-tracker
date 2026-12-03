"use client";
import { Fragment, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { toast } from "sonner";
import { CalendarCheck, Check, CheckCheck, Download, Pencil, Plus, RefreshCw, RotateCcw, Upload } from "lucide-react";
import { useLanguage } from "@/components/providers/language-provider";
import { useUser } from "@/components/providers/user-provider";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { EmptyState, Loading, PageHeader, StatCard } from "@/components/shared";
import { BedDialog } from "@/components/beds/bed-dialog";
import { BedImportDialog } from "@/components/beds/import-dialog";
import { useLoad } from "@/hooks/use-load";
import { getRepo } from "@/lib/repo";
import { downloadXlsx } from "@/lib/export";
import { errorKey } from "@/lib/errors";
import { todayISO } from "@/lib/format";
import { normalizeArabic } from "@/lib/evaluation";
import {
  BED_STATUS_FILTERS, STALE_DAYS, bedsToExportRows, dateTone, groupProgress, isBedStale, isGroupComplete,
  matchesStatus, ownerHue, tasksOf,
  type BedStatusFilter, type DateTone, type TaskGroup,
} from "@/lib/beds";
import type { BedRecord } from "@/lib/types";
import { cn } from "@/lib/utils";

type DateField = "dr_edit_date" | "nurse_edit_date";
const GROUPS: { group: TaskGroup; dateField: DateField }[] = [
  { group: "doctor", dateField: "dr_edit_date" },
  { group: "nurse", dateField: "nurse_edit_date" },
];

const OWNER_KEY = "beds_owner";
const POLL_MS = 30_000;

const SELECT_CLASS = "h-10 w-full rounded-md border border-input bg-background px-3 text-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring";

const DATE_TONE: Record<DateTone, string> = {
  none: "",
  today: "border-success/60 bg-success/15",
  recent: "",
  stale: "border-warning/70 bg-warning/15 text-warning",
};

/* ------------------------------------------------------------------ */
/* Small pieces                                                        */
/* ------------------------------------------------------------------ */

function TaskBox({ done, label, bedLabel, onToggle, disabled }: { done: boolean; label: string; bedLabel: string; onToggle: () => void; disabled?: boolean }) {
  return (
    <button
      type="button"
      role="checkbox"
      aria-checked={done}
      aria-label={`${label} - ${bedLabel}`}
      title={label}
      onClick={onToggle}
      disabled={disabled}
      className={cn(
        "inline-flex h-7 w-7 items-center justify-center rounded-md border transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
        done ? "border-transparent bg-success text-white" : "border-input bg-background hover:bg-accent"
      )}
    >
      {done && <Check className="h-4 w-4" aria-hidden />}
    </button>
  );
}

function TaskChip({ done, label, bedLabel, onToggle, disabled }: { done: boolean; label: string; bedLabel: string; onToggle: () => void; disabled?: boolean }) {
  return (
    <button
      type="button"
      role="checkbox"
      aria-checked={done}
      aria-label={`${label} - ${bedLabel}`}
      disabled={disabled}
      onClick={onToggle}
      className={cn(
        "inline-flex min-h-11 items-center gap-1.5 rounded-full border px-3 text-xs font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
        done ? "border-transparent bg-success text-white" : "border-input bg-background hover:bg-accent"
      )}
    >
      {done && <Check className="h-3.5 w-3.5" aria-hidden />}
      {label}
    </button>
  );
}

function DateInput({ value, today, label, onChange, disabled }: { value: string | null; today: string; label: string; onChange: (v: string | null) => void; disabled?: boolean }) {
  return (
    <input
      type="date"
      value={value ?? ""}
      aria-label={label}
        disabled={disabled}
      onChange={(e) => onChange(e.target.value || null)}
        className={cn("h-10 w-36 rounded-md border border-input bg-background px-2 text-xs focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring sm:h-8", DATE_TONE[dateTone(value, today)])}
    />
  );
}

function GroupTools({ bed, group, onToday, onToggleAll, disabled }: { bed: BedRecord; group: TaskGroup; onToday: () => void; onToggleAll: () => void; disabled?: boolean }) {
  const { t } = useLanguage();
  const p = groupProgress(bed, group);
  const complete = p.done === p.total;
  const allLabel = complete ? t("beds_untick_all") : t("beds_tick_all");
  return (
    <div className="flex items-center gap-1">
      <span className={cn("rounded-full px-2 py-0.5 text-xs tabular-nums", complete ? "bg-green-100 text-green-800 dark:bg-green-900/30 dark:text-green-300" : "bg-secondary text-secondary-foreground")}>
        {p.done}/{p.total}
      </span>
      <Button type="button" variant="ghost" size="icon" className="h-10 w-10 sm:h-7 sm:w-7" title={t("beds_set_today")} aria-label={t("beds_set_today")} disabled={disabled} onClick={onToday}>
        <CalendarCheck className="h-4 w-4" />
      </Button>
      <Button type="button" variant="ghost" size="icon" className="h-10 w-10 sm:h-7 sm:w-7" title={allLabel} aria-label={allLabel} disabled={disabled} onClick={onToggleAll}>
        {complete ? <RotateCcw className="h-4 w-4" /> : <CheckCheck className="h-4 w-4" />}
      </Button>
    </div>
  );
}

function parseHisNotes(notes: string) {
  const parts = notes.split("|").map((s) => s.trim()).filter(Boolean);
  let bedCode = "";
  let status = "";
  let los = "";
  let hasVent = false;
  let hasMonitor = false;
  const other: string[] = [];

  for (const p of parts) {
    if (p.startsWith("Bed Code:")) bedCode = p.replace("Bed Code:", "").trim();
    else if (p.startsWith("Status:")) status = p.replace("Status:", "").trim();
    else if (p.startsWith("LOS:")) los = p.replace("LOS:", "").trim();
    else if (p === "Ventilator") hasVent = true;
    else if (p === "Monitor") hasMonitor = true;
    else if (!p.startsWith("Type:")) other.push(p);
  }
  return { bedCode, status, los, hasVent, hasMonitor, other: other.join(" · ") };
}

function BedIdentity({ bed, onEdit }: { bed: BedRecord; onEdit?: () => void }) {
  const { t } = useLanguage();
  const parsed = bed.notes ? parseHisNotes(bed.notes) : null;
  const isOccupied = parsed?.status?.toLowerCase() === "occupied" || !!bed.patient_name;
  const isAvailable = parsed?.status?.toLowerCase() === "available";

  return (
    <div className="flex items-start gap-2.5">
      <span
        className="mt-1.5 h-3 w-3 shrink-0 rounded-full ring-2 ring-background"
        style={{ backgroundColor: bed.owner_name ? `hsl(${ownerHue(bed.owner_name)} 65% 50%)` : "hsl(var(--muted-foreground) / 0.3)" }}
        aria-hidden
      />
      <div className="min-w-0 flex-1 space-y-1">
        <div className="flex flex-wrap items-center gap-1.5">
          <span className="font-bold leading-tight text-foreground">
            {t("beds_bed_label").replace("{n}", String(bed.bed_no))}
          </span>
          {bed.location && (
            <span className="rounded bg-muted px-1.5 py-0.5 text-[11px] font-medium text-muted-foreground" dir="ltr">
              {bed.location.replace(/_/g, " ")}
            </span>
          )}
          {isAvailable && (
            <span className="rounded-full bg-success/15 px-2 py-0.5 text-[10px] font-semibold text-success">
              متاح
            </span>
          )}
          {!isAvailable && isOccupied && parsed?.status && (
            <span className="rounded-full bg-destructive/10 px-2 py-0.5 text-[10px] font-semibold text-destructive">
              مشغول
            </span>
          )}
        </div>

        {onEdit ? (
          <button
            type="button"
            className={cn("group flex max-w-full items-center gap-1 text-start text-sm font-medium leading-snug hover:text-primary", !bed.patient_name && "italic text-muted-foreground")}
            aria-label={`${t("beds_edit_name")} - ${t("beds_bed_label").replace("{n}", String(bed.bed_no))}`}
            title={t("beds_edit_name")}
            onClick={onEdit}
          >
            <span className="truncate">{bed.patient_name || t("beds_no_patient")}</span>
            <Pencil className="h-3.5 w-3.5 shrink-0 opacity-60 group-hover:opacity-100" aria-hidden />
          </button>
        ) : (
          <p className={cn("text-sm font-medium leading-snug", !bed.patient_name && "italic text-muted-foreground")}>
            {bed.patient_name || t("beds_no_patient")}
          </p>
        )}

        <div className="flex flex-wrap items-center gap-1.5 pt-0.5">
          {bed.owner_name && (
            <span
              className="inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[11px] font-medium"
              style={{
                backgroundColor: `hsl(${ownerHue(bed.owner_name)} 65% 50% / 0.14)`,
                color: `hsl(${ownerHue(bed.owner_name)} 65% 35%)`,
              }}
            >
              👤 {bed.owner_name}
            </span>
          )}
          {parsed?.los && (
            <span className="rounded bg-muted/70 px-1.5 py-0.5 text-[11px] text-muted-foreground" dir="ltr">
              ⏱ {parsed.los}
            </span>
          )}
          {parsed?.hasVent && (
            <span className="rounded bg-primary/10 px-1.5 py-0.5 text-[10px] font-medium text-primary">
              Ventilator
            </span>
          )}
          {parsed?.hasMonitor && (
            <span className="rounded bg-primary/10 px-1.5 py-0.5 text-[10px] font-medium text-primary">
              Monitor
            </span>
          )}
          {parsed?.other && <span className="text-xs text-muted-foreground">{parsed.other}</span>}
        </div>
      </div>
    </div>
  );
}

/* ------------------------------------------------------------------ */
/* Page                                                                */
/* ------------------------------------------------------------------ */

export default function BedsPage() {
  const { t } = useLanguage();
  const { can } = useUser();
  const canManage = can("beds.manage");
  const canDelete = can("data.sensitive");
  const canEdit = canManage || can("beds.assigned");
  const { data, loading, error, setData } = useLoad(() => getRepo().listBeds());
  const pending = useRef(0); // writes in flight: a background refresh must not overwrite them

  const [search, setSearch] = useState("");
  // each team member usually works on "their" beds: remember the last owner picked on this device
  // (the first render is just <Loading />, so reading localStorage here cannot cause a hydration mismatch)
  const [owner, setOwner] = useState(() => {
    try { return typeof window === "undefined" ? "" : localStorage.getItem(OWNER_KEY) ?? ""; } catch { return ""; }
  });
  const [location, setLocation] = useState("");
  const [status, setStatus] = useState<BedStatusFilter>("all");
  const [refreshing, setRefreshing] = useState(false);
  const [dialog, setDialog] = useState<{ bed: BedRecord | null } | null>(null);
  const [importOpen, setImportOpen] = useState(false);
  const [confirm, setConfirm] = useState<{ kind: "discharge" | "delete"; bed: BedRecord } | null>(null);
  const [busy, setBusy] = useState(false);
  const [bulkBusy, setBulkBusy] = useState<TaskGroup | null>(null);

  const pickOwner = (v: string) => {
    setOwner(v);
    try { localStorage.setItem(OWNER_KEY, v); } catch {}
  };

  const refresh = useCallback(async (showError = false) => {
    try {
      const list = await getRepo().listBeds();
      if (pending.current === 0) setData(list);
    } catch (err) {
      if (showError) toast.error(t(errorKey(err)));
    }
  }, [setData, t]);

  // other team members are ticking boxes too: pick up their changes every 30 s while the tab is visible
  useEffect(() => {
    const id = setInterval(() => { if (!document.hidden) void refresh(); }, POLL_MS);
    return () => clearInterval(id);
  }, [refresh]);

  const manualRefresh = async () => {
    setRefreshing(true);
    await refresh(true);
    setRefreshing(false);
  };

  /* ---------- derived data ---------- */

  const today = todayISO();
  const beds = useMemo(() => data ?? [], [data]);
  const owners = useMemo(() => [...new Set(beds.map((b) => b.owner_name).filter(Boolean))].sort((a, b) => a.localeCompare(b, "ar")), [beds]);
  const locations = useMemo(() => [...new Set(beds.map((b) => b.location).filter(Boolean))].sort((a, b) => a.localeCompare(b, "en", { numeric: true })), [beds]);
  const activeOwner = owners.includes(owner) ? owner : "";

  const scoped = useMemo(() => {
    const q = normalizeArabic(search);
    return beds.filter((b) => {
      if (activeOwner && b.owner_name !== activeOwner) return false;
      if (location && b.location !== location) return false;
      if (!q) return true;
      if (/^\d+$/.test(q)) return b.bed_no === Number(q);
      return normalizeArabic(`${b.patient_name} ${b.owner_name} ${b.location}`).includes(q);
    });
  }, [beds, activeOwner, location, search]);

  const list = useMemo(() => scoped.filter((b) => matchesStatus(b, status, today)), [scoped, status, today]);

  const stats = useMemo(() => ({
    total: scoped.length,
    doctors: scoped.filter((b) => isGroupComplete(b, "doctor")).length,
    nurses: scoped.filter((b) => isGroupComplete(b, "nurse")).length,
    stale: scoped.filter((b) => isBedStale(b, today)).length,
  }), [scoped, today]);
  const taskProgress = useMemo(() => ({
    doctor: list.reduce((count, bed) => count + tasksOf("doctor").filter((task) => bed.tasks[task.key]).length, 0),
    nurse: list.reduce((count, bed) => count + tasksOf("nurse").filter((task) => bed.tasks[task.key]).length, 0),
  }), [list]);

  /* ---------- writes (optimistic: the box changes instantly, rolls back on error) ---------- */

  const patchBed = (id: string, fn: (b: BedRecord) => BedRecord) => setData((prev) => prev && prev.map((b) => (b.id === id ? fn(b) : b)));

  const mutate = async (id: string, apply: (b: BedRecord) => BedRecord, rollback: (b: BedRecord) => BedRecord, call: () => Promise<void>) => {
    patchBed(id, apply);
    pending.current++;
    try {
      await call();
    } catch (err) {
      patchBed(id, rollback);
      toast.error(t(errorKey(err)));
    } finally {
      pending.current--;
    }
  };

  const setTasks = (bed: BedRecord, patch: Record<string, boolean>) => {
    if (!canEdit) return Promise.resolve();
    const before = Object.fromEntries(Object.keys(patch).map((k) => [k, !!bed.tasks[k]]));
    return mutate(
      bed.id,
      (b) => ({ ...b, tasks: { ...b.tasks, ...patch } }),
      (b) => ({ ...b, tasks: { ...b.tasks, ...before } }),
      () => getRepo().setBedTasks(bed.id, patch)
    );
  };
  const toggleTask = (bed: BedRecord, key: string) => setTasks(bed, { [key]: !bed.tasks[key] });
  const toggleGroup = (bed: BedRecord, group: TaskGroup) => {
    const complete = isGroupComplete(bed, group);
    return setTasks(bed, Object.fromEntries(tasksOf(group).map((d) => [d.key, !complete])));
  };
  const toggleVisibleGroup = async (group: TaskGroup) => {
    if (!canEdit || bulkBusy) return;
    const tasks = tasksOf(group);
    const complete = list.length > 0 && list.every((bed) => tasks.every((task) => bed.tasks[task.key]));
    setBulkBusy(group);
    try {
      await Promise.all(list.map((bed) => setTasks(
        bed,
        Object.fromEntries(tasks.map((task) => [task.key, !complete]))
      )));
    } finally {
      setBulkBusy(null);
    }
  };
  const setDate = (bed: BedRecord, field: DateField, value: string | null) => {
    if (!canEdit) return Promise.resolve();
    const before = bed[field];
    return mutate(
      bed.id,
      (b) => ({ ...b, [field]: value }),
      (b) => ({ ...b, [field]: before }),
      () => getRepo().updateBed(bed.id, { [field]: value })
    );
  };

  const doConfirm = async () => {
    if (!confirm) return;
    setBusy(true);
    try {
      if (confirm.kind === "discharge") await getRepo().dischargeBed(confirm.bed.id);
      else await getRepo().deleteBed(confirm.bed.id);
      toast.success(t("success"));
      setConfirm(null);
      await refresh();
    } catch (err) {
      toast.error(t(errorKey(err)));
    } finally {
      setBusy(false);
    }
  };

  const exportAll = () => downloadXlsx(`beds-${today}.xlsx`, "Beds", bedsToExportRows(beds));

  if (loading) return <Loading />;
  if (error) return <p className="p-4 text-destructive">{t("error")}</p>;

  const bedLabel = (b: BedRecord) => t("beds_bed_label").replace("{n}", String(b.bed_no));
  const editBed = (bed: BedRecord) => setDialog({ bed });
  const editButton = (bed: BedRecord) => !canEdit ? null : (
    <Button type="button" variant="ghost" size="icon" className="h-10 w-10 sm:h-8 sm:w-8" title={t("edit")} aria-label={`${t("edit")} - ${bedLabel(bed)}`} onClick={() => editBed(bed)}>
      <Pencil className="h-4 w-4" />
    </Button>
  );

  return (
    <div className="space-y-4">
      <PageHeader
        title={t("beds")}
        description={canEdit ? t("beds_desc") : t("beds_readonly")}
        actions={
          <>
            <Button type="button" variant="outline" size="sm" onClick={manualRefresh} disabled={refreshing}>
              <RefreshCw className={cn("h-4 w-4", refreshing && "animate-spin")} />{t("beds_refresh")}
            </Button>
            {beds.length > 0 && <Button type="button" variant="outline" size="sm" onClick={exportAll}><Download className="h-4 w-4" />{t("beds_export")}</Button>}
            {canManage && <Button type="button" variant="outline" size="sm" onClick={() => setImportOpen(true)}><Upload className="h-4 w-4" />{t("beds_import")}</Button>}
            {canManage && <Button type="button" size="sm" onClick={() => setDialog({ bed: null })}><Plus className="h-4 w-4" />{t("beds_add")}</Button>}
          </>
        }
      />

      {beds.length === 0 ? (
        <Card><CardContent className="pt-6"><EmptyState text={t("beds_empty")} /></CardContent></Card>
      ) : (
        <>
          <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <StatCard label={t("beds_stat_total")} value={stats.total} />
            <StatCard label={t("beds_stat_doctors")} value={`${stats.doctors} / ${stats.total}`} tone="success" />
            <StatCard label={t("beds_stat_nurses")} value={`${stats.nurses} / ${stats.total}`} tone="success" />
            <StatCard label={t("beds_stat_stale")} value={stats.stale} tone={stats.stale > 0 ? "warning" : "default"} hint={t("beds_stale_hint").replace("{n}", String(STALE_DAYS))} />
          </div>

          <Card>
            <CardContent className="space-y-3 p-4">
              <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
                <Input type="search" value={search} onChange={(e) => setSearch(e.target.value)} placeholder={t("beds_search_ph")} aria-label={t("search")} />
                <select className={SELECT_CLASS} value={activeOwner} onChange={(e) => pickOwner(e.target.value)} aria-label={t("beds_owner")}>
                  <option value="">{t("beds_all_owners")}</option>
                  {owners.map((o) => <option key={o} value={o}>{o}</option>)}
                </select>
                <select className={SELECT_CLASS} value={location} onChange={(e) => setLocation(e.target.value)} aria-label={t("beds_location")}>
                  <option value="">{t("beds_all_locations")}</option>
                  {locations.map((l) => <option key={l} value={l}>{l}</option>)}
                </select>
                <select className={SELECT_CLASS} value={status} onChange={(e) => setStatus(e.target.value as BedStatusFilter)} aria-label={t("status")}>
                  {BED_STATUS_FILTERS.map((s) => <option key={s} value={s}>{t(`beds_status_${s}`)}</option>)}
                </select>
              </div>
              <div className="flex flex-col gap-2 border-t pt-3 sm:flex-row sm:items-center sm:justify-between">
                <p className="text-xs text-muted-foreground">
                  {t("beds_bulk_scope").replace("{n}", String(list.length))}
                </p>
                <div className="flex flex-wrap gap-2">
                  {GROUPS.map(({ group }) => {
                    const taskCount = tasksOf(group).length * list.length;
                    const doneCount = taskProgress[group];
                    const complete = taskCount > 0 && doneCount === taskCount;
                    const groupLabel = t(`beds_group_${group}`);
                    const actionLabel = t(complete ? "beds_bulk_clear" : "beds_bulk_complete").replace("{group}", groupLabel);
                    return (
                      <Button
                        key={group}
                        type="button"
                        size="sm"
                        variant={complete ? "secondary" : "outline"}
                        disabled={!canEdit || list.length === 0 || bulkBusy !== null}
                        onClick={() => void toggleVisibleGroup(group)}
                      >
                        {bulkBusy === group ? <RefreshCw className="h-4 w-4 animate-spin" /> : complete ? <RotateCcw className="h-4 w-4" /> : <CheckCheck className="h-4 w-4" />}
                        {actionLabel}
                        <span className="tabular-nums text-muted-foreground">({doneCount}/{taskCount})</span>
                      </Button>
                    );
                  })}
                </div>
              </div>
            </CardContent>
          </Card>

          {list.length === 0 ? (
            <Card><CardContent className="pt-6"><EmptyState text={t("beds_no_match")} /></CardContent></Card>
          ) : (
            <>
              {/* desktop: one dense row per bed, like the old sheet */}
              <div className="hidden max-h-[calc(100vh-15rem)] overflow-auto rounded-lg border bg-card xl:block">
                <table className="w-full min-w-max border-collapse text-sm">
                  <thead className="text-xs">
                    <tr>
                      <th rowSpan={2} className="sticky start-0 top-0 z-30 h-[4.5rem] min-w-52 bg-muted p-2 text-start font-semibold">{t("beds_col_bed")}</th>
                      {GROUPS.map(({ group }) => (
                        <th key={group} colSpan={tasksOf(group).length + 1} className="sticky top-0 z-20 h-9 border-s bg-muted p-2 text-center font-semibold">{t(`beds_group_${group}`)}</th>
                      ))}
                      <th rowSpan={2} className="sticky top-0 z-20 w-12 bg-muted p-2"><span className="sr-only">{t("actions")}</span></th>
                    </tr>
                    <tr>
                      {GROUPS.map(({ group }) => (
                        <GroupHeaderCells key={group} group={group} label={t("beds_edit_date")} />
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {list.map((bed) => (
                      <tr key={bed.id} className="group border-t">
                        <td className="sticky start-0 z-10 bg-card p-2 align-top group-hover:bg-muted"><BedIdentity bed={bed} onEdit={canEdit ? () => editBed(bed) : undefined} /></td>
                        {GROUPS.map(({ group, dateField }) => (
                          <Fragment key={group}>
                            <td className="border-s p-2 align-top">
                              <div className="space-y-1">
                                <DateInput value={bed[dateField]} today={today} label={`${t("beds_edit_date")} - ${t(`beds_group_${group}`)} - ${bedLabel(bed)}`} disabled={!canEdit} onChange={(v) => setDate(bed, dateField, v)} />
                                <GroupTools bed={bed} group={group} disabled={!canEdit} onToday={() => setDate(bed, dateField, today)} onToggleAll={() => toggleGroup(bed, group)} />
                              </div>
                            </td>
                            {tasksOf(group).map((task) => (
                              <td key={task.key} className="px-1 py-2 text-center align-middle group-hover:bg-muted/60">
                                <TaskBox done={!!bed.tasks[task.key]} label={task.label} bedLabel={bedLabel(bed)} disabled={!canEdit} onToggle={() => toggleTask(bed, task.key)} />
                              </td>
                            ))}
                          </Fragment>
                        ))}
                        <td className="p-1 align-middle">{editButton(bed)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>

              {/* mobile: one card per bed */}
              <div className="space-y-3 xl:hidden">
                {list.map((bed) => (
                  <Card key={bed.id}>
                    <CardContent className="space-y-4 p-4">
                      <div className="flex items-start justify-between gap-2">
                        <BedIdentity bed={bed} onEdit={canEdit ? () => editBed(bed) : undefined} />
                        {editButton(bed)}
                      </div>
                      {GROUPS.map(({ group, dateField }) => (
                        <section key={group} className="space-y-2">
                          <div className="flex flex-wrap items-center justify-between gap-2">
                            <h3 className="text-sm font-semibold">{t(`beds_group_${group}`)}</h3>
                            <div className="flex flex-wrap items-center gap-2">
                              <DateInput value={bed[dateField]} today={today} label={`${t("beds_edit_date")} - ${t(`beds_group_${group}`)}`} disabled={!canEdit} onChange={(v) => setDate(bed, dateField, v)} />
                              <GroupTools bed={bed} group={group} disabled={!canEdit} onToday={() => setDate(bed, dateField, today)} onToggleAll={() => toggleGroup(bed, group)} />
                            </div>
                          </div>
                          <div className="flex flex-wrap gap-2">
                            {tasksOf(group).map((task) => (
                              <TaskChip key={task.key} done={!!bed.tasks[task.key]} label={task.label} bedLabel={bedLabel(bed)} disabled={!canEdit} onToggle={() => toggleTask(bed, task.key)} />
                            ))}
                          </div>
                        </section>
                      ))}
                    </CardContent>
                  </Card>
                ))}
              </div>
            </>
          )}
        </>
      )}

      <BedDialog
        open={dialog !== null}
        onOpenChange={(o) => { if (!o) setDialog(null); }}
        bed={dialog?.bed ?? null}
        owners={owners}
        locations={locations}
        canDelete={canDelete}
        onSaved={() => void refresh()}
        onAskDischarge={(b) => { setDialog(null); setConfirm({ kind: "discharge", bed: b }); }}
        onAskDelete={(b) => { setDialog(null); setConfirm({ kind: "delete", bed: b }); }}
      />
      <BedImportDialog open={importOpen} onOpenChange={setImportOpen} existing={beds} onDone={() => void refresh()} />
      <ConfirmDialog
        open={confirm !== null}
        onOpenChange={(o) => { if (!o) setConfirm(null); }}
        title={confirm?.kind === "delete" ? t("beds_delete_title") : t("beds_discharge_title")}
        description={confirm?.kind === "delete" ? t("beds_delete_desc") : t("beds_discharge_desc")}
        confirmLabel={confirm?.kind === "delete" ? t("beds_delete") : t("beds_discharge")}
        destructive
        busy={busy}
        onConfirm={doConfirm}
      />
    </div>
  );
}

/* ---------- table helpers ---------- */

/** Header cells of one group's second row: the last-edit date column followed by one column per task. */
function GroupHeaderCells({ group, label }: { group: TaskGroup; label: string }) {
  return (
    <>
      <th className="sticky top-9 z-20 h-9 min-w-40 border-s bg-muted p-1 font-medium">{label}</th>
      {tasksOf(group).map((task) => (
        <th key={task.key} className="sticky top-9 z-20 h-9 min-w-16 bg-muted px-1 py-1 font-medium">{task.label}</th>
      ))}
    </>
  );
}
